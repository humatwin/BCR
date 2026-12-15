-- 12 • Traitement des images : validation, métadonnées retirées, filigrane et deux tailles.
-- Une transaction après 11. Le traitement lui-même tourne dans le service média (Node, sharp).
-- Décisions du propriétaire (2026-12-15) : badge « © Nom de crédit · BCR » semi-transparent en bas
-- à droite, nom de crédit choisi par le photographe, vignette 480 px et grande version 2048 px.
-- L'original reste privé. Seule la grande version filigranée se télécharge.
do $$ begin
  if to_regclass('bcr_app.media_hashes') is null
    or to_regclass('bcr_app.photographer_credits') is not null
  then raise exception 'Installer 12 une seule fois, après 11' using errcode='55000'; end if;
end $$;

-- Nom affiché dans le badge. Modifiable, il ne s'applique qu'aux photos traitées ensuite.
create table bcr_app.photographer_credits (
  user_id uuid primary key references bcr_app.users on delete cascade,
  credit_name text not null check(length(credit_name) between 2 and 40
    and credit_name=btrim(credit_name) and credit_name !~ '\s\s'
    and credit_name !~ '[[:cntrl:]<>{}\[\]\\/@#$%^*=+|~`"_;:!?]'),
  updated_at timestamptz not null default clock_timestamp()
);
alter table bcr_app.photographer_credits enable row level security;
revoke all on bcr_app.photographer_credits from public,anon,authenticated,service_role;

-- File de traitement portée par media_files : aucun job, cron ni webhook à activer.
-- process_after sert de bail : une tâche interrompue redevient disponible à son expiration.
alter table bcr_app.media_files
  drop constraint media_files_state_check,
  add constraint media_files_state_check check(state in ('pending','uploaded','ready','rejected','deleting')),
  add column process_attempts smallint not null default 0 check(process_attempts between 0 and 5),
  add column process_after timestamptz,
  add column process_error text check(process_error in
    ('storage_unavailable','watermark_unavailable','credit_missing','processing_error')),
  add column reject_code text check(reject_code in
    ('not_an_image','format_mismatch','too_small','too_large','animated','hash_mismatch','upload_missing')),
  add column credit_name text,
  add constraint media_rejection check((state='rejected')<=(reject_code is not null)
    and (reject_code is null or state in ('rejected','deleting')));
create index media_processing on bcr_app.media_files(process_after nulls first,media_id)
  where state='uploaded' and process_attempts<5;

create function bcr_app.thumb_key(id uuid) returns text
language sql immutable strict set search_path=pg_catalog as $$
  select id::text||'/thumb'
$$;

-- 11 : mêmes messages, plus ceux du traitement. Codes inconnus délégués à auth_error.
create or replace function bcr_app.media_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('duplicate_photo','Tu as déjà déposé cette photo.','You already uploaded this photo.'),
    ('player_unavailable','Joueur introuvable ou retiré de cette photo.','Player not found or removed from this photo.'),
    ('event_unavailable','Tournoi introuvable.','Tournament not found.'),
    ('match_mismatch','Chaque joueur doit avoir disputé ce match.','Every player must have played this match.'),
    ('credit_required','Choisis ton nom de crédit avant de déposer une photo.','Choose your credit name before uploading a photo.'),
    ('not_an_image','Ce fichier n''est pas une image lisible.','This file is not a readable image.'),
    ('format_mismatch','Le format du fichier ne correspond pas au type annoncé.','The file format does not match the declared type.'),
    ('too_small','Image trop petite (100 px minimum de côté).','Image too small (100 px minimum per side).'),
    ('too_large','Image trop grande (50 mégapixels maximum).','Image too large (50 megapixels maximum).'),
    ('animated','Les images animées ne sont pas acceptées.','Animated images are not accepted.'),
    ('hash_mismatch','Le fichier reçu ne correspond pas à l''empreinte annoncée.','The received file does not match the declared fingerprint.'),
    ('upload_missing','Fichier introuvable après le transfert.','File missing after upload.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Lecture ou choix du nom de crédit par le photographe connecté, contrat courant accepté.
create function public.bcr_photographer_credit_v1(p_name text default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); clean text; current_name text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if not 'photographer'=any(bcr_app.enabled_roles(account)) then return bcr_app.auth_error('role_denied'); end if;
  if p_name is not null then
    clean:=regexp_replace(btrim(p_name),'\s+',' ','g');
    if length(clean) not between 2 and 40 or clean~'[[:cntrl:]<>{}\[\]\\/@#$%^*=+|~`"_;:!?]'
      then return bcr_app.media_error('invalid_input'); end if;
    insert into bcr_app.photographer_credits(user_id,credit_name) values(account,clean)
      on conflict(user_id) do update set credit_name=excluded.credit_name,updated_at=clock_timestamp()
      where photographer_credits.credit_name is distinct from excluded.credit_name;
    raise log '%',jsonb_build_object('event','bcr.media.credit','ok',true);
  end if;
  select credit_name into current_name from bcr_app.photographer_credits where user_id=account;
  return jsonb_build_object('ok',true,'credit_name',current_name);
end $$;

-- 11 : même contrat, le photographe doit avoir choisi son nom de crédit.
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
  if required_role='photographer' and not exists(select from bcr_app.photographer_credits where user_id=account) then
    return bcr_app.media_error('credit_required');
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

-- Prise en charge par le service média. Rejouable : un bail expiré rend la photo de nouveau disponible.
-- Cinq tentatives au plus, puis la photo attend une intervention (processing_failed).
create function public.bcr_media_claim_v1(p_limit int default 5) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_limit is null or p_limit not between 1 and 20 then return bcr_app.media_error('invalid_input'); end if;
  with next_files as (
    select f.media_id from bcr_app.media_files f
    where f.state='uploaded' and f.process_attempts<5
      and (f.process_after is null or f.process_after<=clock_timestamp())
    order by f.process_after nulls first,f.media_id limit p_limit for update skip locked
  ), claimed as (
    update bcr_app.media_files f set process_attempts=f.process_attempts+1,
      process_after=clock_timestamp()+interval '10 minutes',
      -- Le badge utilise le nom en vigueur au moment du traitement, conservé pour la traçabilité.
      credit_name=case when f.use_case in ('portfolio','player') then (
        select c.credit_name from bcr_app.media m join bcr_app.photographer_credits c on c.user_id=m.author_id
        where m.media_id=f.media_id) end
    from next_files n where f.media_id=n.media_id
    returning f.media_id,f.use_case,f.mime,f.bytes,f.credit_name,f.process_attempts
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',c.media_id,'use',c.use_case,'mime',c.mime,
      'bytes',c.bytes,'credit',c.credit_name,'attempt',c.process_attempts,
      'sha256',(select encode(h.sha256,'hex') from bcr_app.media_hashes h where h.media_id=c.media_id),
      'original',bcr_app.original_key(c.media_id),'preview',bcr_app.preview_key(c.media_id,c.use_case),
      'thumb',case when c.use_case in ('portfolio','player') then bcr_app.thumb_key(c.media_id) end)
    order by c.media_id),'[]') into result from claimed c;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Échec passager : reprise avec attente croissante (2, 4, 8, 16 minutes).
create function public.bcr_media_fail_v1(p_media uuid,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files;
begin
  if p_media is null or p_code is null or p_code not in
    ('storage_unavailable','watermark_unavailable','credit_missing','processing_error')
    then return bcr_app.media_error('invalid_input'); end if;
  update bcr_app.media_files set process_error=p_code,
    process_after=clock_timestamp()+make_interval(mins=>(2^process_attempts)::int)
    where media_id=p_media and state='uploaded' returning * into f;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  raise log '%',jsonb_build_object('event','bcr.media.processing','ok',false,'code',p_code,'attempt',f.process_attempts);
  return jsonb_build_object('ok',true,'attempts',f.process_attempts,'gave_up',f.process_attempts>=5);
end $$;

-- Fichier refusé. Le service retire d'abord les objets Storage, ce qui est vérifié ici.
-- La ligne reste visible par l'auteur avec la raison, jusqu'à sa suppression.
create function public.bcr_media_reject_v1(p_media uuid,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files;
begin
  if p_media is null or p_code is null or p_code not in
    ('not_an_image','format_mismatch','too_small','too_large','animated','hash_mismatch','upload_missing')
    then return bcr_app.media_error('invalid_input'); end if;
  select * into f from bcr_app.media_files where media_id=p_media and state in ('uploaded','rejected') for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if bcr_app.object_info('bcr-originals',bcr_app.original_key(p_media)) is not null
    or bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case)) is not null
    or bcr_app.object_info('bcr-previews',bcr_app.thumb_key(p_media)) is not null then
    return jsonb_build_object('ok',false,'code','cleanup_pending');
  end if;
  update bcr_app.media_files set state='rejected',reject_code=coalesce(reject_code,p_code),
    published_at=null,process_after=null where media_id=p_media;
  raise log '%',jsonb_build_object('event','bcr.media.rejected','code',p_code);
  return jsonb_build_object('ok',true,'state','rejected');
end $$;

-- 11 : la photo de photographe exige ses deux versions filigranées, l'avatar et la couverture une seule.
create or replace function public.bcr_media_ready_v1(p_media uuid,p_variant text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files; info jsonb; thumb jsonb;
begin
  select * into f from bcr_app.media_files where media_id=p_media for update;
  if not found or f.state not in ('uploaded','ready') or
     p_variant is distinct from (case when f.use_case in ('avatar','cover') then f.use_case else 'watermarked' end)
    then return bcr_app.auth_error('invalid_input'); end if;
  info:=bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case));
  thumb:=case when f.use_case in ('portfolio','player') then bcr_app.object_info('bcr-previews',bcr_app.thumb_key(p_media))
    else '{"mime":"image/webp","bytes":1}' end;
  if info is null or thumb is null
     or not coalesce(info->>'mime' in ('image/jpeg','image/webp') and thumb->>'mime' in ('image/jpeg','image/webp'),false)
     or not coalesce((info->>'bytes')::bigint between 1 and 5242880 and (thumb->>'bytes')::bigint between 1 and 5242880,false)
    then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.media_files set state='ready',process_after=null,process_error=null,
    published_at=case when publish_requested_at is not null and suspended_at is null
      then coalesce(published_at,clock_timestamp()) end
    where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

-- 10 : même règle d'accès, plus le choix de la taille. Seule la grande version se télécharge.
drop function public.bcr_media_access_v1(uuid,boolean);
create function public.bcr_media_access_v1(p_media uuid,p_download boolean default false,p_size text default 'large')
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); purpose text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_size is null or p_size not in ('thumb','large') then return bcr_app.auth_error('invalid_input'); end if;
  select f.use_case into purpose from bcr_app.media_files f join bcr_app.media m using(media_id)
    where f.media_id=p_media and f.state='ready' and
      (m.author_id=account or (f.published_at<=statement_timestamp()
        and (f.use_case<>'player' or exists(
          select from bcr_app.media_players t join bcr_app.directory s using(id_bcr)
            where t.media_id=f.media_id))));
  if not found or p_download is null or (p_download and (purpose in ('avatar','cover') or p_size='thumb'))
    or (p_size='thumb' and purpose in ('avatar','cover'))
    then return bcr_app.auth_error('role_denied'); end if;
  return jsonb_build_object('ok',true,
    'path',case when p_size='thumb' then bcr_app.thumb_key(p_media) else bcr_app.preview_key(p_media,purpose) end,
    'ttl',(select signed_seconds from bcr_app.storage_limits where singleton),'download',p_download);
end $$;

-- 08 : la tâche de nettoyage indique aussi la vignette, absente pour l'avatar et la couverture.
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
    'original',bcr_app.original_key(media_id),'preview',bcr_app.preview_key(media_id,use_case),
    'thumb',case when use_case in ('portfolio','player') then bcr_app.thumb_key(media_id) end)),'[]')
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
    or bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case)) is not null
    or bcr_app.object_info('bcr-previews',bcr_app.thumb_key(p_media)) is not null then
    return jsonb_build_object('ok',false,'code','cleanup_pending');
  end if;
  delete from bcr_app.media_players where media_id=p_media;
  delete from bcr_app.media_files where media_id=p_media;
  delete from bcr_app.media where media_id=p_media;
  raise log '%',jsonb_build_object('event','bcr.media.deleted');
  return jsonb_build_object('ok',true,'state','deleted');
end $$;

-- 11 : l'auteur voit aussi l'état du traitement et la raison d'un refus.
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
      'processing_failed',state='uploaded' and process_attempts>=5,
      'rejected',case when reject_code is not null then bcr_app.media_error(reject_code)-'ok' end,
      'removed_players',(select coalesce(jsonb_agg(b.id_bcr order by b.id_bcr),'[]')
         from bcr_app.media_tag_blocks b where b.media_id=x.media_id))
      ||bcr_app.media_attribution(media_id) order by created_at desc,media_id),'[]') into result from (
    select m.media_id,m.created_at,f.use_case,f.state,f.publish_requested_at,f.published_at,f.suspended_at,
      f.process_attempts,f.reject_code
      from bcr_app.media m join bcr_app.media_files f using(media_id)
      where m.author_id=account and f.state<>'deleting'
      order by m.created_at desc,m.media_id limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

revoke all on function bcr_app.thumb_key(uuid),
  public.bcr_photographer_credit_v1(text),
  public.bcr_media_claim_v1(integer),
  public.bcr_media_fail_v1(uuid,text),
  public.bcr_media_reject_v1(uuid,text),
  public.bcr_media_access_v1(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_photographer_credit_v1(text),
  public.bcr_media_access_v1(uuid,boolean,text) to authenticated;
grant execute on function public.bcr_media_claim_v1(integer),
  public.bcr_media_fail_v1(uuid,text),
  public.bcr_media_reject_v1(uuid,text) to service_role;
