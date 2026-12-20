-- Contrôle en lecture seule de 31 à 36 sur staging (aucune écriture, aucun compte de test).
-- Renvoie une ligne par contrôle : ok=false signale un écart à corriger avant toute suite.
with f(sig,hash) as (values
  ('bcr_analyst_access_v1(uuid,uuid)','7bf5c01bc2c6c100d488ebea44836433'),
  ('bcr_app.announcement_photo(uuid)','ecb9a2aa7f173f0228be33a368f43f5b'),
  ('bcr_announcement_photo_v1(uuid)','6732ade7e181e8df9855fba0d05a5977'),
  ('bcr_admin_highlight_publish_v1(uuid,boolean)','96d1d7d28dc3d6472c8e4735de871fe9'),
  ('bcr_admin_highlight_update_v1(uuid,text,text,text,text)','5ddf1c9c56527e695592c179679d3998'))
select 'empreinte '||f.sig as check, md5(pg_get_functiondef(p.oid)) is not distinct from f.hash as ok
from f left join pg_proc p on p.oid::regprocedure::text=f.sig
union all
select 'migrations 31 à 36 enregistrées', count(*)=6 from supabase_migrations.schema_migrations
 where name in ('bcr_claim_abc_order_v1','bcr_analyst_access_v1','bcr_announcement_photos',
  'bcr_highlight_publish','bcr_highlight_update','enable_cron_for_staging_upcoming_events')
union all
select 'liaison : ordre ABC Nom, Prénom', pg_get_functiondef('public.bcr_claim_profile_v1(text,text)'::regprocedure) like '%split_part(full_name, '','', 2)%'
union all
select 'analyst_accounts sous RLS, fermée aux clients', c.relrowsecurity
  and not has_table_privilege('authenticated',c.oid,'select') and not has_table_privilege('anon',c.oid,'select')
 from pg_class c where c.oid='bcr_app.analyst_accounts'::regclass
union all
select 'accès analyste réservé aux sessions', has_function_privilege('authenticated','public.bcr_analyst_access_v1(uuid,uuid)','execute')
  and not has_function_privilege('anon','public.bcr_analyst_access_v1(uuid,uuid)','execute')
union all
select 'photo d''annonce lisible par invité et session', has_function_privilege('anon','public.bcr_announcement_photo_v1(uuid)','execute')
  and has_function_privilege('authenticated','public.bcr_announcement_photo_v1(uuid)','execute')
union all
select 'publication et modification réservées aux sessions',
  not has_function_privilege('anon','public.bcr_admin_highlight_publish_v1(uuid,boolean)','execute')
  and not has_function_privilege('anon','public.bcr_admin_highlight_update_v1(uuid,text,text,text,text)','execute')
union all
select 'consentement : attestation administrateur (34)', prosrc like '%rights_verified_by is not null%'
 from pg_proc where oid='bcr_app.highlight_consented(uuid)'::regprocedure
union all
select 'schéma privé fermé aux clients', not has_schema_privilege('anon','bcr_app','usage')
  and not has_schema_privilege('authenticated','bcr_app','usage')
union all
select 'toutes les tables bcr_app sous RLS', bool_and(relrowsecurity)
 from pg_class where relnamespace='bcr_app'::regnamespace and relkind='r'
union all
select 'tâche cron unique et active (36)', count(*)=1 and bool_and(active and schedule='40 10 * * *'
  and command='select bcr_sync.upcoming_refresh(14);') from cron.job where jobname='bcr-staging-upcoming-14d'
order by 1;
