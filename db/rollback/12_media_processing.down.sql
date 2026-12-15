-- Retrait de 12 à vide uniquement, sans CASCADE. Restaure les contrats de 11.
lock table bcr_app.media_files,bcr_app.photographer_credits in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.photographer_credits)
    or exists(select from bcr_app.media_files where reject_code is not null or process_attempts>0
      or process_error is not null or credit_name is not null)
    then raise exception 'Données de traitement présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_photographer_credit_v1(text),
  public.bcr_media_claim_v1(integer),
  public.bcr_media_fail_v1(uuid,text),
  public.bcr_media_reject_v1(uuid,text),
  public.bcr_media_access_v1(uuid,boolean,text);
drop index bcr_app.media_processing;
alter table bcr_app.media_files drop constraint media_rejection,
  drop column process_attempts,drop column process_after,drop column process_error,
  drop column reject_code,drop column credit_name,
  drop constraint media_files_state_check,
  add constraint media_files_state_check check(state in ('pending','uploaded','ready','deleting'));
drop table bcr_app.photographer_credits;

create or replace function bcr_app.media_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('duplicate_photo','Tu as déjà déposé cette photo.','You already uploaded this photo.'),
    ('player_unavailable','Joueur introuvable ou retiré de cette photo.','Player not found or removed from this photo.'),
    ('event_unavailable','Tournoi introuvable.','Tournament not found.'),
    ('match_mismatch','Chaque joueur doit avoir disputé ce match.','Every player must have played this match.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

create or replace function public.bcr_media_upload_v1(
  p_use text,p_mime text,p_bytes integer,p_player text default null,p_sha256 text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  limits bcr_app.storage_limits;
  required_role text;
  id uuid;
  until_at timestamptz;
  digest bytea;
  previous bcr_app.media_files;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_use is null or p_use not in ('avatar','cover','portfolio','player') or
     (p_use='player')<>(p_player is not null) or
     p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp')
     or p_bytes is null or p_bytes not between 1 and 20971520
     or (p_sha256 is not null and p_sha256!~'^[0-9a-f]{64}$') then
    return bcr_app.auth_error('invalid_input');
  end if;
  required_role:=case when p_use in ('avatar','cover') then 'athlete' else 'photographer' end;
  if not required_role=any(bcr_app.enabled_roles(account)) then
    return bcr_app.auth_error('role_denied');
  end if;
  if p_use='player' and not exists(select from bcr_app.directory where id_bcr=p_player) then
    return bcr_app.auth_error('role_denied');
  end if;
  digest:=decode(p_sha256,'hex');
  -- Verrou limité aux réservations. Le plafond global empêche le dépassement par deux auteurs.
  select * into strict limits from bcr_app.storage_limits where singleton for update;
  if digest is not null then
    select f.* into previous from bcr_app.media_hashes h join bcr_app.media_files f using(media_id)
      where h.author_id=account and h.sha256=digest for update of f;
    if found then
      -- Une réservation expirée et jamais confirmée libère l'empreinte. Le nettoyage reste au serveur.
      if previous.state='pending' and previous.expires_at<=clock_timestamp() then
        update bcr_app.media_files set state='deleting',published_at=null,publish_requested_at=null
          where media_id=previous.media_id;
        delete from bcr_app.media_hashes where media_id=previous.media_id;
      else
        return bcr_app.media_error('duplicate_photo')||jsonb_build_object('media_id',previous.media_id);
      end if;
    end if;
  end if;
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
  if digest is not null then
    insert into bcr_app.media_hashes(author_id,sha256,media_id) values(account,digest,id);
  end if;
  if p_use='player' then
    insert into bcr_app.media_players(media_id,id_bcr) values(id,p_player);
    perform bcr_app.log_media(id,account,'author','attribute',jsonb_build_object('players',jsonb_build_array(p_player)));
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
  update bcr_app.media_files set state='ready',
    published_at=case when publish_requested_at is not null and suspended_at is null
      then coalesce(published_at,clock_timestamp()) end
    where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

create function public.bcr_media_access_v1(p_media uuid,p_download boolean default false)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); purpose text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select f.use_case into purpose from bcr_app.media_files f join bcr_app.media m using(media_id)
    where f.media_id=p_media and f.state='ready' and
      (m.author_id=account or (f.published_at<=statement_timestamp()
        and (f.use_case<>'player' or exists(
          select from bcr_app.media_players t join bcr_app.directory s using(id_bcr)
            where t.media_id=f.media_id))));
  if not found or p_download is null or (p_download and purpose in ('avatar','cover'))
    then return bcr_app.auth_error('role_denied'); end if;
  return jsonb_build_object('ok',true,'path',bcr_app.preview_key(p_media,purpose),
    'ttl',(select signed_seconds from bcr_app.storage_limits where singleton),'download',p_download);
end $$;

create or replace function public.bcr_media_cleanup_v1(p_media uuid default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  with next_files as (
    select media_id from bcr_app.media_files
    where (p_media is null or media_id=p_media)
      and (state='deleting' or (state='pending' and expires_at<=clock_timestamp()))
    order by expires_at,media_id limit 20 for update skip locked
  ), targets as (
    update bcr_app.media_files f set state='deleting',published_at=null
    from next_files n where f.media_id=n.media_id returning f.media_id,f.use_case
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',media_id,
    'original',bcr_app.original_key(media_id),'preview',bcr_app.preview_key(media_id,use_case))),'[]')
    into result from targets;
  return result;
end $$;

create or replace function public.bcr_media_purge_v1(p_media uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files;
begin
  select * into f from bcr_app.media_files where media_id=p_media and state='deleting' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if bcr_app.object_info('bcr-originals',bcr_app.original_key(p_media)) is not null
    or bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case)) is not null then
    return jsonb_build_object('ok',false,'code','cleanup_pending');
  end if;
  delete from bcr_app.media_players where media_id=p_media;
  delete from bcr_app.media_files where media_id=p_media;
  delete from bcr_app.media where media_id=p_media;
  raise log '%',jsonb_build_object('event','bcr.media.deleted');
  return jsonb_build_object('ok',true,'state','deleted');
end $$;

create or replace function public.bcr_my_media_v1(p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('media_id',media_id,'use',use_case,'state',state,
      'requested',publish_requested_at is not null,'visible',published_at is not null,
      'suspended',suspended_at is not null,'created_at',created_at,
      'removed_players',(select coalesce(jsonb_agg(b.id_bcr order by b.id_bcr),'[]')
         from bcr_app.media_tag_blocks b where b.media_id=x.media_id))
      ||bcr_app.media_attribution(media_id) order by created_at desc,media_id),'[]') into result from (
    select m.media_id,m.created_at,f.use_case,f.state,f.publish_requested_at,f.published_at,f.suspended_at
      from bcr_app.media m join bcr_app.media_files f using(media_id)
      where m.author_id=account and f.state<>'deleting'
      order by m.created_at desc,m.media_id limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

drop function bcr_app.thumb_key(uuid);
revoke all on function public.bcr_media_access_v1(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.bcr_media_access_v1(uuid,boolean) to authenticated;
