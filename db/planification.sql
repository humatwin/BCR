-- À appliquer après collecteurs.sql. Interface de recherche interne uniquement.
begin;
create or replace function bcr_sync.search(q text)
returns table(source text, key_text text, label text, detail text)
language sql stable strict set search_path=pg_catalog,bcr_sync as $$
 with words as (
  select array_agg('%'||w||'%') as patterns
  from unnest(string_to_array(norm(q),' ')) as tokens(w)
  where w<>'' and length(norm(q)) between 3 and 100
 )
 select * from (
   select 'ABC'::text,member_no,full_name,string_agg(class_label,', ' order by class_label)
   from current_abc,words where search_key like all(patterns) and full_name<>''
   group by member_no,full_name
   union all
   select 'CAN',tid::text,title,concat_ws(' · ',city,starts_on::text)
   from current_tournaments,words where search_key like all(patterns)
 ) matches order by 3,1,2 limit 50
$$;
revoke all on function bcr_sync.search(text) from public,anon,authenticated;
-- Deux tâches indépendantes. UTC sur le projet BCR.
select cron.schedule('bcr-ca-calendar','10 10 * * *',$job$select bcr_sync.refresh_feed('ca');$job$);
select cron.schedule('bcr-qc-abc','25 10 * * *',$job$select bcr_sync.refresh_feed('qc');$job$);
commit;
select jobname,schedule,active from cron.job where jobname in ('bcr-ca-calendar','bcr-qc-abc');