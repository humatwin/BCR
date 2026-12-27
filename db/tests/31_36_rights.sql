-- Droits de 31 à 36 et fermeture du schéma privé. Lecture seule, sur n'importe quelle base à jour ;
-- échoue au premier passage si un droit s'est élargi.
do $$ declare f text; begin
  select string_agg(label,' | ') into f from (
    select 'analyst_accounts sous RLS, fermée aux clients' label, c.relrowsecurity
      and not has_table_privilege('authenticated',c.oid,'select') and not has_table_privilege('anon',c.oid,'select') ok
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
    select 'schéma privé fermé aux clients', not has_schema_privilege('anon','bcr_app','usage')
      and not has_schema_privilege('authenticated','bcr_app','usage')
    union all
    select 'toutes les tables bcr_app sous RLS', bool_and(relrowsecurity)
     from pg_class where relnamespace='bcr_app'::regnamespace and relkind='r') x
  where ok is not true;
  if f is not null then raise exception 'Suite 31 à 36 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
