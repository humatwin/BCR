-- 69 • Divisions selon le rang : seuils tirés d'une part fixe des cotes, refaits une fois par saison. Une transaction après 53.
-- Demande de JN (2026-12-31). Les seuils fixes de 22 laissaient le nombre d'Élite suivre l'échelle de la cote.
-- Parts visées, toutes disciplines ensemble : Bronze 15 %, Argent 25 %, Or 30 %, Platine 20 %, Diamant 8 %, Élite 2 %.
-- Saison : à partir du premier lundi de septembre. Ses seuils viennent de la dernière cote d'avant la saison de chaque
-- joueur et discipline (15 matchs et plus), arrondis à la dizaine, puis enregistrés : ils ne bougent plus de la saison.
-- Une division ne change donc jamais sans match joué. La première saison connue reprend les seuils de la suivante.
-- Contrats publics inchangés : version « divisions-v2 », mêmes paliers, mêmes noms, mêmes champs.
-- À installer après 67 et 68 et la collecte provinciale. Si l'échelle de la cote change ensuite :
--   delete from bcr_stats.division_seasons where version='divisions-v2'; select bcr_stats.refresh_v1();
do $$ begin
  if to_regclass('bcr_stats.division_versions') is null or to_regprocedure('bcr_stats.settle_rank_milestones_v1()') is null
  then raise exception 'Les migrations 22 et 53 doivent être installées avant 69' using errcode='55000'; end if;
  if to_regclass('bcr_stats.division_seasons') is not null
  then raise exception '69 est déjà installée' using errcode='55000'; end if;
  -- 22 en production ; même corps sans ses commentaires sur le staging.
  if (select md5(prosrc) from pg_proc where oid='bcr_stats.refresh_divisions_v1()'::regprocedure)
    not in ('68aadbd4cffd73300c21b8cef117d6b6','e08c6cb01c673b21763ee17521cad775')
    or (select md5(prosrc) from pg_proc where oid='bcr_app.division_card(text,text)'::regprocedure)<>'887fcfb877c2f92d57571a9e120a3bf2'
    or not exists(select from bcr_stats.division_versions where version='divisions-v1' and active)
  then raise exception 'Divisions inattendues : comparer avec 22 et 49 avant d''installer 69' using errcode='55000'; end if;
end $$;

-- Part des cotes sous chaque palier. Une version sans parts garde ses seuils fixes (division_tiers).
create table bcr_stats.division_shares (
  version text not null, tier smallint not null check(tier>1),
  below numeric not null check(below>0 and below<1),
  primary key(version,tier), foreign key(version,tier) references bcr_stats.division_tiers
);
-- Seuils enregistrés d'une saison (année de son mois de septembre). ratings : nombre de cotes utilisées.
create table bcr_stats.division_seasons (
  version text not null, season int not null check(season between 2000 and 2200), tier smallint not null check(tier>1),
  min_rating int not null check(min_rating between 0 and 4000), ratings int not null,
  computed_at timestamptz not null default clock_timestamp(),
  primary key(version,season,tier), foreign key(version,tier) references bcr_stats.division_tiers
);
alter table bcr_stats.division_shares enable row level security;
alter table bcr_stats.division_seasons enable row level security;
revoke all on bcr_stats.division_shares,bcr_stats.division_seasons from public,anon,authenticated;

update bcr_stats.division_versions set active=false where version='divisions-v1';
insert into bcr_stats.division_versions(version,min_matches,demotion_buffer,active)
  select 'divisions-v2',min_matches,demotion_buffer,true from bcr_stats.division_versions where version='divisions-v1';
insert into bcr_stats.division_tiers(version,tier,min_rating,name_fr,name_en)
  select 'divisions-v2',tier,min_rating,name_fr,name_en from bcr_stats.division_tiers where version='divisions-v1';
insert into bcr_stats.division_shares(version,tier,below) values
  ('divisions-v2',2,0.15),('divisions-v2',3,0.40),('divisions-v2',4,0.70),('divisions-v2',5,0.90),('divisions-v2',6,0.98);

create function bcr_stats.division_season_v1(p_week date) returns int
language sql immutable set search_path=pg_catalog as $$
 select extract(year from p_week)::int-(extract(month from p_week)<9)::int
$$;

-- Seuils des paliers 2 à n d'une semaine : ceux de sa saison, sinon de la précédente, sinon de la suivante, sinon les fixes.
create function bcr_stats.division_mins_v1(p_version text,p_week date) returns int[]
language plpgsql stable set search_path=pg_catalog,bcr_stats as $$
declare y int; s int:=division_season_v1(p_week); m int[];
begin
 select max(season) into y from division_seasons where version=p_version and season<=s;
 if y is null then select min(season) into y from division_seasons where version=p_version; end if;
 if y is null then select array_agg(min_rating order by tier) into m from division_tiers where version=p_version and tier>1;
 else select array_agg(min_rating order by tier) into m from division_seasons where version=p_version and season=y; end if;
 return m;
end $$;

-- Enregistre les seuils des saisons commencées qui n'en ont pas, puis met à jour l'échelle affichée.
-- Moins de 200 cotes, ou paliers trop serrés pour le tampon : rien n'est enregistré, les seuils voisins servent.
create function bcr_stats.fix_division_seasons_v1(p_version text) returns int
language plpgsql set search_path=pg_catalog,bcr_stats as $$
declare v division_versions; shares float8[]; y int; m int[]; k int; added int:=0; last_week date;
begin
 select * into v from division_versions where version=p_version;
 select array_agg(below::float8 order by tier) into shares from division_shares where version=p_version;
 if shares is null then return 0; end if;
 select max(period_start) into last_week from ratings_v2;
 for y in select distinct division_season_v1(period_start) from ratings_v2
     except select season from division_seasons where version=p_version order by 1 loop
   select array(select (round(q/10)*10)::int from unnest(percentile_cont(shares) within group (order by rating)) with ordinality u(q,i) order by i),count(*)
     into m,k from (select distinct on (player,pool) rating,total from ratings_v2
       where division_season_v1(period_start)<y order by player,pool,period_start desc) x where total>=v.min_matches;
   continue when k<200 or m[1]-v.demotion_buffer<0
     or exists(select from unnest(m) with ordinality a(q,i) where i>1 and q-m[i-1]<=v.demotion_buffer);
   insert into division_seasons(version,season,tier,min_rating,ratings) select p_version,y,i+1,q,k from unnest(m) with ordinality a(q,i);
   added:=added+1;
 end loop;
 if last_week is not null then
   m:=division_mins_v1(p_version,last_week);
   update division_tiers set min_rating=m[tier-1] where version=p_version and tier>1 and min_rating is distinct from m[tier-1];
 end if;
 return added;
end $$;

-- Corps de 22 : seuls changent l'appel ci-dessus et les seuils, lus pour la saison de chaque semaine.
create or replace function bcr_stats.refresh_divisions_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare v division_versions; mins int[]; rec record; cur text:=''; prev int; t int; n bigint;
  a_player text[]:='{}'; a_pool text[]:='{}'; a_week date[]:='{}'; a_rating int[]:='{}'; a_tier int[]:='{}';
  st rankings_state_v1; wk date;
begin
 perform pg_advisory_xact_lock(63982572);
 select * into v from division_versions where active;
 if not found then raise exception 'Aucune version de divisions active' using errcode='55000'; end if;
 perform fix_division_seasons_v1(v.version);
 select array_agg(min_rating order by tier) filter (where tier>1) into mins from division_tiers where version=v.version;
 if not exists(select from division_tiers where version=v.version and tier=1)
   or (select count(*) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or (select max(tier) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or exists(select from unnest(mins) with ordinality a(m,i) where i>1 and m-mins[i-1]<=v.demotion_buffer)
   or (array_length(mins,1)>0 and mins[1]-v.demotion_buffer<0)
 then raise exception 'Paliers de % incohérents', v.version using errcode='55000'; end if;

 for rec in with w as materialized (
     select period_start,division_mins_v1(v.version,period_start) mins from (select distinct period_start from ratings_v2) d)
   select r.player,r.pool,r.period_start,round(r.rating)::int r,w.mins from ratings_v2 r join w using(period_start)
   where r.total>=v.min_matches order by r.player,r.pool,r.period_start loop
   if rec.player||'|'||rec.pool<>cur then cur:=rec.player||'|'||rec.pool; prev:=null; end if;
   t:=division_step_v1(rec.mins,v.demotion_buffer,rec.r,prev);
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

-- Carte d'un joueur : les seuils sont ceux de la saison de sa dernière semaine jouée, comme son palier.
create or replace function bcr_app.division_card(p_player text,p_pool text) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare v bcr_stats.division_versions; d bcr_stats.divisions_v1; m int[]; since date;
begin
 select * into v from bcr_stats.division_versions where active;
 select * into d from bcr_stats.divisions_v1 s
   where s.version=v.version and s.player=p_player and s.pool=p_pool order by s.period_start desc limit 1;
 if not found then return null; end if;
 m:=bcr_stats.division_mins_v1(v.version,d.period_start);
 select min(s.period_start) into since from bcr_stats.divisions_v1 s
   where s.version=v.version and s.player=p_player and s.pool=p_pool
     and s.period_start>coalesce((select max(o.period_start) from bcr_stats.divisions_v1 o
       where o.version=v.version and o.player=p_player and o.pool=p_pool and o.tier<>d.tier),'-infinity'::date);
 return jsonb_build_object('version',v.version,'tier',d.tier,'name',bcr_app.division_name(v.version,d.tier),
   'min_rating',case when d.tier>1 then m[d.tier-1] end,'rating',d.rating,
   'demotion_below',case when d.tier>1 then m[d.tier-1]-v.demotion_buffer end,'since',since,
   'next',case when d.tier<=cardinality(m) then jsonb_build_object('tier',d.tier+1,
     'name',bcr_app.division_name(v.version,d.tier+1),'min_rating',m[d.tier],'points_to_go',m[d.tier]-d.rating) end);
end $$;

revoke all on function bcr_stats.division_season_v1(date),bcr_stats.division_mins_v1(text,date),
  bcr_stats.fix_division_seasons_v1(text),bcr_stats.refresh_divisions_v1(),bcr_app.division_card(text,text)
  from public,anon,authenticated,service_role;

-- Les jalons de division de v1 feraient doublon avec ceux de v2 sur une fiche. Le retrait les recalcule.
delete from bcr_stats.milestones_v1 where version='divisions-v1' and kind in ('division_first','division_up');
do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_divisions_v1(); end if;
end $$;
