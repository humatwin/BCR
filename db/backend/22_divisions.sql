-- 22 • Divisions et jalons de la cote BCR. Une transaction après 18 (21 est réservée aux notifications, étape 14).
-- Divisions versionnées tirées de la cote publiée (v2), par discipline, calculées à l'actualisation et jamais
-- pendant une lecture. Aucune division sous le nombre de matchs de la version (15 en v1). Tampon de descente
-- (25 points en v1) : on monte dès le seuil, on ne redescend que sous le seuil moins le tampon.
-- Les noms des divisions vivent dans bcr_stats.division_tiers : les renommer ne change aucun contrat,
-- l'app ne garde que le palier (tier) pour la couleur. Jalons tirés des vrais résultats, clé unique
-- (joueur, discipline, type, version, semaine). Aucune donnée de collecte ni aucune cote n'est modifiée.
do $$ begin
  if to_regclass('bcr_stats.rankings_v1') is null or to_regprocedure('bcr_app.national_positions(text)') is null
  then raise exception 'Les migrations 17 et 18 doivent être installées avant 22' using errcode='55000'; end if;
  if to_regclass('bcr_stats.division_versions') is not null
  then raise exception '22 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Règles versionnées. Une seule version active à la fois.
create table bcr_stats.division_versions (
  version text primary key check(version ~ '^divisions-v[0-9]+$'),
  min_matches int not null check(min_matches between 1 and 1000),
  demotion_buffer int not null check(demotion_buffer between 0 and 500),
  active boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);
create unique index division_versions_active on bcr_stats.division_versions(active) where active;
-- Palier 1 sans seuil (plancher). Les seuils doivent croître ; vérifiés à chaque actualisation.
create table bcr_stats.division_tiers (
  version text not null references bcr_stats.division_versions,
  tier smallint not null check(tier between 1 and 12),
  min_rating int check(min_rating between 0 and 4000),
  name_fr text not null check(length(name_fr) between 1 and 40),
  name_en text not null check(length(name_en) between 1 and 40),
  primary key(version,tier),
  check((tier=1)=(min_rating is null))
);
insert into bcr_stats.division_versions(version,min_matches,demotion_buffer,active) values('divisions-v1',15,25,true);
insert into bcr_stats.division_tiers(version,tier,min_rating,name_fr,name_en) values
  ('divisions-v1',1,null,'Bronze','Bronze'),
  ('divisions-v1',2,1400,'Argent','Silver'),
  ('divisions-v1',3,1550,'Or','Gold'),
  ('divisions-v1',4,1700,'Platine','Platinum'),
  ('divisions-v1',5,1850,'Diamant','Diamond'),
  ('divisions-v1',6,2000,'Élite','Elite');

-- 2. Données calculées à l'actualisation.
-- Division de chaque semaine jouée, dès que le joueur atteint le nombre de matchs de la version.
-- rating : cote v2 arrondie à l'entier, comme elle est affichée.
create table bcr_stats.divisions_v1 (
  version text not null references bcr_stats.division_versions,
  player text not null references bcr_actif.registre(id_bcr),
  pool text not null check(pool in ('singles','doubles','mixed')),
  period_start date not null,
  rating int not null, tier smallint not null,
  primary key(version,player,pool,period_start),
  foreign key(version,tier) references bcr_stats.division_tiers
);
-- Jalons. version : celle des divisions pour division_first / division_up, bcr-glicko2-v2 pour personal_best,
-- rankings-v1 pour les rangs. week : lundi de la semaine (Montréal).
create table bcr_stats.milestones_v1 (
  player text not null references bcr_actif.registre(id_bcr),
  pool text not null check(pool in ('singles','doubles','mixed')),
  kind text not null check(kind in ('division_first','division_up','personal_best','top_100','top_50','top_10','number_1')),
  version text not null check(length(version) between 1 and 40),
  week date not null check(extract(isodow from week)=1),
  tier smallint check(tier between 1 and 12),
  rating int, rank int check(rank>0),
  board text check(board in ('MS','WS','MD','WD','XD')),
  recorded_at timestamptz not null default clock_timestamp(),
  primary key(player,pool,kind,version,week),
  check((kind in ('division_first','division_up'))=(tier is not null)),
  check((kind in ('top_100','top_50','top_10','number_1'))=(rank is not null and board is not null))
);
create index milestones_player_week on bcr_stats.milestones_v1(player,week desc);
alter table bcr_stats.division_versions enable row level security;
alter table bcr_stats.division_tiers enable row level security;
alter table bcr_stats.divisions_v1 enable row level security;
alter table bcr_stats.milestones_v1 enable row level security;
revoke all on bcr_stats.division_versions,bcr_stats.division_tiers,bcr_stats.divisions_v1,bcr_stats.milestones_v1
  from public,anon,authenticated;

-- 3. Règles pures.
-- p_mins : seuils des paliers 2 à n, croissants. Montée immédiate, descente sous le seuil moins le tampon.
create function bcr_stats.division_step_v1(p_mins int[],p_buffer int,p_rating int,p_previous int) returns int
language plpgsql immutable set search_path=pg_catalog as $$
declare up int:=1; down int:=1; i int;
begin
 for i in 1..coalesce(array_length(p_mins,1),0) loop
   if p_rating>=p_mins[i] then up:=i+1; end if;
   if p_rating>=p_mins[i]-p_buffer then down:=i+1; end if;
 end loop;
 if p_previous is null or up>=p_previous then return up; end if;
 return least(p_previous,down);
end $$;

create function bcr_stats.board_pool_v1(p_board text) returns text
language sql immutable set search_path=pg_catalog as $$
 select case when p_board in ('MS','WS') then 'singles' when p_board in ('MD','WD') then 'doubles'
   when p_board='XD' then 'mixed' end
$$;

-- 4. Actualisation : divisions, puis jalons. Sous le verrou de l'actualisation.
create function bcr_stats.refresh_divisions_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare v division_versions; mins int[]; rec record; cur text:=''; prev int; t int; n bigint;
  a_player text[]:='{}'; a_pool text[]:='{}'; a_week date[]:='{}'; a_rating int[]:='{}'; a_tier int[]:='{}';
  st rankings_state_v1; wk date;
begin
 perform pg_advisory_xact_lock(63982572);
 select * into v from division_versions where active;
 if not found then raise exception 'Aucune version de divisions active' using errcode='55000'; end if;
 select array_agg(min_rating order by tier) filter (where tier>1) into mins from division_tiers where version=v.version;
 if not exists(select from division_tiers where version=v.version and tier=1)
   or (select count(*) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or (select max(tier) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or exists(select from unnest(mins) with ordinality a(m,i) where i>1 and m-mins[i-1]<=v.demotion_buffer)
   or (array_length(mins,1)>0 and mins[1]-v.demotion_buffer<0)
 then raise exception 'Paliers de % incohérents', v.version using errcode='55000'; end if;

 for rec in select player,pool,period_start,round(rating)::int r from ratings_v2
   where total>=v.min_matches order by player,pool,period_start loop
   if rec.player||'|'||rec.pool<>cur then cur:=rec.player||'|'||rec.pool; prev:=null; end if;
   t:=division_step_v1(mins,v.demotion_buffer,rec.r,prev);
   a_player:=a_player||rec.player; a_pool:=a_pool||rec.pool; a_week:=a_week||rec.period_start;
   a_rating:=a_rating||rec.r; a_tier:=a_tier||t; prev:=t;
 end loop;
 delete from divisions_v1;
 insert into divisions_v1(version,player,pool,period_start,rating,tier)
   select v.version,x.p,x.o,x.w,x.r,x.t from unnest(a_player,a_pool,a_week,a_rating,a_tier) x(p,o,w,r,t);
 get diagnostics n=row_count;

 -- Jalons tirés de la cote : recalculés en entier (une correction tardive peut en retirer ou en déplacer).
 -- Les jalons d'une version de divisions inactive sont conservés tels quels.
 create temp table pg_temp.derived_milestones on commit drop as
 select player,pool,kind,version,week,tier,rating from (
   select distinct on (player,pool) player,pool,'division_first'::text kind,version,period_start week,tier::smallint tier,rating
   from divisions_v1 order by player,pool,period_start
 ) f
 union all
 select player,pool,'division_up',version,period_start,tier,rating from (
   select d.*,lag(tier) over(partition by player,pool order by period_start) pt from divisions_v1 d
 ) u where pt is not null and tier>pt
 union all
 select player,pool,'personal_best','bcr-glicko2-v2',period_start,null,r from (
   select player,pool,period_start,round(rating)::int r,
     max(round(rating)::int) over(partition by player,pool order by period_start
       rows between unbounded preceding and 1 preceding) pm
   from ratings_v2 where total>=v.min_matches
 ) b where pm is not null and r>pm;
 delete from milestones_v1 m
   where ((m.kind in ('division_first','division_up') and m.version=v.version)
       or (m.kind='personal_best' and m.version='bcr-glicko2-v2'))
     and not exists(select from pg_temp.derived_milestones d
       where (d.player,d.pool,d.kind,d.version,d.week)=(m.player,m.pool,m.kind,m.version,m.week));
 insert into milestones_v1(player,pool,kind,version,week,tier,rating)
   select player,pool,kind,version,week,tier,rating from pg_temp.derived_milestones
 on conflict(player,pool,kind,version,week) do update set tier=excluded.tier,rating=excluded.rating
   where (milestones_v1.tier,milestones_v1.rating) is distinct from (excluded.tier,excluded.rating);
 drop table pg_temp.derived_milestones;

 -- Jalons de rang : notés à partir de l'installation (l'historique des rangs n'est pas conservé), jamais retirés.
 -- Entrée dans un seuil de la liste canadienne toutes catégories de la discipline, ou première fois.
 select * into st from rankings_state_v1 where singleton;
 if found then
   wk:=date_trunc('week',st.as_of::timestamp)::date;
   insert into milestones_v1(player,pool,kind,version,week,rank,board)
   select r.player,board_pool_v1(r.board),k.kind,'rankings-v1',wk,r.rank,r.board
   from rankings_v1 r join (values ('top_100',100),('top_50',50),('top_10',10),('number_1',1)) k(kind,lim) on r.rank<=k.lim
   where r.scope='canada' and r.age='' and r.board in ('MS','WS','MD','WD','XD')
     and (r.previous_rank is null or r.previous_rank>k.lim
       or not exists(select from milestones_v1 m where m.player=r.player and m.pool=board_pool_v1(r.board)
         and m.kind=k.kind and m.version='rankings-v1'))
   on conflict(player,pool,kind,version,week) do nothing;
 end if;
 return n;
end $$;

-- L'actualisation de 17 (places, v1, v2, classements) est conservée ; les divisions suivent dans la même transaction.
create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 perform refresh_divisions_v1();
 return n;
end $$;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;

-- 5. Lecture. Carte de division d'une fiche dans une discipline : null sans division.
create function bcr_app.division_name(p_version text,p_tier int) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select jsonb_build_object('fr',name_fr,'en',name_en) from bcr_stats.division_tiers where version=p_version and tier=p_tier
$$;

create function bcr_app.division_card(p_player text,p_pool text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',bcr_app.division_name(v.version,d.tier),
   'min_rating',t.min_rating,'rating',d.rating,
   'demotion_below',case when d.tier>1 then t.min_rating-v.demotion_buffer end,
   'since',(select min(s.period_start) from bcr_stats.divisions_v1 s
     where s.version=v.version and s.player=p_player and s.pool=p_pool
       and s.period_start>coalesce((select max(o.period_start) from bcr_stats.divisions_v1 o
         where o.version=v.version and o.player=p_player and o.pool=p_pool and o.tier<>d.tier),'-infinity'::date)),
   'next',(select jsonb_build_object('tier',x.tier,'name',jsonb_build_object('fr',x.name_fr,'en',x.name_en),
       'min_rating',x.min_rating,'points_to_go',x.min_rating-d.rating)
     from bcr_stats.division_tiers x where x.version=v.version and x.tier=d.tier+1))
 from bcr_stats.division_versions v
 join lateral (select s.tier,s.rating from bcr_stats.divisions_v1 s
   where s.version=v.version and s.player=p_player and s.pool=p_pool order by s.period_start desc limit 1) d on true
 join bcr_stats.division_tiers t on t.version=v.version and t.tier=d.tier
 where v.active
$$;

-- Matchs reconnus qui manquent pour obtenir une division (0 si atteint).
create function bcr_app.division_missing(p_total int) returns int
language sql stable set search_path=pg_catalog as $$
 select greatest(v.min_matches-coalesce(p_total,0),0) from bcr_stats.division_versions v where v.active
$$;

-- 6. Contrats existants remplacés à signature constante, avec la division ajoutée.
create or replace function bcr_app.ranking_item(r bcr_stats.rankings_v1)
returns jsonb language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'id_bcr',r.player,'name',(select nom from bcr_actif.registre where id_bcr=r.player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=r.player),
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week,
    'division',case when r.board in ('OM','OW') then null else bcr_app.division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
$$;

create or replace function public.bcr_profile_v1(p_player text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  r bcr_app.directory; holder uuid; self boolean; item text; info jsonb:='{}'; rev bigint:=0;
  adult boolean; current_ratings jsonb;
begin
  select * into r from bcr_app.directory where id_bcr=p_player;
  if not found then return bcr_app.profile_error('unavailable'); end if;
  holder:=bcr_app.profile_owner(p_player);
  self:=coalesce(holder=bcr_app.session_user_id(),false);
  if holder is not null then
    select age_band='adult' and blocked_at is null into adult from bcr_app.account_settings where user_id=holder;
    if self or adult then
      select fields,revision into info,rev from bcr_app.profile_details where id_bcr=p_player and author_id=holder;
      info:=coalesce(info,'{}');
      foreach item in array array['avatar','cover'] loop
        if info ? item and not exists(select from bcr_app.media_files f join bcr_app.media m using(media_id)
          where m.media_id=(info->>item)::uuid and m.author_id=holder and f.state='ready' and f.use_case=item
            and (self or f.published_at<=statement_timestamp())) then info:=info-item; end if;
      end loop;
    end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('pool',pool,'rating',round(rating::numeric,1),
    'uncertainty',round(rd::numeric,1),'matches',total,'version',version,
    'division',bcr_app.division_card(p_player,pool),'matches_to_division',bcr_app.division_missing(total)) order by pool),'[]')
    into current_ratings
    from bcr_app.ratings where id_bcr=p_player;
  return jsonb_build_object('ok',true,'id_bcr',r.id_bcr,'name',r.nom,
    'kind',case when r.cle_interne like 'amateur|%' then 'amateur' else 'competition' end,
    'fields',info,'ratings',current_ratings,'can_edit',self,
    'revision',case when self then coalesce(rev,0) end);
end $$;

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
      'of',(select count(*) from bcr_stats.rankings_v1 x where (x.board,x.scope,x.area,x.age)=(r.board,r.scope,r.area,r.age)))
      order by r.board,case r.scope when 'canada' then 1 else 2 end,r.age),'[]') into positions
    from bcr_stats.rankings_v1 r where r.player=p_player;
  select jsonb_agg(jsonb_build_object('pool',p.pool,'board',bcr_stats.ranking_board_v1(p.pool,pl.gender),
      'matches',c.total,'last_week',c.period_start,
      'state',case when c.total is null then 'no_rating'
        when exists(select from bcr_stats.rankings_v1 r where r.player=p_player and r.scope='canada' and r.age=''
          and r.board=bcr_stats.ranking_board_v1(p.pool,pl.gender)) then 'ranked'
        when c.total<15 then 'provisional'
        when not bcr_stats.ranking_active_v1(c.period_start,st.as_of) then 'inactive'
        when bcr_stats.ranking_board_v1(p.pool,pl.gender) is null then 'gender_unknown'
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

-- 7. Nouvelles lectures publiques.
-- Échelle des divisions de la version active, avec le nombre de joueurs par palier (division actuelle).
create function public.bcr_divisions_v1(p_pool text default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare v bcr_stats.division_versions; tiers jsonb;
begin
  if p_pool is not null and p_pool not in ('singles','doubles','mixed') then return bcr_app.ranking_error('invalid_input'); end if;
  select * into v from bcr_stats.division_versions where active;
  with cur as (
    select distinct on (d.player,d.pool) d.pool,d.tier from bcr_stats.divisions_v1 d
    where d.version=v.version and (p_pool is null or d.pool=p_pool)
      and exists(select from bcr_app.directory x where x.id_bcr=d.player)
    order by d.player,d.pool,d.period_start desc
  )
  select jsonb_agg(jsonb_build_object('tier',t.tier,'name',jsonb_build_object('fr',t.name_fr,'en',t.name_en),
      'min_rating',t.min_rating,
      'max_rating',(select n.min_rating-1 from bcr_stats.division_tiers n where n.version=t.version and n.tier=t.tier+1),
      'players',(select jsonb_object_agg(p.pool,(select count(*) from cur c where c.pool=p.pool and c.tier=t.tier))
        from (values ('singles'),('doubles'),('mixed')) p(pool) where p_pool is null or p.pool=p_pool))
    order by t.tier) into tiers
  from bcr_stats.division_tiers t where t.version=v.version;
  return jsonb_build_object('ok',true,'snapshot',(select refreshed_at from bcr_stats.snapshot_v1 where singleton),
    'version',v.version,'rules',jsonb_build_object('min_matches',v.min_matches,'demotion_buffer',v.demotion_buffer,
      'rating','bcr-glicko2-v2','rounding','integer'),
    'pool',p_pool,'tiers',coalesce(tiers,'[]'));
end $$;

create function bcr_app.milestone_title(k text,p_version text,p_tier int,p_rating int) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select case k
   when 'division_first' then jsonb_build_object('fr','Première division : '||(n->>'fr'),'en','First division: '||(n->>'en'))
   when 'division_up' then jsonb_build_object('fr','Promotion : '||(n->>'fr'),'en','Promoted: '||(n->>'en'))
   when 'personal_best' then jsonb_build_object('fr','Record personnel : '||p_rating,'en','Personal best: '||p_rating)
   when 'top_100' then jsonb_build_object('fr','Top 100 au Canada','en','Top 100 in Canada')
   when 'top_50' then jsonb_build_object('fr','Top 50 au Canada','en','Top 50 in Canada')
   when 'top_10' then jsonb_build_object('fr','Top 10 au Canada','en','Top 10 in Canada')
   when 'number_1' then jsonb_build_object('fr','N° 1 au Canada','en','No. 1 in Canada') end
 from (select bcr_app.division_name(p_version,p_tier) n) x
$$;

-- Jalons d'une fiche, du plus récent au plus ancien.
create function public.bcr_player_milestones_v1(p_player text,p_pool text default null,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare total int; items jsonb;
begin
  if p_player is null or length(p_player)>60 or (p_pool is not null and p_pool not in ('singles','doubles','mixed'))
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
  then return bcr_app.ranking_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.ranking_error('player_unavailable'); end if;
  select count(*) into total from bcr_stats.milestones_v1 m where m.player=p_player and (p_pool is null or m.pool=p_pool);
  select coalesce(jsonb_agg(x.item order by x.o),'[]') into items from (
    select row_number() over(order by m.week desc,
        array_position(array['number_1','top_10','top_50','top_100','division_up','division_first','personal_best'],m.kind),
        m.pool) o,
      jsonb_build_object('pool',m.pool,'kind',m.kind,'version',m.version,'week',m.week,
        'title',bcr_app.milestone_title(m.kind,m.version,m.tier,m.rating),
        'division',case when m.tier is not null then jsonb_build_object('tier',m.tier,'name',bcr_app.division_name(m.version,m.tier)) end,
        'rating',m.rating,'rank',m.rank,'board',m.board,'recorded_at',m.recorded_at) item
    from bcr_stats.milestones_v1 m where m.player=p_player and (p_pool is null or m.pool=p_pool)
    order by 1 offset p_offset limit p_limit) x;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'pool',p_pool,'total',total,'items',items,
    'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
end $$;

-- 8. Privilèges.
revoke all on function bcr_app.division_name(text,int),bcr_app.division_card(text,text),bcr_app.division_missing(int),
  bcr_app.milestone_title(text,text,int,int),bcr_app.ranking_item(bcr_stats.rankings_v1),
  public.bcr_profile_v1(text),public.bcr_ranking_position_v1(text),
  public.bcr_divisions_v1(text),public.bcr_player_milestones_v1(text,text,int,int)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_profile_v1(text),public.bcr_ranking_position_v1(text),
  public.bcr_divisions_v1(text),public.bcr_player_milestones_v1(text,text,int,int) to anon,authenticated;

do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_divisions_v1(); end if;
end $$;
