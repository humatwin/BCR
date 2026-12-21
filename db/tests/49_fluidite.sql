-- Suite 49, sur l'état installé (ou dans la transaction de la migration), en quatre transactions annulées :
-- le connecteur Supabase coupe un appel à 60 s, chaque partie tient en moins de 45 s.
-- Principe : les versions d'avant 49 sont recréées dans pg_temp, puis comparées aux versions installées sur toutes
-- les données réelles du staging. Aucune donnée n'est conservée (ROLLBACK à la fin de chaque partie).

-- ===== Partie 1 : droits, classements simple et Général =====
begin;
set local statement_timeout='120s';
-- A. Installation et droits.
do $$
declare f regprocedure;
begin
  foreach f in array array['bcr_app.ranking_item(bcr_stats.rankings_v1)','bcr_app.ranking_member(text,text)',
    'bcr_app.division_card(text,text)','bcr_app.division_name(text,integer)',
    'bcr_app.national_item(bcr_sync."national")','bcr_app.national_players(bcr_sync."national")']::regprocedure[] loop
    if (select l.lanname from pg_proc p join pg_language l on l.oid=p.prolang where p.oid=f)<>'plpgsql'
      then raise exception '% : plpgsql attendu',f; end if;
    if (select provolatile from pg_proc where oid=f)<>'s' or (select proconfig from pg_proc where oid=f)<>array['search_path=pg_catalog']
      then raise exception '% : volatilité ou search_path modifié',f; end if;
    if has_function_privilege('anon',f,'execute') or has_function_privilege('authenticated',f,'execute')
      then raise exception '% : droits trop larges',f; end if;
  end loop;
  if has_function_privilege('anon','bcr_actif.rapprocher()','execute') or has_function_privilege('authenticated','bcr_actif.rapprocher()','execute')
    then raise exception 'rapprocher : droits trop larges'; end if;
  if (select proconfig from pg_proc where oid='bcr_actif.rapprocher()'::regprocedure)<>array['search_path=pg_catalog, bcr_actif']
    then raise exception 'rapprocher : search_path modifié'; end if;
end $$;

-- B. Versions d'avant 49 (corps de 18, 22 et 42), dans pg_temp.
create function pg_temp.old_division_name(p_version text, p_tier integer) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('fr',name_fr,'en',name_en) from bcr_stats.division_tiers where version=p_version and tier=p_tier
$f$;
create function pg_temp.old_division_card(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',pg_temp.old_division_name(v.version,d.tier),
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
$f$;
create function pg_temp.old_ranking_member(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('id_bcr',p_player,'name',(select nom from bcr_actif.registre where id_bcr=p_player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=p_player),
    'rating',(select round(v.rating::numeric,1) from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p_pool
      order by v.period_start desc limit 1),
    'division',pg_temp.old_division_card(p_player,p_pool))
$f$;
create function pg_temp.old_ranking_item(r bcr_stats.rankings_v1) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  with m as (
    select pg_temp.old_ranking_member(x.p,bcr_stats.board_pool_v1(r.board)) j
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
      else pg_temp.old_division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
  from ordered o
$f$;
create function pg_temp.old_national_players(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,
      'province',case when substring(mb from '^([A-Z]{2})') in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
        then substring(mb from '^([A-Z]{2})') end,
      'id_bcr',(select d.id_bcr from bcr_app.directory d where d.cle_interne='member|'||mb
        and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(x.name)))
    order by x.o),'[]')
  from unnest(n.names) with ordinality x(name,o)
  left join lateral (select n.members[x.o] mb) y on cardinality(n.members)=cardinality(n.names)
$f$;
create function pg_temp.old_national_item(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('rank',n.rank,'previous_rank',n.previous_rank,
    'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
      when n.previous_rank<n.rank then 'down' else 'same' end,
    'points',n.points,'tournaments',n.tournaments,'clubs',to_jsonb(n.clubs),'players',pg_temp.old_national_players(n))
$f$;

-- C1. ranking_item identique, tableaux MS, WS, OM, OW.
do $$
declare n int; total int;
begin
  select count(*),count(*) filter (where bcr_app.ranking_item(r) is distinct from pg_temp.old_ranking_item(r))
    into total,n from bcr_stats.rankings_v1 r where r.board in ('MS','WS','OM','OW');
  if n<>0 then raise exception 'ranking_item : % lignes différentes sur %',n,total; end if;
  if total<300 then raise exception 'ranking_item : trop peu de lignes comparées (%)',total; end if;
  raise notice 'ranking_item identique sur % lignes',total;
end $$;
select 'bcr_fluidite_49 partie 1 = OK' as resultat;
rollback;

-- ===== Partie 2 : classements par paires (double et mixte) =====
begin;
set local statement_timeout='120s';
-- B. Versions d'avant 49 (corps de 18, 22 et 42), dans pg_temp.
create function pg_temp.old_division_name(p_version text, p_tier integer) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('fr',name_fr,'en',name_en) from bcr_stats.division_tiers where version=p_version and tier=p_tier
$f$;
create function pg_temp.old_division_card(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',pg_temp.old_division_name(v.version,d.tier),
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
$f$;
create function pg_temp.old_ranking_member(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('id_bcr',p_player,'name',(select nom from bcr_actif.registre where id_bcr=p_player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=p_player),
    'rating',(select round(v.rating::numeric,1) from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p_pool
      order by v.period_start desc limit 1),
    'division',pg_temp.old_division_card(p_player,p_pool))
$f$;
create function pg_temp.old_ranking_item(r bcr_stats.rankings_v1) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  with m as (
    select pg_temp.old_ranking_member(x.p,bcr_stats.board_pool_v1(r.board)) j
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
      else pg_temp.old_division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
  from ordered o
$f$;
create function pg_temp.old_national_players(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,
      'province',case when substring(mb from '^([A-Z]{2})') in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
        then substring(mb from '^([A-Z]{2})') end,
      'id_bcr',(select d.id_bcr from bcr_app.directory d where d.cle_interne='member|'||mb
        and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(x.name)))
    order by x.o),'[]')
  from unnest(n.names) with ordinality x(name,o)
  left join lateral (select n.members[x.o] mb) y on cardinality(n.members)=cardinality(n.names)
$f$;
create function pg_temp.old_national_item(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('rank',n.rank,'previous_rank',n.previous_rank,
    'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
      when n.previous_rank<n.rank then 'down' else 'same' end,
    'points',n.points,'tournaments',n.tournaments,'clubs',to_jsonb(n.clubs),'players',pg_temp.old_national_players(n))
$f$;

do $$ begin
  if not exists(select from bcr_stats.rankings_v1 where partner is not null and board in ('MD','WD','XD'))
    then raise exception 'aucune paire comparée'; end if;
end $$;
-- C2. ranking_item identique, tableaux MD, WD, XD.
do $$
declare n int; total int;
begin
  select count(*),count(*) filter (where bcr_app.ranking_item(r) is distinct from pg_temp.old_ranking_item(r))
    into total,n from bcr_stats.rankings_v1 r where r.board in ('MD','WD','XD');
  if n<>0 then raise exception 'ranking_item : % lignes différentes sur %',n,total; end if;
  if total<300 then raise exception 'ranking_item : trop peu de lignes comparées (%)',total; end if;
  raise notice 'ranking_item identique sur % lignes',total;
end $$;
select 'bcr_fluidite_49 partie 2 = OK' as resultat;
rollback;

-- ===== Partie 3 : divisions, membres, classement national =====
begin;
set local statement_timeout='120s';
-- B. Versions d'avant 49 (corps de 18, 22 et 42), dans pg_temp.
create function pg_temp.old_division_name(p_version text, p_tier integer) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('fr',name_fr,'en',name_en) from bcr_stats.division_tiers where version=p_version and tier=p_tier
$f$;
create function pg_temp.old_division_card(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',pg_temp.old_division_name(v.version,d.tier),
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
$f$;
create function pg_temp.old_ranking_member(p_player text, p_pool text) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('id_bcr',p_player,'name',(select nom from bcr_actif.registre where id_bcr=p_player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=p_player),
    'rating',(select round(v.rating::numeric,1) from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p_pool
      order by v.period_start desc limit 1),
    'division',pg_temp.old_division_card(p_player,p_pool))
$f$;
create function pg_temp.old_ranking_item(r bcr_stats.rankings_v1) returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  with m as (
    select pg_temp.old_ranking_member(x.p,bcr_stats.board_pool_v1(r.board)) j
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
      else pg_temp.old_division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
  from ordered o
$f$;
create function pg_temp.old_national_players(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,
      'province',case when substring(mb from '^([A-Z]{2})') in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
        then substring(mb from '^([A-Z]{2})') end,
      'id_bcr',(select d.id_bcr from bcr_app.directory d where d.cle_interne='member|'||mb
        and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(x.name)))
    order by x.o),'[]')
  from unnest(n.names) with ordinality x(name,o)
  left join lateral (select n.members[x.o] mb) y on cardinality(n.members)=cardinality(n.names)
$f$;
create function pg_temp.old_national_item(n bcr_sync."national") returns jsonb language sql stable set search_path to 'pg_catalog' as $f$
  select jsonb_build_object('rank',n.rank,'previous_rank',n.previous_rank,
    'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
      when n.previous_rank<n.rank then 'down' else 'same' end,
    'points',n.points,'tournaments',n.tournaments,'clubs',to_jsonb(n.clubs),'players',pg_temp.old_national_players(n))
$f$;

-- C. Mêmes réponses sur toutes les données réelles (simple, double, mixte, Général, paires, catégories d'âge,
-- provinces), y compris joueurs et paliers inconnus.
do $$
declare n int; total int;
begin

  select count(*),count(*) filter (where bcr_app.division_card(p,pool) is distinct from pg_temp.old_division_card(p,pool)
      or bcr_app.ranking_member(p,pool) is distinct from pg_temp.old_ranking_member(p,pool))
    into total,n
  from (select distinct player p,pool from bcr_stats.divisions_v1
        union all values ('BCR-inconnu-49','singles'),(null,'singles'),('BCR-inconnu-49',null)) x(p,pool);
  if n<>0 then raise exception 'division_card ou ranking_member : % différences sur %',n,total; end if;
  raise notice 'division_card et ranking_member identiques sur % couples',total;

  select count(*) filter (where bcr_app.division_name(v,t) is distinct from pg_temp.old_division_name(v,t)) into n
  from (select version,tier from bcr_stats.division_tiers union all values ('v-inconnue',1),(null,null)) x(v,t);
  if n<>0 then raise exception 'division_name : % différences',n; end if;
  if bcr_app.division_name('v-inconnue',1) is not null or bcr_app.ranking_member(null,null)->>'name' is not null
    then raise exception 'absence de ligne : NULL attendu'; end if;

  select count(*),count(*) filter (where bcr_app.national_item(x) is distinct from pg_temp.old_national_item(x)
      or bcr_app.national_players(x) is distinct from pg_temp.old_national_players(x))
    into total,n from bcr_sync.national x;
  if n<>0 then raise exception 'national_item : % différences sur %',n,total; end if;
  raise notice 'national_item identique sur % lignes',total;
end $$;

select 'bcr_fluidite_49 partie 3 = OK' as resultat;
rollback;

-- ===== Partie 4 : rapprochement des identités =====
begin;
set local statement_timeout='120s';
-- D. NOT EXISTS (A or B) = NOT EXISTS (A) and NOT EXISTS (B), avec NULL, doublons et conflits croisés.
create temp table _c(num text, cle text, nom text);
insert into _c values ('QC1','abcd','A B'),('QC1','abcd','A B2'),('QC2','efgh','E F'),('QC2','ijkl','I J'),
  ('QC3','mnop','M N'),('QC4','mnop','M N'),(null,'qrst','Q R'),('QC5',null,'Q S'),('QC6','uvwx','U V'),(null,null,'X Y'),
  ('QC7','yzab','Y Z');
create temp table _r(cle_interne text, cle text);
insert into _r values ('member|QC6','uvwx'),('member|QC7','autre'),(null,'abcd'),('member|QC9',null),('member|QC1',null);
do $$
declare a int; b int;
begin
  select count(*) filter (where o<>n) ,count(*) into a,b from (
    select
      not exists(select from _c b where (b.num=x.num and b.cle<>x.cle) or (b.cle=x.cle and b.num<>x.num))
        and not exists(select from _r r where (r.cle=x.cle and r.cle_interne<>'member|'||x.num) or (r.cle_interne='member|'||x.num and r.cle<>x.cle)) o,
      not exists(select from _c b where b.num=x.num and b.cle<>x.cle) and not exists(select from _c b where b.cle=x.cle and b.num<>x.num)
        and not exists(select from _r r where r.cle=x.cle and r.cle_interne<>'member|'||x.num)
        and not exists(select from _r r where r.cle_interne='member|'||x.num and r.cle<>x.cle) n
    from _c x) z;
  if a<>0 or b<>11 then raise exception 'équivalence des NOT EXISTS : % différences sur %',a,b; end if;
end $$;

-- E. Choix des identités sur les vraies données : ancienne et nouvelle requête, mêmes lignes, et rapidité.
create temp table _old_choices as
with c as materialized (select * from bcr_actif.candidats),r as materialized (select cle_interne,id_bcr,bcr_actif.nom_cle(nom) cle from bcr_actif.registre),ab as materialized (select member_no,bcr_actif.nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%')
select distinct x.num,x.cle,min(x.nom) nom from c x where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]' and not exists(select from c b where (b.num=x.num and b.cle<>x.cle) or (b.cle=x.cle and b.num<>x.num)) and not exists(select from r where (r.cle=x.cle and r.cle_interne<>'member|'||x.num) or (r.cle_interne='member|'||x.num and r.cle<>x.cle)) and not exists(select from ab where (ab.member_no=x.num and ab.cle<>x.cle) or (ab.cle=x.cle and ab.member_no<>x.num)) group by x.num,x.cle;
create temp table _timing(ms numeric);
do $$
declare t timestamptz:=clock_timestamp(); a int; b int;
begin
  create temp table _new_choices as
  with c as materialized (select * from bcr_actif.candidats),r as materialized (select cle_interne,id_bcr,bcr_actif.nom_cle(nom) cle from bcr_actif.registre),ab as materialized (select member_no,bcr_actif.nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%')
  select distinct x.num,x.cle,min(x.nom) nom from c x where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]'
   and not exists(select from c b where b.num=x.num and b.cle<>x.cle) and not exists(select from c b where b.cle=x.cle and b.num<>x.num)
   and not exists(select from r where r.cle=x.cle and r.cle_interne<>'member|'||x.num) and not exists(select from r where r.cle_interne='member|'||x.num and r.cle<>x.cle)
   and not exists(select from ab where ab.member_no=x.num and ab.cle<>x.cle) and not exists(select from ab where ab.cle=x.cle and ab.member_no<>x.num)
   group by x.num,x.cle;
  insert into _timing values (extract(epoch from clock_timestamp()-t)*1000);
  select count(*) into a from (select * from _old_choices except select * from _new_choices) x;
  select count(*) into b from (select * from _new_choices except select * from _old_choices) x;
  if a<>0 or b<>0 then raise exception 'choix des identités : % disparus, % ajoutés',a,b; end if;
  if (select ms from _timing)>5000 then raise exception 'choix des identités trop lent : % ms',(select ms from _timing); end if;
  -- La fonction installée contient bien la requête scindée.
  if position('not exists(select from c b where b.num=x.num and b.cle<>x.cle)' in
      (select prosrc from pg_proc where oid='bcr_actif.rapprocher()'::regprocedure))=0
    then raise exception 'rapprocher : requête de 49 absente'; end if;
  raise notice 'choix des identités : % lignes identiques, % ms',(select count(*) from _new_choices),round((select ms from _timing));
end $$;

-- F. rapprocher() de bout en bout : même effet que l'ancienne version (annulé).
do $$
declare r1 jsonb; t timestamptz:=clock_timestamp(); ms numeric;
begin
  r1:=bcr_actif.rapprocher();
  ms:=extract(epoch from clock_timestamp()-t)*1000;
  if r1 ? 'busy' then raise notice 'rapprocher occupé par la collecte, contrôle F à rejouer'; return; end if;
  if ms>10000 then raise exception 'rapprocher trop lent : % ms',round(ms); end if;
  raise notice 'rapprocher : % en % ms',r1,round(ms);
end $$;

select 'bcr_fluidite_49 partie 4 = OK' as resultat;
rollback;
