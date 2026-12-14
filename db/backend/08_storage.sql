-- Étape 3. Après 07, dans une seule transaction. Conteneurs privés créés par Storage.
-- Aucune écriture SQL dans les tables du fournisseur. Aucune tâche planifiée.
do $$ begin
  if not exists(select from storage.buckets where id='bcr-originals' and public is false
      and versioning_status='DISABLED' and file_size_limit=20971520
      and allowed_mime_types @> array['image/jpeg','image/png','image/webp']
      and allowed_mime_types <@ array['image/jpeg','image/png','image/webp'])
    or not exists(select from storage.buckets where id='bcr-previews' and public is false
      and versioning_status='DISABLED' and file_size_limit=5242880
      and allowed_mime_types @> array['image/jpeg','image/webp']
      and allowed_mime_types <@ array['image/jpeg','image/webp'])
    or exists(select from pg_policies where schemaname='storage' and tablename='objects')
  then raise exception 'Vérifier les conteneurs privés et les politiques Storage avant installation'; end if;
end $$;

-- Limites ajustables. Réserver une place complète par photo empêche de sous-déclarer sa taille.
create table bcr_app.storage_limits (
  requests_per_minute integer not null default 120 check(requests_per_minute>0),
  singleton boolean primary key default true check(singleton),
  max_files integer not null check(max_files>0),
  photographer_files integer not null check(photographer_files>0),
  reservation_ttl interval not null check(reservation_ttl>interval '0 seconds'),
  signed_seconds integer not null check(signed_seconds between 1 and 300)
);
insert into bcr_app.storage_limits(max_files,photographer_files,reservation_ttl,signed_seconds)
values(32,10,interval '1 hour',60);

create table bcr_app.media_files (
  media_id uuid primary key references bcr_app.media,
  use_case text not null check(use_case in ('avatar','portfolio','player')),
  mime text not null check(mime in ('image/jpeg','image/png','image/webp')),
  bytes integer not null check(bytes between 1 and 20971520),
  state text not null default 'pending' check(state in ('pending','uploaded','ready','deleting')),
  expires_at timestamptz not null,
  published_at timestamptz,
  check(published_at is null or state='ready')
);
create index media_cleanup on bcr_app.media_files(state,expires_at,media_id)
  where state in ('pending','deleting');
alter table bcr_app.media_files enable row level security;
alter table bcr_app.storage_limits enable row level security;
revoke all on bcr_app.media_files,bcr_app.storage_limits from public,anon,authenticated,service_role;

-- Les appels média ont leur propre quota afin de ne pas bloquer une connexion.
create table bcr_app.media_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  since timestamptz not null, calls integer not null check(calls>0)
);
alter table bcr_app.media_requests enable row level security;
revoke all on bcr_app.media_requests from public,anon,authenticated,service_role;
create function bcr_app.media_rate(account uuid) returns boolean
language plpgsql set search_path=pg_catalog as $$
declare cutoff timestamptz:=clock_timestamp()-interval '1 minute';
begin
  insert into bcr_app.media_requests as r values(account,clock_timestamp(),1)
  on conflict(user_id) do update set
    since=case when r.since<=cutoff then excluded.since else r.since end,
    calls=case when r.since<=cutoff then 1 else r.calls+1 end
  where r.since<=cutoff or r.calls<(select requests_per_minute from bcr_app.storage_limits where singleton);
  return found;
end $$;
revoke all on function bcr_app.media_rate(uuid) from public,anon,authenticated,service_role;

-- Les chemins sont opaques, déterministes et indépendants des noms des utilisateurs.
create function bcr_app.original_key(id uuid) returns text
language sql immutable strict set search_path=pg_catalog as $$
  select id::text||'/source'
$$;
create function bcr_app.preview_key(id uuid, purpose text) returns text
language sql immutable strict set search_path=pg_catalog as $$
  select id::text||case when purpose='avatar' then '/avatar' else '/watermarked' end
$$;

-- Un nouveau contrat exige une nouvelle acceptation pour tout dépôt en cours.
create function bcr_app.media_allowed(account uuid, required_role text, signed text)
returns boolean language sql stable set search_path=pg_catalog as $$
  select required_role=any(bcr_app.enabled_roles(account)) and
    (required_role='athlete' or (required_role='photographer'
      and signed=(bcr_app.latest_contract()).version))
$$;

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
  if p_use is null or p_use not in ('avatar','portfolio','player') or
     (p_use='player')<>(p_player is not null) or
     p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp')
     or p_bytes is null or p_bytes not between 1 and 20971520 then
    return bcr_app.auth_error('invalid_input');
  end if;
  required_role:=case when p_use='avatar' then 'athlete' else 'photographer' end;
  if not required_role=any(bcr_app.enabled_roles(account)) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Une cible de joueur reste une proposition privée, sans publication ni attribution à un match.
  if p_use='player' and not exists(select from bcr_app.player_settings
       where id_bcr=p_player and is_public) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Verrou limité aux réservations. Le plafond global empêche le dépassement par deux auteurs.
  select * into strict limits from bcr_app.storage_limits where singleton for update;
  if (select count(*) from bcr_app.media_files)>=limits.max_files
    or (select count(*) from bcr_app.media m join bcr_app.media_files f using(media_id)
        where m.author_id=account and m.author_role=required_role)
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

-- Seul INSERT est autorisé au client. Aucun SELECT, remplacement ou effacement direct.
-- Le verrou sérialise la finalisation d'un transfert avec une demande de retrait.
create function bcr_app.may_insert_original(object_name text)
returns boolean language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null or object_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/source$'
    then return false; end if;
  perform from bcr_app.media_files f join bcr_app.media m using(media_id)
    where f.media_id=split_part(object_name,'/',1)::uuid
      and object_name=bcr_app.original_key(f.media_id) and f.state='pending'
      and f.expires_at>clock_timestamp() and m.author_id=account
      and bcr_app.media_allowed(account,m.author_role,m.contract_version)
    for share of f;
  return found;
end $$;

revoke all on function bcr_app.may_insert_original(text) from public,anon,authenticated,service_role;
grant execute on function bcr_app.may_insert_original(text) to authenticated;
create policy bcr_insert_original on storage.objects for insert to authenticated
  with check(bucket_id='bcr-originals' and bcr_app.may_insert_original(name));

-- Métadonnées du fournisseur, jamais celles transmises par l'appelant.
create function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('bytes',o.metadata->>'size','mime',o.metadata->>'mimetype',
    'owner_id',o.owner_id) from storage.objects o where o.bucket_id=bucket and o.name=object_name
$$;

create function public.bcr_media_confirm_v1(p_media uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  f bcr_app.media_files;
  info jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select x.* into f from bcr_app.media_files x join bcr_app.media m using(media_id)
    where x.media_id=p_media and m.author_id=account
      and bcr_app.media_allowed(account,m.author_role,m.contract_version)
    for update of x;
  if not found or f.state='deleting' then return bcr_app.auth_error('role_denied'); end if;
  if f.state='pending' then
    if f.expires_at<=clock_timestamp() then return bcr_app.auth_error('role_denied'); end if;
    info:=bcr_app.object_info('bcr-originals',bcr_app.original_key(p_media));
    if info->>'owner_id' is distinct from account::text or info->>'bytes' is distinct from f.bytes::text
       or info->>'mime' is distinct from f.mime then
      return jsonb_build_object('ok',false,'code','upload_mismatch','message',
        jsonb_build_object('fr','Fichier absent ou incompatible.','en','File missing or incompatible.'));
    end if;
    update bcr_app.media_files set state='uploaded' where media_id=p_media;
    f.state:='uploaded';
  end if;
  return jsonb_build_object('ok',true,'state',f.state);
end $$;

-- Seul le futur traitement de confiance (étape 7) peut attester une version optimisée.
-- Les types MIME seuls ne vérifient ni les pixels ni la présence d'un filigrane.
create function public.bcr_media_ready_v1(p_media uuid,p_variant text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files; info jsonb;
begin
  select * into f from bcr_app.media_files where media_id=p_media for update;
  if not found or f.state not in ('uploaded','ready') or
     p_variant is distinct from (case when f.use_case='avatar' then 'avatar' else 'watermarked' end)
    then return bcr_app.auth_error('invalid_input'); end if;
  info:=bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case));
  if info is null or not coalesce(info->>'mime' in ('image/jpeg','image/webp'),false)
     or not coalesce((info->>'bytes')::bigint between 1 and 5242880,false)
    then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.media_files set state='ready' where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

-- Le serveur HTTP signe uniquement ce chemin, jamais une clé fournie par le client.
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
          select from bcr_app.media_players t join bcr_app.player_settings s using(id_bcr)
            where t.media_id=f.media_id and s.is_public))));
  if not found or p_download is null or (p_download and purpose='avatar')
    then return bcr_app.auth_error('role_denied'); end if;
  return jsonb_build_object('ok',true,'path',bcr_app.preview_key(p_media,purpose),
    'ttl',(select signed_seconds from bcr_app.storage_limits where singleton),'download',p_download);
end $$;

-- Dès la confirmation, masquer la photo. La suppression physique passe par l'API Storage.
create function public.bcr_media_delete_v1(p_media uuid,p_confirm boolean default false)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  perform from bcr_app.media m join bcr_app.media_files f using(media_id)
    where m.media_id=p_media and m.author_id=account for update of f;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if p_confirm is not true then
    return jsonb_build_object('ok',false,'code','confirm_deletion','message',jsonb_build_object(
      'fr','Supprimer définitivement cette photo et toutes ses versions ? Cette action est irréversible.',
      'en','Permanently delete this photo and all its versions? This cannot be undone.'));
  end if;
  update bcr_app.media_files set state='deleting',published_at=null where media_id=p_media;
  return jsonb_build_object('ok',true,'state','deleting');
end $$;

-- Reprise manuelle bornée. Ne jamais purger une photo confirmée sur la seule base de son âge.
create function public.bcr_media_cleanup_v1(p_media uuid default null)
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

create function public.bcr_media_purge_v1(p_media uuid)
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

revoke all on function bcr_app.original_key(uuid),bcr_app.preview_key(uuid,text),
  bcr_app.media_allowed(uuid,text,text),bcr_app.object_info(text,text),
  public.bcr_media_upload_v1(text,text,integer,text),public.bcr_media_confirm_v1(uuid),
  public.bcr_media_access_v1(uuid,boolean),public.bcr_media_delete_v1(uuid,boolean),
  public.bcr_media_ready_v1(uuid,text),public.bcr_media_cleanup_v1(uuid),public.bcr_media_purge_v1(uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_media_upload_v1(text,text,integer,text),
  public.bcr_media_confirm_v1(uuid),public.bcr_media_access_v1(uuid,boolean),
  public.bcr_media_delete_v1(uuid,boolean) to authenticated;
grant execute on function public.bcr_media_ready_v1(uuid,text),public.bcr_media_cleanup_v1(uuid),
  public.bcr_media_purge_v1(uuid) to service_role;
