-- 17 • Classements BCR (étape 11). Une transaction après 16.
-- Classements tirés de la cote publiée (v2) : simple et double par sexe, mixte, au Canada, par province,
-- par ville et par catégorie d'âge. Les cotes provisoires (moins de 15 matchs) et les joueurs inactifs
-- (aucun match reconnu depuis 12 mois dans la discipline) sont écartés. Le classement est calculé à
-- l'actualisation des statistiques, jamais pendant une lecture. Aucune donnée de collecte n'est modifiée.
do $$ begin
  if to_regclass('bcr_stats.ratings_v2') is null
  then raise exception 'La migration 16 doit être installée avant 17' using errcode='55000'; end if;
  if to_regclass('bcr_stats.rankings_v1') is not null
  then raise exception '17 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Sexe pour les classements, décision de l'administrateur prioritaire. none : hors classements par sexe.
create table bcr_app.ranking_genders (
  id_bcr text primary key references bcr_actif.registre,
  gender text not null check(gender in ('men','women','none')),
  note text check(note is null or length(note) between 1 and 500),
  decided_by uuid not null references bcr_app.users,
  decided_at timestamptz not null default clock_timestamp()
);
alter table bcr_app.ranking_genders enable row level security;
revoke all on bcr_app.ranking_genders from public,anon,authenticated,service_role;

-- 2. Données calculées à l'actualisation.
-- Une ligne par fiche ayant au moins une cote v2 : indices de sexe, province et ville utilisables.
create table bcr_stats.ranking_players_v1 (
  player text primary key references bcr_actif.registre(id_bcr),
  gender text check(gender in ('men','women')),
  gender_state text not null check(gender_state in ('admin','rule','unknown','conflict','excluded')),
  men_draws int not null, women_draws int not null, abc_gender text check(abc_gender in ('men','women','both')),
  province text, province_source text check(province_source in ('declared','abc')),
  city_key text, city text,
  check((province is null)=(province_source is null) and (city_key is null)=(city is null)
    and (city_key is null or province is not null))
);
-- Un rang par liste : board (MS, WS, MD, WD, XD), portée (canada, province, city), zone et catégorie d'âge.
-- area et age valent '' pour « toutes ». previous_rank : rang à la fin de la semaine précédente.
create table bcr_stats.rankings_v1 (
  board text not null check(board in ('MS','WS','MD','WD','XD')),
  scope text not null check(scope in ('canada','province','city')),
  area text not null, age text not null,
  rank int not null check(rank>0), player text not null references bcr_actif.registre(id_bcr),
  previous_rank int check(previous_rank>0),
  rating double precision not null, rd double precision not null, matches int not null check(matches>=15),
  last_week date not null,
  primary key(board,scope,area,age,rank),
  unique(board,scope,area,age,player),
  check((scope='canada')=(area=''))
);
create index rankings_player on bcr_stats.rankings_v1(player);
create table bcr_stats.rankings_state_v1 (
  singleton boolean primary key default true check(singleton),
  as_of date not null, compared_to date not null
);
alter table bcr_stats.ranking_players_v1 enable row level security;
alter table bcr_stats.rankings_v1 enable row level security;
alter table bcr_stats.rankings_state_v1 enable row level security;
revoke all on bcr_stats.ranking_players_v1,bcr_stats.rankings_v1,bcr_stats.rankings_state_v1
  from public,anon,authenticated;

-- 3. Règles.
create function bcr_stats.ranking_board_v1(pool text,gender text) returns text
language sql immutable parallel safe set search_path=pg_catalog as $$
  select case when pool='mixed' then 'XD'
    when pool='singles' and gender='men' then 'MS' when pool='singles' and gender='women' then 'WS'
    when pool='doubles' and gender='men' then 'MD' when pool='doubles' and gender='women' then 'WD' end
$$;

-- Actif : la dernière semaine avec un match reconnu dans la discipline commence moins de 12 mois
-- (plus une semaine, pour couvrir la semaine entière) avant le jour de référence.
create function bcr_stats.ranking_active_v1(last_week date,day date) returns boolean
language sql immutable strict parallel safe set search_path=pg_catalog as $$
  select last_week>(day-interval '12 months')::date-7
$$;

-- Indices par fiche. Sexe : tableaux genrés joués (tous les matchs validés, étape 8) et classe ABC
-- (« A mas », « B fem »…). Un seul sexe indiqué : retenu ; deux : conflit à trancher par l'administrateur.
-- Province : déclarée par un titulaire majeur, sinon Québec pour un membre ABC. Ville : déclarée seulement.
-- Les renseignements d'un compte mineur ou bloqué ne sont jamais utilisés, comme sur la fiche publique.
create function bcr_stats.refresh_ranking_players_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 delete from ranking_players_v1;
 with rated as materialized (select distinct player from ratings_v2),
 labels as materialized (
  select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'gender' g
  from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1) l
 ), draws as (
  select s.player,count(*) filter(where l.g='men')::int men,count(*) filter(where l.g='women')::int women
  from seats_v1 s join labels l on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.player in (select player from rated) group by s.player
 ), abc as (
  select r.id_bcr player,case when bool_or(a.class_label ~* '\mmas$') and bool_or(a.class_label ~* '\mfem$') then 'both'
    when bool_or(a.class_label ~* '\mmas$') then 'men' when bool_or(a.class_label ~* '\mfem$') then 'women' end g
  from bcr_sync.current_abc a join bcr_actif.registre r on r.cle_interne='member|'||a.member_no
  where r.id_bcr in (select player from rated) group by r.id_bcr
 ), declared as (
  select d.id_bcr player,d.fields
  from bcr_app.profile_details d
  join bcr_app.account_settings a on a.user_id=d.author_id and a.age_band='adult' and a.blocked_at is null
  where d.id_bcr in (select player from rated) and bcr_app.profile_owner(d.id_bcr)=d.author_id
 ), merged as (
  select p.player,coalesce(dr.men,0) men,coalesce(dr.women,0) women,abc.g abc_g,o.gender admin_g,
    (coalesce(dr.men,0)>0 or coalesce(abc.g in ('men','both'),false)) has_m,
    (coalesce(dr.women,0)>0 or coalesce(abc.g in ('women','both'),false)) has_w,
    case when de.fields->>'province' in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
      then de.fields->>'province' end decl_prov,
    nullif(bcr_sync.norm(coalesce(de.fields->>'city','')),'') city_norm,btrim(de.fields->>'city') city_raw
  from rated p left join draws dr using(player) left join abc using(player) left join declared de using(player)
  left join bcr_app.ranking_genders o on o.id_bcr=p.player
 ), placed as (
  select m.*,coalesce(decl_prov,case when abc_g is not null then 'QC' end) prov,
    case when decl_prov is not null then 'declared' when abc_g is not null then 'abc' end prov_src
  from merged m
 )
 insert into ranking_players_v1
 select player,
   case when admin_g in ('men','women') then admin_g when admin_g is null and has_m<>has_w then
     case when has_m then 'men' else 'women' end end,
   case when admin_g='none' then 'excluded' when admin_g is not null then 'admin'
     when has_m and has_w then 'conflict' when has_m or has_w then 'rule' else 'unknown' end,
   men,women,abc_g,prov,prov_src,
   case when decl_prov is not null and city_norm is not null then decl_prov||'/'||city_norm end,
   case when decl_prov is not null and city_norm is not null then city_raw end
 from placed;
 get diagnostics n=row_count;
 return n;
end $$;

-- Classements à une date donnée, à partir des cotes v2 et des indices déjà calculés. Rang unique :
-- cote décroissante, puis incertitude croissante, puis nombre de matchs, puis identifiant (ordre stable).
-- Catégorie d'âge : tableaux U15, U17, O35… joués (match validé) dans les 12 mois précédant la date.
create function bcr_stats.rankings_at_v1(p_day date)
returns table(board text,scope text,area text,age text,rank int,player text,
  rating double precision,rd double precision,matches int,last_week date)
language sql stable set search_path=pg_catalog,bcr_stats as $$
 with cur as (
  select distinct on(player,pool) player,pool,rating,rd,total,period_start
  from ratings_v2 where period_start<=p_day order by player,pool,period_start desc
 ), listed as (
  select ranking_board_v1(c.pool,p.gender) board,c.*,p.province,p.city_key
  from cur c join ranking_players_v1 p using(player)
  where c.total>=15 and ranking_active_v1(c.period_start,p_day)
    and exists(select from bcr_app.directory d where d.id_bcr=c.player)
 ), ages as (
  select distinct s.player,l.age from seats_v1 s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1
              where jour between (p_day-interval '12 months')::date and p_day) x) l
    on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.jour between (p_day-interval '12 months')::date and p_day and l.age ~ '^[UO][0-9]{1,2}$'
 ), expanded as (
  select l.board,g.scope,g.area,a.age,l.player,l.rating,l.rd,l.total,l.period_start
  from listed l
  cross join lateral (values ('canada',''),('province',l.province),('city',l.city_key)) g(scope,area)
  cross join lateral (select '' age union all select x.age from ages x where x.player=l.player) a
  where l.board is not null and g.area is not null
 )
 select board,scope,area,age,
   (row_number() over(partition by board,scope,area,age
     order by rating desc,rd,total desc,player collate "C"))::int,
   player,rating,rd,total,period_start
 from expanded
$$;

-- Actualisation : jour de référence = date de Montréal ; variation par rapport à la fin de la semaine
-- précédente (dimanche), mêmes règles appliquées à cette date.
create function bcr_stats.refresh_rankings_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare today date:=(statement_timestamp() at time zone 'America/Montreal')::date; before date; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 before:=date_trunc('week',today::timestamp)::date-1;
 perform refresh_ranking_players_v1();
 delete from rankings_v1;
 insert into rankings_v1
 select c.board,c.scope,c.area,c.age,c.rank,c.player,p.rank,c.rating,c.rd,c.matches,c.last_week
 from rankings_at_v1(today) c
 left join rankings_at_v1(before) p using(board,scope,area,age,player);
 get diagnostics n=row_count;
 insert into rankings_state_v1(as_of,compared_to) values(today,before)
 on conflict(singleton) do update set as_of=excluded.as_of,compared_to=excluded.compared_to;
 return n;
end $$;

-- L'actualisation de 16 (places, v1, v2) est conservée ; les classements suivent dans la même transaction.
create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 return n;
end $$;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;

do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_rankings_v1(); end if;
end $$;

-- 4. Erreurs propres aux classements, les autres codes viennent de l'authentification.
create function bcr_app.ranking_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
begin
  if k='player_unavailable' then
    return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object(
      'fr','Fiche introuvable.','en','Profile not found.'));
  end if;
  return bcr_app.match_error(k);
end $$;

create function bcr_app.ranking_item(r bcr_stats.rankings_v1) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'id_bcr',r.player,'name',(select nom from bcr_actif.registre where id_bcr=r.player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=r.player),
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week)
$$;

-- 5. Lecture publique d'un classement (invités compris).
create function public.bcr_rankings_v1(p_board text,p_scope text default 'canada',p_area text default null,
  p_age text default null,p_limit int default 50,p_offset int default 0,p_snapshot timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; a text:=coalesce(p_area,''); g text:=coalesce(p_age,'');
  total int; items jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD')
    or p_scope is null or p_scope not in ('canada','province','city')
    or (p_scope='canada' and p_area is not null)
    or (p_scope='province' and (p_area is null or p_area not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')))
    or (p_scope='city' and (p_area is null or length(p_area)>130 or p_area !~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)/[a-z0-9]+( [a-z0-9]+)*$'))
    or (p_age is not null and p_age !~ '^[UO][0-9]{1,2}$')
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000
    or (p_offset>0 and p_snapshot is null) then return bcr_app.ranking_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  if p_snapshot is not null and p_snapshot is distinct from stamp then return bcr_app.ranking_error('conflict'); end if;
  select * into st from bcr_stats.rankings_state_v1 where singleton;
  select count(*) into total from bcr_stats.rankings_v1 r
    where r.board=p_board and r.scope=p_scope and r.area=a and r.age=g;
  select coalesce(jsonb_agg(x.item order by x.rank),'[]') into items from (
    select bcr_app.ranking_item(r) item,r.rank from bcr_stats.rankings_v1 r
    where r.board=p_board and r.scope=p_scope and r.area=a and r.age=g
      and r.rank>p_offset order by r.rank limit p_limit) x;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'version','bcr-glicko2-v2','board',p_board,'scope',p_scope,'area',p_area,'age',p_age,
    'rules',jsonb_build_object('min_matches',15,'inactive_after_months',12),
    'total',total,'items',items,
    'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
end $$;

-- Filtres disponibles pour une liste : provinces, villes (200 plus peuplées) et catégories d'âge.
create function public.bcr_ranking_filters_v1(p_board text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; provinces jsonb; cities jsonb; ages jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD') then return bcr_app.ranking_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(jsonb_build_object('province',area,'players',n) order by area),'[]') into provinces
    from (select area,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='province' and age='' group by area) x;
  select coalesce(jsonb_agg(jsonb_build_object('area',area,'province',split_part(area,'/',1),'city',city,'players',n)
      order by n desc,area),'[]') into cities
    from (select r.area,min(p.city) city,count(*) n from bcr_stats.rankings_v1 r
          join bcr_stats.ranking_players_v1 p on p.player=r.player
          where r.board=p_board and r.scope='city' and r.age='' group by r.area order by n desc,r.area limit 200) x;
  select coalesce(jsonb_agg(jsonb_build_object('age',age,'players',n) order by age),'[]') into ages
    from (select age,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='canada' and age<>'' group by age) x;
  return jsonb_build_object('ok',true,'snapshot',stamp,'board',p_board,
    'provinces',provinces,'cities',cities,'ages',ages);
end $$;

-- Positions d'une fiche (« Ma position » et fiche publique) et raison d'une absence par discipline.
create function public.bcr_ranking_position_v1(p_player text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; positions jsonb; pools jsonb; pl bcr_stats.ranking_players_v1;
begin
  if p_player is null or length(p_player)>60 then return bcr_app.ranking_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.ranking_error('player_unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select * into st from bcr_stats.rankings_state_v1 where singleton;
  select * into pl from bcr_stats.ranking_players_v1 where player=p_player;
  select coalesce(jsonb_agg(jsonb_build_object('board',r.board,'scope',r.scope,'area',nullif(r.area,''),
      'age',nullif(r.age,''),'rank',r.rank,'previous_rank',r.previous_rank,
      'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
        when r.previous_rank<r.rank then 'down' else 'same' end,
      'of',(select count(*) from bcr_stats.rankings_v1 x where (x.board,x.scope,x.area,x.age)=(r.board,r.scope,r.area,r.age)))
      order by r.board,case r.scope when 'canada' then 1 when 'province' then 2 else 3 end,r.age),'[]') into positions
    from bcr_stats.rankings_v1 r where r.player=p_player;
  select jsonb_agg(jsonb_build_object('pool',p.pool,'board',bcr_stats.ranking_board_v1(p.pool,pl.gender),
      'matches',c.total,'last_week',c.period_start,
      'state',case when c.total is null then 'no_rating'
        when exists(select from bcr_stats.rankings_v1 r where r.player=p_player and r.scope='canada' and r.age=''
          and r.board=bcr_stats.ranking_board_v1(p.pool,pl.gender)) then 'ranked'
        when c.total<15 then 'provisional'
        when not bcr_stats.ranking_active_v1(c.period_start,st.as_of) then 'inactive'
        when bcr_stats.ranking_board_v1(p.pool,pl.gender) is null then 'gender_unknown'
        else 'pending_refresh' end) order by p.n) into pools
    from (values ('singles',1),('doubles',2),('mixed',3)) p(pool,n)
    left join lateral (select total,period_start from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p.pool
      order by period_start desc limit 1) c on true;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'id_bcr',p_player,'province',pl.province,'positions',positions,'pools',pools);
end $$;

-- 6. Administration du sexe de classement. L'effet s'applique à la prochaine actualisation.
create function public.bcr_admin_ranking_genders_v1(p_status text default 'review',p_limit int default 50,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.ranking_error('role_denied'); end if;
  if p_status is null or p_status not in ('review','unknown','conflict','admin','all')
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000
    then return bcr_app.ranking_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.state,x.id_bcr),'[]') into result from (
    select p.player id_bcr,r.nom name,p.gender,
      case when o.id_bcr is not null then case when o.gender='none' then 'excluded' else 'admin' end
        else p.gender_state end state,
      p.men_draws,p.women_draws,p.abc_gender,o.gender decision,o.note,o.decided_at,
      (select max(total) from bcr_stats.ratings_v2 v where v.player=p.player and v.pool in ('singles','doubles')) matches
    from bcr_stats.ranking_players_v1 p join bcr_actif.registre r on r.id_bcr=p.player
    left join bcr_app.ranking_genders o on o.id_bcr=p.player
    where case p_status when 'all' then true
      when 'review' then o.id_bcr is null and p.gender_state in ('unknown','conflict')
        and exists(select from bcr_stats.ratings_v2 v where v.player=p.player and v.pool in ('singles','doubles'))
      when 'admin' then o.id_bcr is not null
      else o.id_bcr is null and p.gender_state=p_status end
    order by 4,1 limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- men / women : sexe retenu ; none : hors classements simple et double ; reset : retour à la règle.
create function public.bcr_admin_set_ranking_gender_v1(p_player text,p_gender text,p_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); clean text:=bcr_app.clean_note(p_note);
begin
  if not bcr_app.usage_admin() then return bcr_app.ranking_error('role_denied'); end if;
  if p_player is null or length(p_player)>60 or p_gender is null or p_gender not in ('men','women','none','reset')
    or (p_note is not null and clean is null) then return bcr_app.ranking_error('invalid_input'); end if;
  if not exists(select from bcr_actif.registre where id_bcr=p_player) then return bcr_app.ranking_error('player_unavailable'); end if;
  if p_gender='reset' then
    delete from bcr_app.ranking_genders where id_bcr=p_player;
  else
    insert into bcr_app.ranking_genders as g(id_bcr,gender,note,decided_by) values(p_player,p_gender,clean,account)
    on conflict(id_bcr) do update set gender=excluded.gender,note=excluded.note,
      decided_by=excluded.decided_by,decided_at=clock_timestamp();
  end if;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'gender',p_gender,'applies_at_next_refresh',true);
end $$;

-- 7. Privilèges.
revoke all on function bcr_app.ranking_error(text),bcr_app.ranking_item(bcr_stats.rankings_v1),
  public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text),
  public.bcr_admin_ranking_genders_v1(text,int,int),
  public.bcr_admin_set_ranking_gender_v1(text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text) to anon,authenticated;
grant execute on function public.bcr_admin_ranking_genders_v1(text,int,int),
  public.bcr_admin_set_ranking_gender_v1(text,text,text) to authenticated;
