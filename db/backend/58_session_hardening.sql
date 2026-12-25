-- 58 • Passage vers le site et photos de profil : suivre l'état réel de la session et de la fiche.
-- Requiert 24 et 50. Une transaction. Signatures, droits et formes de réponse inchangés ; aucune donnée modifiée.
--  1. bcr_web_handoff_v1 se fiait au jeton seul (auth.uid()). Un jeton reste lisible jusqu'à une heure après la
--     fermeture de sa session (déconnexion, nouveau mot de passe) : il permettait donc d'ouvrir une session neuve.
--     La session, le courriel confirmé et la suspension sont maintenant vérifiés comme partout ailleurs.
--  2. La limite de 10 codes par 10 minutes ne comptait ni les codes échangés ni les codes expirés, supprimés aussitôt.
--     Un code échangé est maintenant périmé sur place, puis supprimé après 10 minutes.
--  3. bcr_avatars_v1 montrait encore la photo d'un compte suspendu, ou d'un compte dont l'association a été retirée
--     (usurpation). Seule la photo déposée par le titulaire actuel et actif est renvoyée.
-- Retrait : db/rollback/58_session_hardening.down.sql.
do $$ begin
  if (select md5(prosrc) from pg_proc where oid='public.bcr_web_handoff_v1()'::regprocedure)<>'786180aebc30ef95ec52fef812bf94ec'
    or (select md5(prosrc) from pg_proc where oid='public.bcr_web_handoff_redeem_v1(text)'::regprocedure)<>'4c7f7c344e404632d14a3ce7d307cbda'
    or (select md5(prosrc) from pg_proc where oid='public.bcr_avatars_v1(text[])'::regprocedure)<>'e451c06421ec7fa931ae63df3aafb917'
    then raise exception 'Une fonction a changé. Vérifier la version avant migration.'; end if;
end $$;

create or replace function public.bcr_web_handoff_v1() returns jsonb
language plpgsql volatile security definer set search_path=pg_catalog as $$
declare me uuid := bcr_app.session_user_id(); code text;
begin
  if me is null then
    -- Même réponse qu'avant pour un compte suspendu, afin que l'app affiche le bon message.
    if exists(select from bcr_app.account_settings s where s.user_id=auth.uid() and s.blocked_at is not null) then
      return jsonb_build_object('ok',false,'code','role_denied');
    end if;
    return jsonb_build_object('ok',false,'code','session_required');
  end if;
  -- Deux demandes simultanées ne dépassent pas la limite.
  perform pg_advisory_xact_lock(hashtextextended('bcr-web-handoff:'||me,0));
  delete from bcr_app.web_handoffs where created_at<clock_timestamp()-interval '10 minutes';
  if (select count(*) from bcr_app.web_handoffs h where h.user_id=me)>=10 then
    return jsonb_build_object('ok',false,'code','rate_limited');
  end if;
  code := encode(extensions.gen_random_bytes(32),'hex');
  insert into bcr_app.web_handoffs(code_hash,user_id,expires_at)
  values (sha256(convert_to(code,'UTF8')), me, clock_timestamp()+interval '2 minutes');
  return jsonb_build_object('ok',true,'code',code,'expires_in',120);
end $$;

create or replace function public.bcr_web_handoff_redeem_v1(p_code text) returns jsonb
language plpgsql volatile security definer set search_path=pg_catalog as $$
declare who uuid; mail text;
begin
  if p_code is null or p_code !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  -- Usage unique : un second échange simultané attend la ligne, puis la trouve périmée.
  update bcr_app.web_handoffs h set expires_at='-infinity'
    where h.code_hash=sha256(convert_to(p_code,'UTF8')) and h.expires_at>=clock_timestamp()
    returning h.user_id into who;
  if who is null then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  if exists(select from bcr_app.account_settings s where s.user_id=who and s.blocked_at is not null) then
    return jsonb_build_object('ok',false,'code','role_denied');
  end if;
  select u.email into mail from auth.users u where u.id=who and u.deleted_at is null and not coalesce(u.is_anonymous,false);
  if mail is null or mail='' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  return jsonb_build_object('ok',true,'user_id',who,'email',mail);
end $$;

create or replace function public.bcr_avatars_v1(p_players text[]) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_players is null or cardinality(p_players)>100 then return bcr_app.profile_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((
    select jsonb_agg(jsonb_build_object('id_bcr',a.id_bcr,
      'avatar_url','storage/v1/object/public/bcr-avatars/'||a.id_bcr||'/avatar.jpg?v='||a.version))
    from bcr_app.profile_avatars a join bcr_app.directory d on d.id_bcr=a.id_bcr
    where a.id_bcr=any(p_players) and bcr_app.profile_owner(a.id_bcr)=a.user_id
      and not exists(select from bcr_app.account_settings s where s.user_id=a.user_id and s.blocked_at is not null)),'[]'));
end $$;
