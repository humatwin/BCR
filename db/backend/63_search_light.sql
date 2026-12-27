-- 63 • Recherche et surveillance légères en mémoire. Requiert 25, 49 et 62. Une transaction.
-- Panne du 2026-12-26 (11 h 35 et 21 h 22) : la petite base garde peu de pages en mémoire vive. La première lecture
-- d'une page mise de côté prend environ 0,5 ms : 2 355 pages, 1 233 ms la première fois et 10 ms ensuite. « li »
-- lisait plus de 1 400 pages dispersées (participations et cotes de 380 joueurs) et dépassait parfois 3 s.
--  1. bcr_app.search_scores : l'indice de mise en avant de 25, calculé d'avance, dans moins de 100 pages.
--     Mêmes formules. Refait après chaque calcul des statistiques et à chaque nouveau jour de Montréal.
--     Conséquence : le nombre de tournois affiché suit les statistiques, comme les cotes, avec 15 minutes de retard au plus.
--  2. Index des matchs reçus, pour bcr-stats et la surveillance, qui relisaient toute la table.
--  3. Ménage quotidien de l'historique de pg_cron, jamais vidé (5 400 lignes par jour).
do $$ begin
  if to_regprocedure('bcr_app.player_prominence(text,date)') is null or to_regprocedure('bcr_app.cron_grace(text)') is null
  then raise exception '63 exige 25 et 62' using errcode='55000'; end if;
  if to_regclass('bcr_app.search_scores') is not null then raise exception '63 est déjà installée' using errcode='55000'; end if;
end $$;

create index reception_integree on bcr_actif.reception(recu) where etat='intégré';

create table bcr_app.search_scores (
  id_bcr text primary key,
  score double precision, best_rating double precision, best_pool text,
  tournaments integer not null
);
create table bcr_app.search_scores_state (
  singleton boolean primary key default true check(singleton),
  stats_at timestamptz, day date not null
);
alter table bcr_app.search_scores enable row level security;
alter table bcr_app.search_scores_state enable row level security;
revoke all on bcr_app.search_scores,bcr_app.search_scores_state from public,anon,authenticated,service_role;

create function bcr_app.search_scores_refresh() returns text
language plpgsql security definer set search_path=pg_catalog as $$
declare stats timestamptz; today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
begin
  perform pg_advisory_xact_lock(hashtextextended('bcr-search-scores',0));
  select refreshed_at into stats from bcr_stats.snapshot_v1 where singleton;
  if exists(select from bcr_app.search_scores_state where stats_at is not distinct from stats and day=today) then return 'unchanged'; end if;
  create temporary table search_scores_new on commit drop as
    with t as (select id_bcr,count(distinct tournoi)::int n from bcr_actif.participations
        where jour>=today-365 and id_bcr is not null group by id_bcr),
      r as (select distinct on (id_bcr) id_bcr,rating-rd prudent,rating,pool from bcr_app.ratings order by id_bcr,rating-rd desc,pool)
    select id_bcr,r.prudent+10*least(coalesce(t.n,0),10) score,r.rating best_rating,r.pool best_pool,coalesce(t.n,0) tournaments
      from t full join r using(id_bcr);
  -- Seules les lignes changées sont écrites ; la recherche reste ouverte pendant ce temps.
  delete from bcr_app.search_scores s where not exists(select from pg_temp.search_scores_new n where n.id_bcr=s.id_bcr);
  insert into bcr_app.search_scores as s select * from pg_temp.search_scores_new
    on conflict(id_bcr) do update set score=excluded.score,best_rating=excluded.best_rating,best_pool=excluded.best_pool,
      tournaments=excluded.tournaments
    where (s.score,s.best_rating,s.best_pool,s.tournaments)
      is distinct from (excluded.score,excluded.best_rating,excluded.best_pool,excluded.tournaments);
  drop table pg_temp.search_scores_new;
  insert into bcr_app.search_scores_state(stats_at,day) values(stats,today)
    on conflict(singleton) do update set stats_at=excluded.stats_at,day=excluded.day;
  return 'refreshed';
end $$;
revoke all on function bcr_app.search_scores_refresh() from public,anon,authenticated,service_role;
select bcr_app.search_scores_refresh();

-- Mêmes contrôles, mêmes mots, même ordre et mêmes champs que 25.
create or replace function public.bcr_find_profiles_v1(p_query text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[]; joined text;
begin
  if p_query is null or length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.profile_error('invalid_input'); end if;
  -- Chaque mot cherché doit commencer un mot du nom, dans n'importe quel ordre, accents, majuscules et traits
  -- d'union ignorés (correctif bcr_profiles_v1_search_words). Ordre (migration 25) : nom identique à la
  -- recherche, puis indice de mise en avant (cote prudente et tournois de l'année), puis les noms qui
  -- commencent par la recherche, puis l'ordre alphabétique.
  words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
  if cardinality(words)=0 then return bcr_app.profile_error('invalid_input'); end if;
  joined:=array_to_string(words,' ');
  with names as materialized (
    select id_bcr,nom,cle_interne,bcr_sync.norm(nom) plain from bcr_app.directory
  ), ranked as (
    select d.id_bcr,d.nom as name,case when d.cle_interne like 'amateur|%' then 'amateur' else 'competition' end as kind,
      d.plain=joined exact,starts_with(d.plain,joined) first,
      s.score,s.best_rating,s.best_pool,coalesce(s.tournaments,0) tournaments
    from names d left join bcr_app.search_scores s using(id_bcr)
    where not exists(select from unnest(words) w where position(' '||w in ' '||d.plain)=0)
    order by exact desc,s.score desc nulls last,first desc,lower(d.nom),d.id_bcr
    limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind,
      'best_rating',round(best_rating::numeric,1),'best_pool',best_pool,'tournaments',tournaments)
    order by exact desc,score desc nulls last,first desc,lower(name),id_bcr),'[]') into result
  from ranked;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Horaires décalés (« 4-59/15 ») : même tolérance que « */15 ».
create or replace function bcr_app.cron_grace(p_schedule text) returns interval
language sql immutable set search_path=pg_catalog as $$
  select case
    when p_schedule ~ '^\* \* \* \* \*$' then interval '15 minutes'
    when p_schedule ~ '^(\*|[0-9]+-59)/[0-9]+ \* \* \* \*$'
      then greatest(interval '20 minutes',4*make_interval(mins=>substring(p_schedule from '/([0-9]+)')::int))
    when split_part(p_schedule,' ',5)<>'*' then interval '8 days'
    when split_part(p_schedule,' ',3)<>'*' then interval '32 days'
    else interval '26 hours' end $$;

-- Tâches : « bcr-staging-… » sur staging, « bcr-… » en production, d'après la tâche de surveillance présente.
do $$
declare prefix text:=case when exists(select from cron.job where jobname='bcr-staging-monitor') then 'bcr-staging-' else 'bcr-' end;
begin
  perform cron.schedule(prefix||'recherche','4-59/15 * * * *','select bcr_app.search_scores_refresh();');
  -- Réussites des tâches fréquentes : 2 jours. Tout le reste, échecs compris : 60 jours.
  perform cron.schedule(prefix||'menage','37 8 * * *',$c$delete from cron.job_run_details d where start_time<now()-interval '60 days'
    or (start_time<now()-interval '2 days' and status='succeeded' and exists(select from cron.job j where j.jobid=d.jobid and j.schedule ~ '^[^ ]*\* \* \* \* \*$|^[^ ]+/[0-9]+ \* \* \* \*$'))$c$);
end $$;
