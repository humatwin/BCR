-- 38 • Administration réservée au site web admin, avec double authentification (2FA).
-- Demande du propriétaire (2026-12-20) : l'administration quitte l'app iPhone pour un site web séparé. Le compte
-- garde son rôle admin en base (le site en a besoin) et reste utilisable comme athlète dans l'app.
--
-- Règle : bcr_app.usage_admin(), la porte unique de toutes les RPC d'administration (et des droits élargis de
-- l'administrateur dans bcr_media_untag_v1, bcr_highlight_untag_v1, bcr_video_clip_access_v1 et video_actor),
-- exige en plus une session de niveau aal2, c'est-à-dire ouverte avec un code TOTP vérifié par Supabase Auth.
-- Une session aal1 (mot de passe seul, cas de l'app) agit comme un compte ordinaire : un mot de passe volé ne suffit
-- plus pour agir en administrateur. Le niveau vient du JWT signé par Supabase Auth (claim `aal`).
--
-- Ajout : public.bcr_admin_session_v1() dit au site si le compte est administrateur en base, si la session est
-- déjà en 2FA et donc si les fonctions d'administration sont ouvertes. Ne révèle rien à un compte non administrateur.
-- Aucune table, aucun droit sur le schéma privé, aucun coût (TOTP inclus dans Supabase Auth).
do $$ begin
  if to_regprocedure('bcr_app.usage_admin()') is null
  then raise exception '38 exige 09 (bcr_app.usage_admin)' using errcode='55000'; end if;
  if to_regprocedure('public.bcr_admin_session_v1()') is not null
  then raise exception '38 est déjà installée' using errcode='55000'; end if;
end $$;

create or replace function bcr_app.usage_admin() returns boolean
language sql stable set search_path to 'pg_catalog' as $$
  select coalesce(auth.jwt()->>'aal','')='aal2'
    and exists(select from bcr_app.user_roles where role='admin' and user_id=bcr_app.session_user_id())
$$;

create function public.bcr_admin_session_v1() returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog' as $$
declare account uuid:=bcr_app.session_user_id(); is_admin boolean;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  is_admin:=exists(select from bcr_app.user_roles where role='admin' and user_id=account);
  if not is_admin then return jsonb_build_object('ok',true,'admin',false,'mfa',false,'active',false); end if;
  return jsonb_build_object('ok',true,'admin',true,'mfa',coalesce(auth.jwt()->>'aal','')='aal2',
    'active',bcr_app.usage_admin());
end $$;

revoke all on function public.bcr_admin_session_v1() from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_session_v1() to authenticated;
