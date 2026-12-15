-- Retrait de 11 à vide uniquement, sans CASCADE. Restaure les contrats de 10.
lock table bcr_app.media_files,bcr_app.media_hashes,bcr_app.media_tag_blocks,
  bcr_app.media_attribution_log in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.media_hashes) or exists(select from bcr_app.media_tag_blocks)
    or exists(select from bcr_app.media_attribution_log)
    or exists(select from bcr_app.media_files where publish_requested_at is not null or suspended_at is not null)
    then raise exception 'Données d''attribution présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_media_upload_v1(text,text,integer,text,text),
  public.bcr_find_events_v1(text,integer,integer),
  public.bcr_event_matches_v1(uuid,date,integer,integer),
  public.bcr_media_attribute_v1(uuid,text[],uuid,date,text),
  public.bcr_media_publish_v1(uuid,boolean),
  public.bcr_media_untag_v1(uuid,text),
  public.bcr_admin_media_v1(uuid,text),
  public.bcr_player_media_v1(text,integer,integer),
  public.bcr_my_media_v1(integer,integer),
  bcr_app.media_attribution(uuid),bcr_app.log_media(uuid,uuid,text,text,jsonb),
  bcr_app.ensure_event(uuid),bcr_app.media_error(text);
drop table bcr_app.media_attribution_log,bcr_app.media_tag_blocks,bcr_app.media_hashes;
drop index bcr_stats.seats_match;
alter table bcr_app.media_files drop constraint media_suspension,
  drop column publish_requested_at,drop column suspended_at;
-- Les tournois copiés dans bcr_app.events restent, ils ne contiennent aucune donnée personnelle.

create function public.bcr_media_upload_v1(
  p_use text,p_mime text,p_bytes integer,p_player text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  limits bcr_app.storage_limits;
  required_role text;
  id uuid;
  until_at timestamptz;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_use is null or p_use not in ('avatar','cover','portfolio','player') or
     (p_use='player')<>(p_player is not null) or
     p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp')
     or p_bytes is null or p_bytes not between 1 and 20971520 then
    return bcr_app.auth_error('invalid_input');
  end if;
  required_role:=case when p_use in ('avatar','cover') then 'athlete' else 'photographer' end;
  if not required_role=any(bcr_app.enabled_roles(account)) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Une cible de joueur reste une proposition privée, sans publication ni attribution à un match.
  if p_use='player' and not exists(select from bcr_app.directory where id_bcr=p_player) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Verrou limité aux réservations. Le plafond global empêche le dépassement par deux auteurs.
  select * into strict limits from bcr_app.storage_limits where singleton for update;
  if (select count(*) from bcr_app.media_files)>=limits.max_files
    or (select count(*) from bcr_app.media m join bcr_app.media_files f using(media_id)
        where m.author_id=account and m.author_role=required_role and (required_role<>'athlete' or f.use_case=p_use))
       >=(case when required_role='athlete' then 1 else limits.photographer_files end) then
    return jsonb_build_object('ok',false,'code','storage_quota','message',
      jsonb_build_object('fr','Limite de photos atteinte.','en','Photo limit reached.'));
  end if;
  until_at:=clock_timestamp()+limits.reservation_ttl;
  insert into bcr_app.media(author_id,author_role,kind) values(account,required_role,'photo')
    returning media_id into id;
  insert into bcr_app.media_files(media_id,use_case,mime,bytes,expires_at)
    values(id,p_use,p_mime,p_bytes,until_at);
  if p_use='player' then
    insert into bcr_app.media_players(media_id,id_bcr) values(id,p_player);
  end if;
  raise log '%',jsonb_build_object('event','bcr.media.reserved','purpose',p_use);
  return jsonb_build_object('ok',true,'media_id',id,'bucket','bcr-originals',
    'path',bcr_app.original_key(id),'expires_at',until_at);
end $$;

create or replace function public.bcr_media_ready_v1(p_media uuid,p_variant text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files; info jsonb;
begin
  select * into f from bcr_app.media_files where media_id=p_media for update;
  if not found or f.state not in ('uploaded','ready') or
     p_variant is distinct from (case when f.use_case in ('avatar','cover') then f.use_case else 'watermarked' end)
    then return bcr_app.auth_error('invalid_input'); end if;
  info:=bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case));
  if info is null or not coalesce(info->>'mime' in ('image/jpeg','image/webp'),false)
     or not coalesce((info->>'bytes')::bigint between 1 and 5242880,false)
    then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.media_files set state='ready' where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

revoke all on function public.bcr_media_upload_v1(text,text,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_media_upload_v1(text,text,integer,text) to authenticated;
