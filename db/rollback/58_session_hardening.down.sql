-- Retrait de 58 : rétablit bcr_web_handoff_v1 et bcr_web_handoff_redeem_v1 de 50, et bcr_avatars_v1 de 24.
do $$ begin
  if (select strpos(prosrc,'bcr-web-handoff:') from pg_proc where oid='public.bcr_web_handoff_v1()'::regprocedure)=0
    then raise exception 'Migration 58 absente ou fonction modifiée depuis.'; end if;
end $$;
CREATE OR REPLACE FUNCTION public.bcr_web_handoff_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare me uuid := auth.uid(); code text;
begin
  if me is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,false) then
    return jsonb_build_object('ok',false,'code','session_required');
  end if;
  if exists(select from bcr_app.account_settings s where s.user_id=me and s.blocked_at is not null) then
    return jsonb_build_object('ok',false,'code','role_denied');
  end if;
  delete from bcr_app.web_handoffs where expires_at<clock_timestamp();
  if (select count(*) from bcr_app.web_handoffs h where h.user_id=me
      and h.created_at>clock_timestamp()-interval '10 minutes')>=10 then
    return jsonb_build_object('ok',false,'code','rate_limited');
  end if;
  code := encode(extensions.gen_random_bytes(32),'hex');
  insert into bcr_app.web_handoffs(code_hash,user_id,expires_at)
  values (sha256(convert_to(code,'UTF8')), me, clock_timestamp()+interval '2 minutes');
  return jsonb_build_object('ok',true,'code',code,'expires_in',120);
end $function$;
CREATE OR REPLACE FUNCTION public.bcr_web_handoff_redeem_v1(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare who uuid; mail text;
begin
  if p_code is null or p_code !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  delete from bcr_app.web_handoffs h where h.code_hash=sha256(convert_to(p_code,'UTF8'))
    returning case when h.expires_at>=clock_timestamp() then h.user_id end into who;
  if who is null then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  if exists(select from bcr_app.account_settings s where s.user_id=who and s.blocked_at is not null) then
    return jsonb_build_object('ok',false,'code','role_denied');
  end if;
  select u.email into mail from auth.users u where u.id=who and u.deleted_at is null and not coalesce(u.is_anonymous,false);
  if mail is null or mail='' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  return jsonb_build_object('ok',true,'user_id',who,'email',mail);
end $function$;
CREATE OR REPLACE FUNCTION public.bcr_avatars_v1(p_players text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
  if p_players is null or cardinality(p_players)>100 then return bcr_app.profile_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((
    select jsonb_agg(jsonb_build_object('id_bcr',a.id_bcr,
      'avatar_url','storage/v1/object/public/bcr-avatars/'||a.id_bcr||'/avatar.jpg?v='||a.version))
    from bcr_app.profile_avatars a join bcr_app.directory d on d.id_bcr=a.id_bcr
    where a.id_bcr=any(p_players)),'[]'));
end $function$;
do $$ begin
  if (select md5(prosrc) from pg_proc where oid='public.bcr_web_handoff_v1()'::regprocedure)<>'786180aebc30ef95ec52fef812bf94ec'
    or (select md5(prosrc) from pg_proc where oid='public.bcr_web_handoff_redeem_v1(text)'::regprocedure)<>'4c7f7c344e404632d14a3ce7d307cbda'
    or (select md5(prosrc) from pg_proc where oid='public.bcr_avatars_v1(text[])'::regprocedure)<>'e451c06421ec7fa931ae63df3aafb917'
    then raise exception 'Une fonction rétablie diffère de sa version d''origine.'; end if;
end $$;
