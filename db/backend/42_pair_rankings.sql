-- 42 • Classements BCR des doubles et du mixte par paires. Une transaction après 17, 18 et 22 (divisions).
-- Demande du propriétaire (2026-12-20) : en double messieurs (MD), double dames (WD) et double mixte (XD),
-- chaque rang est une paire de partenaires et non un joueur seul. Le simple (MS, WS) et le Général BCR
-- (OM, OW) restent individuels.
--
-- Règles d'une paire classée à une date :
--   - les deux partenaires ont joué ensemble au moins un match reconnu (cote v2) dans les 12 derniers mois,
--     dans la discipline (double ou mixte) ;
--   - chacun des deux figure lui-même dans la discipline : cote établie (15 matchs ou plus), actif depuis
--     moins de 12 mois, fiche publique ; en double, même sexe de classement pour les deux (MD ou WD) ;
--   - force de la paire = moyenne des deux cotes (décision de l'étape 10) ; incertitude = racine de la
--     somme des deux variances, divisée par deux ;
--   - province : la paire figure dans la liste de la province de chacun de ses partenaires (comme le filtre
--     du classement national) ; catégorie d'âge : les deux partenaires ont joué un tableau de cette catégorie
--     dans les 12 derniers mois ;
--   - matchs = matchs reconnus joués ensemble ; dernière semaine = dernière semaine jouée ensemble.
-- Un joueur peut figurer dans plusieurs paires (un rang par partenaire), comme au classement national.
-- Aucune donnée de collecte ni aucune cote n'est modifiée.
do $$ begin
  if to_regclass('bcr_stats.rankings_v1') is null or to_regprocedure('bcr_app.national_positions(text)') is null
    or to_regprocedure('bcr_stats.refresh_divisions_v1()') is null or to_regprocedure('bcr_app.division_card(text,text)') is null
  then raise exception 'Les migrations 17, 18 et 22 doivent être installées avant 42' using errcode='55000'; end if;
  if to_regclass('bcr_stats.ranking_pairs_v1') is not null
  then raise exception '42 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Matchs reconnus joués ensemble, par paire et par semaine (lundi, Montréal). player < partner (ordre "C").
create table bcr_stats.ranking_pairs_v1 (
  pool text not null check(pool in ('doubles','mixed')),
  player text not null references bcr_actif.registre(id_bcr),
  partner text not null references bcr_actif.registre(id_bcr),
  week date not null check(extract(isodow from week)=1),
  matches int not null check(matches>0),
  primary key(pool,player,partner,week),
  check(player<partner collate "C")
);
alter table bcr_stats.ranking_pairs_v1 enable row level security;
revoke all on bcr_stats.ranking_pairs_v1 from public,anon,authenticated;

-- 2. Un rang de double ou de mixte porte une paire : partner est renseigné, et seulement là.
-- matches : 15 ou plus pour un joueur seul ; matchs joués ensemble pour une paire.
-- Les rangs individuels de 17 sont retirés ici et recalculés à la fin de la migration (section 8).
delete from bcr_stats.rankings_v1;
alter table bcr_stats.rankings_v1
  add column partner text references bcr_actif.registre(id_bcr),
  drop constraint rankings_v1_board_scope_area_age_player_key,
  drop constraint rankings_v1_matches_check,
  add constraint rankings_v1_entry_key unique nulls not distinct (board,scope,area,age,player,partner),
  add constraint rankings_v1_pair_check check((partner is not null)=(board in ('MD','WD','XD'))),
  add constraint rankings_v1_pair_order_check check(partner is null or player<partner collate "C"),
  add constraint rankings_v1_matches_check check(matches>=15 or (partner is not null and matches>0));
create index rankings_partner on bcr_stats.rankings_v1(partner) where partner is not null;

-- 3. Actualisation des paires, à partir des places retenues par la cote v2 (tournois reconnus, disciplines classées).
-- Un match compte une fois par paire, quelle que soit la place lue.
create function bcr_stats.refresh_ranking_pairs_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 delete from ranking_pairs_v1;
 insert into ranking_pairs_v1(pool,player,partner,week,matches)
 select pool,a,b,wk,count(distinct (tournoi,jour,rencontre))::int
 from (select pool,tournoi,jour,rencontre,date_trunc('week',jour::timestamp)::date wk,
         case when player<partner collate "C" then player else partner end a,
         case when player<partner collate "C" then partner else player end b
       from rated_seats_v2() where pool in ('doubles','mixed') and partner is not null and partner<>player) s
 group by pool,a,b,wk;
 get diagnostics n=row_count;
 return n;
end $$;

-- 4. Classements à une date. Simple et Général : inchangés (17). Double et mixte : paires.
drop function bcr_stats.rankings_at_v1(date);
create function bcr_stats.rankings_at_v1(p_day date)
returns table(board text,scope text,area text,age text,rank int,player text,partner text,
  rating double precision,rd double precision,matches int,last_week date)
language sql stable set search_path=pg_catalog,bcr_stats as $$
 with cur as (
  select distinct on(player,pool) player,pool,rating,rd,total,period_start
  from ratings_v2 where period_start<=p_day order by player,pool,period_start desc
 ), listed as materialized (
  select ranking_board_v1(c.pool,p.gender) board,c.*,p.province,p.gender
  from cur c join ranking_players_v1 p using(player)
  where c.total>=15 and ranking_active_v1(c.period_start,p_day)
    and exists(select from bcr_app.directory d where d.id_bcr=c.player)
 ), ages as materialized (
  select distinct s.player,l.age from seats_v1 s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1
              where jour between (p_day-interval '12 months')::date and p_day) x) l
    on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.jour between (p_day-interval '12 months')::date and p_day and l.age ~ '^[UO][0-9]{1,2}$'
 ), overall as (
  select case gender when 'men' then 'OM' else 'OW' end board,player,province,
    avg(rating) rating,avg(rd) rd,sum(total)::int total,max(period_start) period_start
  from listed where gender is not null and board is not null group by player,gender,province
 ), solo as (
  select board,player,province,rating,rd,total,period_start from listed where board in ('MS','WS')
  union all select board,player,province,rating,rd,total,period_start from overall
 ), together as (
  select pool,player,partner,sum(matches)::int total,max(week) period_start
  from ranking_pairs_v1 where week<=p_day group by pool,player,partner
 ), pairs as (
  select case when t.pool='mixed' then 'XD' when a.gender='men' and b.gender='men' then 'MD'
           when a.gender='women' and b.gender='women' then 'WD' end board,
    t.player,t.partner,a.province pa,b.province pb,(a.rating+b.rating)/2 rating,
    sqrt(a.rd^2+b.rd^2)/2 rd,t.total,t.period_start
  from together t
  join listed a on a.player=t.player and a.pool=t.pool
  join listed b on b.player=t.partner and b.pool=t.pool
  where ranking_active_v1(t.period_start,p_day)
 ), expanded as (
  select l.board,g.scope,g.area,a.age,l.player,null::text partner,l.rating,l.rd,l.total,l.period_start
  from solo l
  cross join lateral (values ('canada',''),('province',l.province)) g(scope,area)
  cross join lateral (select '' age union all select x.age from ages x where x.player=l.player) a
  where l.board is not null and g.area is not null
  union all
  select p.board,g.scope,g.area,a.age,p.player,p.partner,p.rating,p.rd,p.total,p.period_start
  from pairs p
  cross join lateral (select 'canada' scope,'' area union select 'province',x from unnest(array[p.pa,p.pb]) x
                      where x is not null) g
  cross join lateral (select '' age union all select x.age from ages x join ages y on y.age=x.age and y.player=p.partner
                      where x.player=p.player) a
  where p.board is not null
 )
 select board,scope,area,age,
   (row_number() over(partition by board,scope,area,age
     order by rating desc,rd,total desc,player collate "C",partner collate "C"))::int,
   player,partner,rating,rd,total,period_start
 from expanded
$$;

-- Actualisation : mêmes dates de référence que 17 ; le rang précédent d'une paire est celui de la même paire.
create or replace function bcr_stats.refresh_rankings_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare today date:=(statement_timestamp() at time zone 'America/Montreal')::date; before date; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 before:=date_trunc('week',today::timestamp)::date-1;
 perform refresh_ranking_players_v1();
 perform refresh_ranking_pairs_v1();
 delete from rankings_v1;
 insert into rankings_v1(board,scope,area,age,rank,player,partner,previous_rank,rating,rd,matches,last_week)
 select c.board,c.scope,c.area,c.age,c.rank,c.player,c.partner,p.rank,c.rating,c.rd,c.matches,c.last_week
 from rankings_at_v1(today) c
 left join rankings_at_v1(before) p on (p.board,p.scope,p.area,p.age,p.player)=(c.board,c.scope,c.area,c.age,c.player)
   and p.partner is not distinct from c.partner;
 get diagnostics n=row_count;
 insert into rankings_state_v1(as_of,compared_to) values(today,before)
 on conflict(singleton) do update set as_of=excluded.as_of,compared_to=excluded.compared_to;
 return n;
end $$;

-- 5. Jalons de rang (22) : refresh_divisions_v1 crédite la colonne player ; le partenaire reçoit le même jalon.
create function bcr_stats.refresh_partner_milestones_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare st rankings_state_v1; wk date; n bigint:=0;
begin
 perform pg_advisory_xact_lock(63982572);
 select * into st from rankings_state_v1 where singleton;
 if found then
   wk:=date_trunc('week',st.as_of::timestamp)::date;
   insert into milestones_v1(player,pool,kind,version,week,rank,board)
   select r.partner,board_pool_v1(r.board),k.kind,'rankings-v1',wk,r.rank,r.board
   from rankings_v1 r join (values ('top_100',100),('top_50',50),('top_10',10),('number_1',1)) k(kind,lim) on r.rank<=k.lim
   where r.partner is not null and r.scope='canada' and r.age=''
     and (r.previous_rank is null or r.previous_rank>k.lim
       or not exists(select from milestones_v1 m where m.player=r.partner and m.pool=board_pool_v1(r.board)
         and m.kind=k.kind and m.version='rankings-v1'))
   on conflict(player,pool,kind,version,week) do nothing;
   get diagnostics n=row_count;
 end if;
 return n;
end $$;

create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 perform refresh_divisions_v1();
 perform refresh_partner_milestones_v1();
 return n;
end $$;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;

-- 6. Lecture. Une ligne de classement : players donne le ou les joueurs (ordre alphabétique pour une paire),
-- avec leur province, leur cote individuelle et leur division. id_bcr et name restent pour les anciennes
-- versions de l'app : pour une paire, id_bcr est le premier joueur et name « A / B ».
create function bcr_app.ranking_member(p_player text,p_pool text) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id_bcr',p_player,'name',(select nom from bcr_actif.registre where id_bcr=p_player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=p_player),
    'rating',(select round(v.rating::numeric,1) from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p_pool
      order by v.period_start desc limit 1),
    'division',bcr_app.division_card(p_player,p_pool))
$$;

create or replace function bcr_app.ranking_item(r bcr_stats.rankings_v1) returns jsonb
language sql stable set search_path=pg_catalog as $$
  with m as (
    select bcr_app.ranking_member(x.p,bcr_stats.board_pool_v1(r.board)) j
    from unnest(array[r.player,r.partner]) x(p) where x.p is not null
  ), ordered as (
    select coalesce(jsonb_agg(j order by j->>'name' collate "C",j->>'id_bcr' collate "C"),'[]') players from m
  )
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'kind',case when r.partner is null then 'player' else 'pair' end,
    'id_bcr',case when r.partner is null then r.player else o.players->0->>'id_bcr' end,
    'name',case when r.partner is null then (select nom from bcr_actif.registre where id_bcr=r.player)
      else (o.players->0->>'name')||' / '||(o.players->1->>'name') end,
    'province',case when r.partner is null then (select province from bcr_stats.ranking_players_v1 where player=r.player)
      when o.players->0->>'province'=o.players->1->>'province' then o.players->0->>'province' end,
    'players',case when r.partner is null then null else o.players end,
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week,
    'division',case when r.board in ('OM','OW') or r.partner is not null then null
      else bcr_app.division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
  from ordered o
$$;

-- Lecture publique d'une liste : signature et contrôles de 17 ; règles des paires ajoutées pour MD, WD, XD.
create or replace function public.bcr_rankings_v1(p_board text,p_scope text default 'canada',p_area text default null,
  p_age text default null,p_limit int default 50,p_offset int default 0,p_snapshot timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; a text:=coalesce(p_area,''); g text:=coalesce(p_age,'');
  total int; items jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD','OM','OW')
    or p_scope is null or p_scope not in ('canada','province')
    or (p_scope='canada' and p_area is not null)
    or (p_scope='province' and (p_area is null or p_area not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')))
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
    'entry',case when p_board in ('MD','WD','XD') then 'pair' else 'player' end,
    'rules',jsonb_build_object('min_matches',15,'inactive_after_months',12)
      ||case when p_board in ('MD','WD','XD') then jsonb_build_object('pair_rating','average',
        'pair_min_matches_each',15,'pair_together_within_months',12) else '{}' end,
    'total',total,'items',items,
    'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
end $$;

-- « Ma position » : rangs où la fiche figure seule ou en paire (partner = l'autre joueur de la paire).
-- Nouvel état no_ranked_pair : joueur établi et actif dans la discipline, sans paire classée.
create or replace function public.bcr_ranking_position_v1(p_player text)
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
      'of',(select count(*) from bcr_stats.rankings_v1 x where (x.board,x.scope,x.area,x.age)=(r.board,r.scope,r.area,r.age)),
      'partner',case when r.partner is not null then
        (select jsonb_build_object('id_bcr',g.id_bcr,'name',g.nom) from bcr_actif.registre g
          where g.id_bcr=case when r.player=p_player then r.partner else r.player end) end)
      order by r.board,case r.scope when 'canada' then 1 else 2 end,r.area,r.age,r.rank),'[]') into positions
    from bcr_stats.rankings_v1 r where r.player=p_player or r.partner=p_player;
  select jsonb_agg(jsonb_build_object('pool',p.pool,'board',bcr_stats.ranking_board_v1(p.pool,pl.gender),
      'matches',c.total,'last_week',c.period_start,
      'state',case when c.total is null then 'no_rating'
        when exists(select from bcr_stats.rankings_v1 r where (r.player=p_player or r.partner=p_player)
          and r.scope='canada' and r.age='' and r.board=bcr_stats.ranking_board_v1(p.pool,pl.gender)) then 'ranked'
        when c.total<15 then 'provisional'
        when not bcr_stats.ranking_active_v1(c.period_start,st.as_of) then 'inactive'
        when bcr_stats.ranking_board_v1(p.pool,pl.gender) is null then 'gender_unknown'
        when p.pool<>'singles' then 'no_ranked_pair'
        else 'pending_refresh' end,
      'division',bcr_app.division_card(p_player,p.pool),
      'matches_to_division',case when c.total is not null then bcr_app.division_missing(c.total) end) order by p.n) into pools
    from (values ('singles',1),('doubles',2),('mixed',3)) p(pool,n)
    left join lateral (select total,period_start from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p.pool
      order by period_start desc limit 1) c on true;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'id_bcr',p_player,'province',pl.province,'positions',positions,'pools',pools,
    'national',bcr_app.national_positions(p_player));
end $$;

-- Filtres : le compte par province ou par âge est un nombre d'entrées (paires pour MD, WD, XD).
create or replace function public.bcr_ranking_filters_v1(p_board text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; provinces jsonb; ages jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD','OM','OW') then return bcr_app.ranking_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(jsonb_build_object('province',area,'players',n,'entries',n) order by area),'[]') into provinces
    from (select area,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='province' and age='' group by area) x;
  select coalesce(jsonb_agg(jsonb_build_object('age',age,'players',n,'entries',n) order by age),'[]') into ages
    from (select age,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='canada' and age<>'' group by age) x;
  return jsonb_build_object('ok',true,'snapshot',stamp,'board',p_board,
    'entry',case when p_board in ('MD','WD','XD') then 'pair' else 'player' end,
    'provinces',provinces,'ages',ages);
end $$;

-- 7. Privilèges : mêmes RPC publiques qu'en 17, fonctions internes fermées.
revoke all on function bcr_app.ranking_member(text,text),bcr_app.ranking_item(bcr_stats.rankings_v1),
  public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text) to anon,authenticated;

-- 8. Recalcul immédiat des classements existants. Une installation vide reste non publiée.
do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_rankings_v1(); end if;
end $$;
