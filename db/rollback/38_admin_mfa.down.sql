-- Retrait de 38 : l'administration redevient possible avec une session sans 2FA (état de 09).
drop function public.bcr_admin_session_v1();
create or replace function bcr_app.usage_admin() returns boolean
language sql stable set search_path to 'pg_catalog' as $$
  select exists(select from bcr_app.user_roles where role='admin' and user_id=bcr_app.session_user_id())
$$;
