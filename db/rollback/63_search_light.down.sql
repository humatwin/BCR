-- Retrait de 63 : recherche de 25 et cron_grace de 62 rétablies à l'identique. L'historique pg_cron effacé ne revient pas.
select cron.unschedule(jobid) from cron.job where jobname in ('bcr-recherche','bcr-menage','bcr-staging-recherche','bcr-staging-menage');
create or replace function public.bcr_find_profiles_v1(p_query text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[]; joined text;
  since date:=(statement_timestamp() at time zone 'America/Toronto')::date-365;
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
  with hits as (
    select id_bcr,nom as name,case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end as kind,
      bcr_sync.norm(nom)=joined exact,starts_with(bcr_sync.norm(nom),joined) first
    from bcr_app.directory d
    where not exists(select from unnest(words) w where position(' '||w in ' '||bcr_sync.norm(d.nom))=0)
  ), ranked as (
    select h.*,p.score,p.best_rating,p.best_pool,p.tournaments
    from hits h cross join lateral bcr_app.player_prominence(h.id_bcr,since) p
    order by h.exact desc,p.score desc nulls last,h.first desc,lower(h.name),h.id_bcr
    limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind,
      'best_rating',round(best_rating::numeric,1),'best_pool',best_pool,'tournaments',tournaments)
    order by exact desc,score desc nulls last,first desc,lower(name),id_bcr),'[]') into result
  from ranked;
  return jsonb_build_object('ok',true,'items',result);
end $$;
create or replace function bcr_app.cron_grace(p_schedule text) returns interval
language sql immutable set search_path=pg_catalog as $$
  select case
    when p_schedule ~ '^\* \* \* \* \*$' then interval '15 minutes'
    when p_schedule ~ '^\*/[0-9]+ \* \* \* \*$'
      then greatest(interval '20 minutes',4*make_interval(mins=>substring(p_schedule from '^\*/([0-9]+)')::int))
    when split_part(p_schedule,' ',5)<>'*' then interval '8 days'
    when split_part(p_schedule,' ',3)<>'*' then interval '32 days'
    else interval '26 hours' end $$;
drop function bcr_app.search_scores_refresh();
drop table bcr_app.search_scores,bcr_app.search_scores_state;
drop index bcr_actif.reception_integree;
