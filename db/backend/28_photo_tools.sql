-- 28 • Outils des photographes (étape 16/20). Une transaction après 21 et 23 (exige 13, 14 et 21).
-- Décisions du propriétaire (2026-12-17) :
--  1. Séances de dépôt : le photographe ouvre une séance liée à un tournoi (jour facultatif) et réserve
--     plusieurs photos d'un seul appel. Le tournoi est inscrit sur chaque photo du lot.
--  2. Attribution et publication en lot, recherche d'une rencontre du tournoi par le nom d'un joueur.
--     Règles de l'étape 6 inchangées : quatre joueurs au plus, aucune attribution automatique, tout est tracé.
--  3. Demande de retrait d'une photo entière par le titulaire d'une fiche identifiée sur la photo (ou qui
--     en a retiré son nom). L'administrateur décide. La photo est masquée dès la demande si le demandeur
--     est un compte mineur ; sinon elle reste visible jusqu'à la décision.
--  4. Pas de droit propre aux parents à cette étape : il viendra avec les autorisations parentales (étape 17).
-- Les fonctions de dépôt, d'attribution et de publication de 11 à 13 sont découpées en fonctions internes
-- (même comportement) pour que le lot ne consomme qu'un appel du quota par minute. Aucun cron ni coût.
do $$ begin
  if to_regclass('bcr_app.notifications') is null or to_regclass('bcr_app.media_hashes') is null
    or to_regprocedure('bcr_app.discipline_v1(text,integer)') is null
    or to_regprocedure('public.bcr_media_public_v1(uuid,text)') is null
  then raise exception 'Les migrations 13, 14 et 21 doivent être installées avant 28' using errcode='55000'; end if;
  if to_regclass('bcr_app.photo_sessions') is not null
  then raise exception '28 est déjà installée' using errcode='55000'; end if;
  -- notification_text est redéfinie ici : refuser si une autre migration l'a modifiée depuis 21.
  if (select md5(prosrc) from pg_proc where oid='bcr_app.notification_text(text,jsonb)'::regprocedure)
     <>'b1de211de2b0d5908cee2b514d520e3f'
  then raise exception 'bcr_app.notification_text a changé depuis 21 : reprendre 28' using errcode='55000'; end if;
end $$;

-- 1. Réglages ajustables, sans valeur commerciale.
create table bcr_app.photo_tool_limits (
  singleton boolean primary key default true check(singleton),
  batch_size smallint not null default 20 check(batch_size between 1 and 50),
  bulk_size smallint not null default 50 check(bulk_size between 1 and 100),
  takedowns_per_day smallint not null default 20 check(takedowns_per_day between 1 and 200)
);
insert into bcr_app.photo_tool_limits default values;

-- 2. Séances de dépôt. Une seule par photographe, tournoi et jour : rouvrir renvoie la même.
create table bcr_app.photo_sessions (
  session_id uuid primary key default gen_random_uuid(),
  author_id uuid not null references bcr_app.users on delete cascade,
  event_id uuid not null references bcr_app.events,
  day date,
  created_at timestamptz not null default clock_timestamp(),
  constraint one_session unique nulls not distinct (author_id,event_id,day)
);
create index photo_sessions_by_author on bcr_app.photo_sessions(author_id,created_at desc,session_id);
create index photo_sessions_by_event on bcr_app.photo_sessions(event_id);
create table bcr_app.photo_session_media (
  media_id uuid primary key references bcr_app.media on delete cascade,
  session_id uuid not null references bcr_app.photo_sessions on delete cascade
);
create index photo_session_items on bcr_app.photo_session_media(session_id,media_id);

-- 3. Masquage pendant l'examen d'une demande de retrait. Une photo masquée n'est jamais diffusée.
alter table bcr_app.media_files
  add column held_at timestamptz,
  add constraint media_hold check(held_at is null or published_at is null);

-- 4. Demandes de retrait d'une photo entière. Supprimées avec la photo. Aucune donnée de contact.
create table bcr_app.media_takedowns (
  request_id uuid primary key default gen_random_uuid(),
  media_id uuid not null references bcr_app.media on delete cascade,
  id_bcr text not null references bcr_actif.registre,
  requester_id uuid not null references bcr_app.users on delete cascade,
  reason text not null check(reason in ('not_me','privacy','minor','inappropriate','other')),
  note text check(note is null or (length(note) between 1 and 500 and note !~ '[[:cntrl:]]')),
  status text not null default 'pending' check(status in ('pending','accepted','rejected','withdrawn')),
  held boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid references bcr_app.users,
  check((status='pending')=(decided_at is null)),
  check(decided_by is null or status in ('accepted','rejected'))
);
create unique index one_pending_takedown on bcr_app.media_takedowns(media_id,requester_id) where status='pending';
create index takedowns_queue on bcr_app.media_takedowns(created_at,request_id) where status='pending';
create index takedowns_by_media on bcr_app.media_takedowns(media_id) where status='pending';
create index takedowns_by_requester on bcr_app.media_takedowns(requester_id,created_at desc);
create index takedowns_by_admin on bcr_app.media_takedowns(decided_by) where decided_by is not null;

alter table bcr_app.photo_tool_limits enable row level security;
alter table bcr_app.photo_sessions enable row level security;
alter table bcr_app.photo_session_media enable row level security;
alter table bcr_app.media_takedowns enable row level security;
revoke all on bcr_app.photo_tool_limits,bcr_app.photo_sessions,bcr_app.photo_session_media,bcr_app.media_takedowns
  from public,anon,authenticated,service_role;

-- Nouvelles actions tracées : masquage et levée du masquage.
alter table bcr_app.media_attribution_log
  drop constraint media_attribution_log_action_check,
  add constraint media_attribution_log_action_check check(action in
    ('attribute','untag','publish','unpublish','suspend','restore','hold','release'));

-- 5. Messages.
create function bcr_app.photo_tool_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('session_unavailable','Séance introuvable.','Upload session not found.'),
    ('day_outside_event','Ce jour ne fait pas partie du tournoi.','This day is not part of the tournament.'),
    ('photo_unavailable','Photo introuvable ou déjà retirée.','Photo not found or already removed.'),
    ('request_unavailable','Demande introuvable ou déjà traitée.','Request not found or already handled.'),
    ('takedown_limit','Trop de demandes de retrait aujourd''hui. Réessaie demain.','Too many removal requests today. Try again tomorrow.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.media_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- 6. Fonctions internes reprises de 13 (dépôt), 11 (attribution) et 11 (publication), sans quota.
-- Corps identiques à 13 après le contrôle de session et de débit.
create function bcr_app.media_reserve(
  account uuid,p_use text,p_mime text,p_bytes integer,p_player text default null,p_sha256 text default null
) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare
  limits bcr_app.storage_limits;
  required_role text;
  id uuid;
  until_at timestamptz;
  digest bytea;
  previous bcr_app.media_files;
begin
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

create or replace function public.bcr_media_upload_v1(
  p_use text,p_mime text,p_bytes integer,p_player text default null,p_sha256 text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  return bcr_app.media_reserve(account,p_use,p_mime,p_bytes,p_player,p_sha256);
end $$;

-- Corps identique à 11 après le contrôle de session et de débit.
create function bcr_app.media_attribute(
  account uuid,p_media uuid,p_players text[],p_event uuid,p_day date,p_match text
) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare f bcr_app.media_files; m bcr_app.media; before_value jsonb; after_value jsonb;
begin
  if p_media is null or p_players is null or cardinality(p_players)>4 or array_position(p_players,null) is not null
    or (select count(distinct p) from unnest(p_players) p)<>cardinality(p_players)
    or (p_day is null)<>(p_match is null) or (p_day is not null and p_event is null)
    or (p_match is not null and (length(p_match) not between 1 and 100 or cardinality(p_players)=0))
    then return bcr_app.media_error('invalid_input'); end if;
  select x.* into f from bcr_app.media_files x join bcr_app.media y using(media_id)
    where x.media_id=p_media and y.author_id=account and y.author_role='photographer'
      and x.use_case in ('portfolio','player') and x.state<>'deleting' for update of x;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  select * into m from bcr_app.media where media_id=p_media;
  if not bcr_app.media_allowed(account,m.author_role,m.contract_version) or f.suspended_at is not null
    then return bcr_app.auth_error('role_denied'); end if;
  if f.use_case='player' and cardinality(p_players)=0 then return bcr_app.media_error('invalid_input'); end if;
  if exists(select from unnest(p_players) p where not exists(select from bcr_app.directory where id_bcr=p)
      or exists(select from bcr_app.media_tag_blocks b where b.media_id=p_media and b.id_bcr=p))
    then return bcr_app.media_error('player_unavailable'); end if;
  if p_event is not null and not bcr_app.ensure_event(p_event) then return bcr_app.media_error('event_unavailable'); end if;
  if p_match is not null and exists(select from unnest(p_players) p where not exists(
      select from bcr_stats.seats_v1 s join bcr_actif.participations a
        on a.tournoi=s.tournoi and a.jour=s.jour and a.rencontre=s.rencontre and a.id_bcr=s.player
      where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match and s.player=p))
    then return bcr_app.media_error('match_mismatch'); end if;
  before_value:=bcr_app.media_attribution(p_media);
  delete from bcr_app.media_players where media_id=p_media and not (id_bcr=any(p_players));
  update bcr_app.media_players set event_id=null,jour=null,rencontre=null
    where media_id=p_media and (event_id,jour,rencontre) is distinct from (p_event,p_day,p_match);
  update bcr_app.media set event_id=p_event where media_id=p_media and event_id is distinct from p_event;
  insert into bcr_app.media_players(media_id,id_bcr,event_id,jour,rencontre)
    select p_media,p,case when p_match is not null then p_event end,p_day,p_match from unnest(p_players) p
  on conflict(media_id,id_bcr) do update set event_id=excluded.event_id,jour=excluded.jour,rencontre=excluded.rencontre;
  after_value:=bcr_app.media_attribution(p_media);
  if after_value is distinct from before_value then
    perform bcr_app.log_media(p_media,account,'author','attribute',jsonb_build_object(
      'event',p_event,'day',p_day,'match',p_match,'players',to_jsonb(p_players)));
  end if;
  return jsonb_build_object('ok',true,'media_id',p_media)||after_value;
end $$;

create or replace function public.bcr_media_attribute_v1(
  p_media uuid,p_players text[] default '{}',p_event uuid default null,p_day date default null,p_match text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  return bcr_app.media_attribute(account,p_media,p_players,p_event,p_day,p_match);
end $$;

-- 11 : même publication, mais une photo masquée attend la décision sur la demande de retrait.
create function bcr_app.media_publish(account uuid,p_media uuid,p_publish boolean) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f bcr_app.media_files; m bcr_app.media;
begin
  if p_media is null or p_publish is null then return bcr_app.media_error('invalid_input'); end if;
  select x.* into f from bcr_app.media_files x join bcr_app.media y using(media_id)
    where x.media_id=p_media and y.author_id=account and x.state<>'deleting' for update of x;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  select * into m from bcr_app.media where media_id=p_media;
  if p_publish then
    if f.suspended_at is not null or not bcr_app.media_allowed(account,m.author_role,m.contract_version)
      then return bcr_app.auth_error('role_denied'); end if;
    if f.use_case='player' and not exists(select from bcr_app.media_players where media_id=p_media)
      then return bcr_app.media_error('invalid_input'); end if;
    update bcr_app.media_files set publish_requested_at=coalesce(publish_requested_at,clock_timestamp()),
      published_at=case when state='ready' and held_at is null then coalesce(published_at,clock_timestamp()) end
      where media_id=p_media returning * into f;
  else
    update bcr_app.media_files set publish_requested_at=null,published_at=null
      where media_id=p_media returning * into f;
  end if;
  perform bcr_app.log_media(p_media,account,'author',case when p_publish then 'publish' else 'unpublish' end);
  return jsonb_build_object('ok',true,'media_id',p_media,'requested',f.publish_requested_at is not null,
    'visible',f.published_at is not null,'held',f.held_at is not null);
end $$;

create or replace function public.bcr_media_publish_v1(p_media uuid,p_publish boolean) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  return bcr_app.media_publish(account,p_media,p_publish);
end $$;

-- 12 : la variante prête ne rend pas visible une photo masquée.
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
    published_at=case when publish_requested_at is not null and suspended_at is null and held_at is null
      then coalesce(published_at,clock_timestamp()) end
    where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

-- 7. Séances de dépôt.
create function bcr_app.photo_session_json(s bcr_app.photo_sessions) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('session_id',s.session_id,'day',s.day,'created_at',s.created_at,
    'event',(select jsonb_build_object('id',e.event_id,'title',e.title,'starts_on',e.starts_on,'ends_on',e.ends_on)
      from bcr_app.events e where e.event_id=s.event_id),
    'counts',(select jsonb_build_object('total',count(*),
        'pending',count(*) filter(where f.state='pending'),
        'processing',count(*) filter(where f.state='uploaded'),
        'ready',count(*) filter(where f.state='ready'),
        'rejected',count(*) filter(where f.state='rejected'),
        'visible',count(*) filter(where f.published_at is not null),
        'held',count(*) filter(where f.held_at is not null),
        'suspended',count(*) filter(where f.suspended_at is not null),
        'unattributed',count(*) filter(where not exists(select from bcr_app.media_players t where t.media_id=f.media_id)))
      from bcr_app.photo_session_media sm join bcr_app.media_files f using(media_id)
      where sm.session_id=s.session_id and f.state<>'deleting'))
$$;

create function public.bcr_photo_session_open_v1(p_event uuid,p_day date default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); s bcr_app.photo_sessions; e bcr_app.events; created boolean:=false;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_event is null then return bcr_app.media_error('invalid_input'); end if;
  if not 'photographer'=any(bcr_app.enabled_roles(account)) then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.ensure_event(p_event) then return bcr_app.media_error('event_unavailable'); end if;
  select * into strict e from bcr_app.events where event_id=p_event;
  if p_day is not null and p_day not between e.starts_on and coalesce(e.ends_on,e.starts_on)
    then return bcr_app.photo_tool_error('day_outside_event'); end if;
  insert into bcr_app.photo_sessions(author_id,event_id,day) values(account,p_event,p_day)
    on conflict on constraint one_session do nothing returning * into s;
  if found then created:=true;
  else select * into strict s from bcr_app.photo_sessions
    where author_id=account and event_id=p_event and day is not distinct from p_day;
  end if;
  return jsonb_build_object('ok',true,'created',created)||bcr_app.photo_session_json(s);
end $$;

create function public.bcr_photo_sessions_v1(p_limit int default 20,p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(bcr_app.photo_session_json(s) order by s.created_at desc,s.session_id),'[]') into result
    from (select * from bcr_app.photo_sessions where author_id=account
      order by created_at desc,session_id limit p_limit offset p_offset) s;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Réserve jusqu'à batch_size photos de galerie (portfolio) pour la séance, chacune avec son empreinte.
-- Chaque élément réussit ou échoue seul ; le tournoi de la séance est inscrit sur chaque photo réservée.
create function public.bcr_photo_session_reserve_v1(p_session uuid,p_items jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); s bcr_app.photo_sessions; item jsonb; pos int; r jsonb;
  results jsonb:='[]'; max_items int;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select batch_size into strict max_items from bcr_app.photo_tool_limits where singleton;
  if p_session is null or p_items is null or jsonb_typeof(p_items)<>'array'
    or jsonb_array_length(p_items) not between 1 and max_items
    or exists(select from jsonb_array_elements(p_items) x where case when jsonb_typeof(x)<>'object' then true
      else not (x ?& array['mime','bytes','sha256']) or exists(select from jsonb_object_keys(x) k where k not in ('mime','bytes','sha256'))
        or jsonb_typeof(x->'mime')<>'string' or jsonb_typeof(x->'sha256')<>'string' or jsonb_typeof(x->'bytes')<>'number'
        or (x->>'bytes')!~'^[0-9]{1,9}$' end)
    then return bcr_app.media_error('invalid_input'); end if;
  select * into s from bcr_app.photo_sessions where session_id=p_session and author_id=account;
  if not found then return bcr_app.photo_tool_error('session_unavailable'); end if;
  if not 'photographer'=any(bcr_app.enabled_roles(account)) then return bcr_app.auth_error('role_denied'); end if;
  for item,pos in select x,o-1 from jsonb_array_elements(p_items) with ordinality t(x,o) loop
    r:=bcr_app.media_reserve(account,'portfolio',item->>'mime',(item->>'bytes')::int,null,item->>'sha256');
    if (r->>'ok')::boolean then
      update bcr_app.media set event_id=s.event_id where media_id=(r->>'media_id')::uuid;
      insert into bcr_app.photo_session_media(media_id,session_id) values((r->>'media_id')::uuid,s.session_id);
      perform bcr_app.log_media((r->>'media_id')::uuid,account,'author','attribute',
        jsonb_build_object('event',s.event_id,'session',s.session_id));
    end if;
    results:=results||jsonb_build_array(jsonb_build_object('index',pos)||r);
  end loop;
  return jsonb_build_object('ok',true,'session_id',s.session_id,'items',results);
end $$;

-- Photos d'une séance avec leur état, pour reprendre un lot interrompu.
create function public.bcr_photo_session_v1(p_session uuid,p_limit int default 50,p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); s bcr_app.photo_sessions; result jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_session is null or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select * into s from bcr_app.photo_sessions where session_id=p_session and author_id=account;
  if not found then return bcr_app.photo_tool_error('session_unavailable'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('media_id',x.media_id,'state',x.state,
      'requested',x.publish_requested_at is not null,'visible',x.published_at is not null,
      'held',x.held_at is not null,'suspended',x.suspended_at is not null,'created_at',x.created_at,
      'processing_failed',x.state='uploaded' and x.process_attempts>=5,
      'rejected',case when x.reject_code is not null then bcr_app.media_error(x.reject_code)-'ok' end,
      'removed_players',(select coalesce(jsonb_agg(b.id_bcr order by b.id_bcr),'[]')
         from bcr_app.media_tag_blocks b where b.media_id=x.media_id))
      ||bcr_app.media_attribution(x.media_id) order by x.created_at,x.media_id),'[]') into result from (
    select m.media_id,m.created_at,f.state,f.publish_requested_at,f.published_at,f.held_at,f.suspended_at,
      f.process_attempts,f.reject_code
    from bcr_app.photo_session_media sm join bcr_app.media m using(media_id) join bcr_app.media_files f using(media_id)
    where sm.session_id=s.session_id and f.state<>'deleting'
    order by m.created_at,m.media_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true)||bcr_app.photo_session_json(s)||jsonb_build_object('items',result);
end $$;

-- 8. Attribution et publication en lot. Un appel du quota par lot ; chaque photo réussit ou échoue seule.
create function public.bcr_media_attribute_many_v1(
  p_media uuid[],p_players text[] default '{}',p_event uuid default null,p_day date default null,p_match text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); id uuid; results jsonb:='[]'; r jsonb; max_items int;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select bulk_size into strict max_items from bcr_app.photo_tool_limits where singleton;
  if p_media is null or cardinality(p_media) not between 1 and max_items or array_position(p_media,null) is not null
    or (select count(distinct x) from unnest(p_media) x)<>cardinality(p_media)
    then return bcr_app.media_error('invalid_input'); end if;
  foreach id in array p_media loop
    r:=bcr_app.media_attribute(account,id,p_players,p_event,p_day,p_match);
    results:=results||jsonb_build_array(case when (r->>'ok')::boolean
      then jsonb_build_object('media_id',id,'ok',true) else jsonb_build_object('media_id',id)||r end);
  end loop;
  return jsonb_build_object('ok',true,'items',results,
    'attributed',(select count(*) from jsonb_array_elements(results) x where (x->>'ok')::boolean));
end $$;

create function public.bcr_media_publish_many_v1(p_media uuid[],p_publish boolean) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); id uuid; results jsonb:='[]'; r jsonb; max_items int;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select bulk_size into strict max_items from bcr_app.photo_tool_limits where singleton;
  if p_publish is null or p_media is null or cardinality(p_media) not between 1 and max_items
    or array_position(p_media,null) is not null or (select count(distinct x) from unnest(p_media) x)<>cardinality(p_media)
    then return bcr_app.media_error('invalid_input'); end if;
  foreach id in array p_media loop
    r:=bcr_app.media_publish(account,id,p_publish);
    results:=results||jsonb_build_array(case when (r->>'ok')::boolean then r-'ok'||jsonb_build_object('ok',true)
      else jsonb_build_object('media_id',id)||r end);
  end loop;
  return jsonb_build_object('ok',true,'items',results);
end $$;

-- Rencontres validées d'un tournoi, filtrées par le nom d'un joueur (mots dans n'importe quel ordre,
-- accents ignorés, comme la recherche des fiches). Même forme de réponse que bcr_event_matches_v1 (version de 14,
-- avec le type de discipline) ; sans p_query, la réponse est identique à v1.
create function public.bcr_event_matches_v2(
  p_event uuid,p_day date default null,p_query text default null,p_limit int default 20,p_offset int default 0
) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[];
begin
  if p_event is null or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000
    or (p_query is not null and (length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'))
    then return bcr_app.media_error('invalid_input'); end if;
  if p_query is not null then
    words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
    if cardinality(words)=0 then return bcr_app.media_error('invalid_input'); end if;
  end if;
  -- Le nom est normalisé une fois par joueur du tournoi, pas une fois par place (20 ms sur le plus gros
  -- tournoi du staging, 2 432 places, contre 200 ms en normalisant chaque place).
  with found as (
    select distinct s.jour,s.rencontre from bcr_stats.seats_v1 s
    where s.tournoi=p_event and (p_day is null or s.jour=p_day)
      and exists(select from bcr_app.directory v where v.id_bcr=s.player)
      and (words is null or s.player in (
        select p.player from (select distinct player from bcr_stats.seats_v1 where tournoi=p_event) p
          join bcr_app.directory d on d.id_bcr=p.player
        where not exists(select from unnest(words) w where position(' '||w in ' '||bcr_sync.norm(d.nom))=0)))
    order by 1,2 limit p_limit offset p_offset)
  select coalesce(jsonb_agg((to_jsonb(x)||bcr_app.discipline_v1(x.discipline,x.per_side))-'per_side'
    order by day,match),'[]') into result from (
    select s.jour as day,s.rencontre as match,min(s.discipline) as discipline,
      max(jsonb_array_length(s.roster))/2 as per_side,
      jsonb_agg(jsonb_build_object('id_bcr',s.player,'name',d.nom,'side',s.side,'won',s.won)
        order by s.side,s.position_in_side) as players
    from found f join bcr_stats.seats_v1 s on s.tournoi=p_event and s.jour=f.jour and s.rencontre=f.rencontre
      join bcr_app.directory d on d.id_bcr=s.player
    group by s.jour,s.rencontre
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- 9. Notifications du retrait (catégorie « Mon compte et ma fiche »). Reprend 21 et ajoute ce cas.
create or replace function bcr_app.notification_text(cat text,data jsonb) returns jsonb
language plpgsql immutable set search_path=pg_catalog as $$
declare n integer; parts_fr text; parts_en text;
begin
  if cat='photo' then
    n:=greatest(coalesce((data->>'count')::int,1),1);
    return jsonb_build_object(
      'title',jsonb_build_object('fr',case when n=1 then 'Nouvelle photo' else 'Nouvelles photos' end,
        'en',case when n=1 then 'New photo' else 'New photos' end),
      'body',jsonb_build_object(
        'fr',case when n=1 then 'Une nouvelle photo de toi a été publiée.' else n||' nouvelles photos de toi ont été publiées.' end,
        'en',case when n=1 then 'A new photo of you was published.' else n||' new photos of you were published.' end));
  elsif cat='highlight' then
    return jsonb_build_object('title',jsonb_build_object('fr','Moment fort','en','Highlight'),
      'body',jsonb_build_object('fr','Un moment fort de ton match est en ligne.','en','A highlight from your match is now live.'));
  elsif cat='rating' then
    select string_agg(case c->>'pool' when 'singles' then 'Simple' when 'doubles' then 'Double' else 'Mixte' end
        ||' '||(c->>'after')||case when c->'before' is null or c->'before'='null'::jsonb then ' (nouvelle)'
          else ' ('||case when (c->>'after')::int>=(c->>'before')::int then '+' else '−' end
            ||abs((c->>'after')::int-(c->>'before')::int)||')' end,' · ' order by o),
      string_agg(case c->>'pool' when 'singles' then 'Singles' when 'doubles' then 'Doubles' else 'Mixed' end
        ||' '||(c->>'after')||case when c->'before' is null or c->'before'='null'::jsonb then ' (new)'
          else ' ('||case when (c->>'after')::int>=(c->>'before')::int then '+' else '−' end
            ||abs((c->>'after')::int-(c->>'before')::int)||')' end,' · ' order by o)
      into parts_fr,parts_en from jsonb_array_elements(data->'changes') with ordinality t(c,o);
    return jsonb_build_object('title',jsonb_build_object('fr','Ta cote BCR a changé','en','Your BCR rating changed'),
      'body',jsonb_build_object('fr',parts_fr,'en',parts_en));
  elsif data->>'kind'='media_takedown' then
    return jsonb_build_object('title',jsonb_build_object('fr','Demande de retrait','en','Removal request'),
      'body',case
        when data->>'role'='author' and data->>'status'='held' then jsonb_build_object(
          'fr','Une de tes photos est masquée pendant l''examen d''une demande de retrait.',
          'en','One of your photos is hidden while a removal request is reviewed.')
        when data->>'role'='author' and data->>'status'='accepted' then jsonb_build_object(
          'fr','Une de tes photos a été retirée après une demande de retrait.',
          'en','One of your photos was removed after a removal request.')
        when data->>'role'='author' then jsonb_build_object(
          'fr','La demande de retrait d''une de tes photos n''a pas été retenue.',
          'en','The removal request for one of your photos was not upheld.')
        when data->>'status'='accepted' then jsonb_build_object(
          'fr','La photo a été retirée comme tu l''as demandé.','en','The photo was removed as you requested.')
        else jsonb_build_object('fr','Ta demande de retrait n''a pas été retenue.','en','Your removal request was not upheld.') end);
  elsif data->>'kind'='match_report' then
    return jsonb_build_object('title',jsonb_build_object('fr','Signalement examiné','en','Report reviewed'),
      'body',case when data->>'status'='confirmed'
        then jsonb_build_object('fr','Ton signalement a été confirmé. La correction suivra la prochaine collecte.',
          'en','Your report was confirmed. The correction will follow the next data collection.')
        else jsonb_build_object('fr','Ton signalement n''a pas été retenu.','en','Your report was not upheld.') end);
  else
    return jsonb_build_object('title',jsonb_build_object('fr','Ta fiche','en','Your profile'),
      'body',case data->>'decision'
        when 'approve' then jsonb_build_object('fr','Ta fiche est maintenant associée à ton compte.',
          'en','Your profile is now linked to your account.')
        when 'reject' then jsonb_build_object('fr','Ta demande d''association n''a pas été retenue.',
          'en','Your link request was not approved.')
        else jsonb_build_object('fr','Ta fiche a été dissociée de ton compte après examen.',
          'en','Your profile was unlinked from your account after review.') end);
  end if;
end $$;

-- Une notification ne bloque jamais la décision : l'échec est seulement journalisé.
create function bcr_app.notify_takedown(account uuid,role text,status text,target uuid) returns void
language plpgsql set search_path=pg_catalog as $$
begin
  begin
    perform bcr_app.notify(account,'account',jsonb_build_object('kind','media_takedown','role',role,
      'status',status,'media',target));
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source','media_takedown','state',sqlstate);
  end;
end $$;

-- Lève le masquage s'il ne reste aucune demande masquante en attente. La publication demandée reprend.
create function bcr_app.media_release(target uuid,actor uuid,role text) returns boolean
language plpgsql set search_path=pg_catalog as $$
begin
  if exists(select from bcr_app.media_takedowns where media_id=target and status='pending' and held) then
    return false; end if;
  update bcr_app.media_files set held_at=null,
    published_at=case when state='ready' and publish_requested_at is not null and suspended_at is null
      then clock_timestamp() end
    where media_id=target and held_at is not null;
  if found then perform bcr_app.log_media(target,actor,role,'release'); end if;
  return found;
end $$;

-- 10. Demande de retrait par le titulaire d'une fiche identifiée (ou retirée) sur la photo.
create function public.bcr_media_takedown_v1(p_media uuid,p_player text,p_reason text,p_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); f bcr_app.media_files; t bcr_app.media_takedowns;
  minor boolean; clean text:=nullif(btrim(p_note),''); author uuid; per_day int;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_media is null or p_player is null or p_reason is null
    or p_reason not in ('not_me','privacy','minor','inappropriate','other')
    or (clean is not null and (length(clean)>500 or clean~'[[:cntrl:]]'))
    then return bcr_app.media_error('invalid_input'); end if;
  if bcr_app.athlete() is null or bcr_app.profile_owner(p_player) is distinct from account
    then return bcr_app.auth_error('role_denied'); end if;
  select x.* into f from bcr_app.media_files x where x.media_id=p_media and x.state<>'deleting'
    and x.use_case in ('portfolio','player') for update;
  if not found or not (exists(select from bcr_app.media_players where media_id=p_media and id_bcr=p_player)
      or exists(select from bcr_app.media_tag_blocks where media_id=p_media and id_bcr=p_player))
    then return bcr_app.photo_tool_error('photo_unavailable'); end if;
  select * into t from bcr_app.media_takedowns where media_id=p_media and requester_id=account and status='pending';
  if found then
    return jsonb_build_object('ok',true,'request_id',t.request_id,'status',t.status,'held',t.held,'created',false);
  end if;
  select takedowns_per_day into strict per_day from bcr_app.photo_tool_limits where singleton;
  if (select count(*) from bcr_app.media_takedowns where requester_id=account
      and created_at>clock_timestamp()-interval '1 day')>=per_day
    then return bcr_app.photo_tool_error('takedown_limit'); end if;
  -- Compte mineur, ou âge inconnu : masquer tout de suite.
  select coalesce((select age_band<>'adult' from bcr_app.account_settings where user_id=account),true) into minor;
  insert into bcr_app.media_takedowns(media_id,id_bcr,requester_id,reason,note,held)
    values(p_media,p_player,account,p_reason,clean,minor) returning * into t;
  if minor and f.held_at is null then
    update bcr_app.media_files set held_at=clock_timestamp(),published_at=null where media_id=p_media;
    perform bcr_app.log_media(p_media,account,'player','hold',jsonb_build_object('request',t.request_id));
    select author_id into author from bcr_app.media where media_id=p_media;
    perform bcr_app.notify_takedown(author,'author','held',p_media);
  end if;
  raise log '%',jsonb_build_object('event','bcr.media.takedown','held',minor);
  return jsonb_build_object('ok',true,'request_id',t.request_id,'status',t.status,'held',t.held,'created',true);
end $$;

create function public.bcr_media_takedown_withdraw_v1(p_request uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); t bcr_app.media_takedowns;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_request is null then return bcr_app.media_error('invalid_input'); end if;
  select * into t from bcr_app.media_takedowns where request_id=p_request and requester_id=account;
  if not found then return bcr_app.photo_tool_error('request_unavailable'); end if;
  if t.status='withdrawn' then return jsonb_build_object('ok',true,'request_id',t.request_id,'status',t.status); end if;
  if t.status<>'pending' then return bcr_app.photo_tool_error('request_unavailable'); end if;
  perform from bcr_app.media_files where media_id=t.media_id for update;
  update bcr_app.media_takedowns set status='withdrawn',decided_at=clock_timestamp() where request_id=p_request;
  perform bcr_app.media_release(t.media_id,account,'player');
  return jsonb_build_object('ok',true,'request_id',t.request_id,'status','withdrawn');
end $$;

create function public.bcr_my_takedowns_v1(p_limit int default 20,p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('request_id',request_id,'media_id',media_id,'id_bcr',id_bcr,
      'reason',reason,'note',note,'status',status,'held',held,'created_at',created_at,'decided_at',decided_at)
      order by created_at desc,request_id),'[]') into result
    from (select * from bcr_app.media_takedowns where requester_id=account
      order by created_at desc,request_id limit p_limit offset p_offset) t;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- 11. File de l'administrateur, les plus anciennes d'abord.
create function public.bcr_admin_takedowns_v1(p_status text default 'pending',p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_status is null or p_status not in ('pending','accepted','rejected','withdrawn')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('request_id',t.request_id,'media_id',t.media_id,'id_bcr',t.id_bcr,
      'player_name',(select nom from bcr_actif.registre r where r.id_bcr=t.id_bcr),
      'requester_minor',coalesce((select age_band<>'adult' from bcr_app.account_settings a where a.user_id=t.requester_id),true),
      'reason',t.reason,'note',t.note,'status',t.status,'held',t.held,'created_at',t.created_at,'decided_at',t.decided_at,
      'author_id',m.author_id,'photo',jsonb_build_object('state',f.state,'visible',f.published_at is not null,
        'held',f.held_at is not null,'suspended',f.suspended_at is not null),
      'other_pending',(select count(*) from bcr_app.media_takedowns o where o.media_id=t.media_id
        and o.status='pending' and o.request_id<>t.request_id))
      ||bcr_app.media_attribution(t.media_id)
      order by case when p_status='pending' then t.created_at end,
        case when p_status<>'pending' then t.decided_at end desc,t.request_id),'[]') into result
    from (select * from bcr_app.media_takedowns where status=p_status
      order by case when p_status='pending' then created_at end,
        case when p_status<>'pending' then decided_at end desc,request_id limit p_limit offset p_offset) t
    join bcr_app.media m using(media_id) join bcr_app.media_files f using(media_id);
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- accept : la photo est suspendue (comme bcr_admin_media_v1) et toutes les demandes en attente sur elle
-- sont acceptées. reject : la demande est refusée et la photo reprend sa publication si plus rien ne la masque.
create function public.bcr_admin_takedown_decide_v1(p_request uuid,p_decision text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); t bcr_app.media_takedowns; author uuid; who uuid;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_request is null or p_decision is null or p_decision not in ('accept','reject')
    then return bcr_app.media_error('invalid_input'); end if;
  select * into t from bcr_app.media_takedowns where request_id=p_request;
  if not found then return bcr_app.photo_tool_error('request_unavailable'); end if;
  perform from bcr_app.media_files where media_id=t.media_id for update;
  select * into t from bcr_app.media_takedowns where request_id=p_request;
  if t.status<>'pending' then
    if t.status=(p_decision||'ed') then return jsonb_build_object('ok',true,'request_id',t.request_id,'status',t.status); end if;
    return bcr_app.photo_tool_error('request_unavailable');
  end if;
  select author_id into author from bcr_app.media where media_id=t.media_id;
  if p_decision='accept' then
    update bcr_app.media_files set held_at=null,suspended_at=coalesce(suspended_at,clock_timestamp()),
      publish_requested_at=null,published_at=null where media_id=t.media_id;
    perform bcr_app.log_media(t.media_id,account,'admin','suspend',jsonb_build_object('request',t.request_id));
    for who in update bcr_app.media_takedowns set status='accepted',decided_at=clock_timestamp(),decided_by=account
        where media_id=t.media_id and status='pending' returning requester_id loop
      perform bcr_app.notify_takedown(who,'requester','accepted',t.media_id);
    end loop;
    perform bcr_app.notify_takedown(author,'author','accepted',t.media_id);
  else
    update bcr_app.media_takedowns set status='rejected',decided_at=clock_timestamp(),decided_by=account
      where request_id=p_request;
    perform bcr_app.notify_takedown(t.requester_id,'requester','rejected',t.media_id);
    if bcr_app.media_release(t.media_id,account,'admin') then
      perform bcr_app.notify_takedown(author,'author','rejected',t.media_id);
    end if;
  end if;
  raise log '%',jsonb_build_object('event','bcr.media.takedown_decided','decision',p_decision);
  return jsonb_build_object('ok',true,'request_id',t.request_id,'status',p_decision||'ed');
end $$;

revoke all on function bcr_app.photo_tool_error(text),
  bcr_app.media_reserve(uuid,text,text,integer,text,text),
  bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text),
  bcr_app.media_publish(uuid,uuid,boolean),
  bcr_app.photo_session_json(bcr_app.photo_sessions),
  bcr_app.notify_takedown(uuid,text,text,uuid),
  bcr_app.media_release(uuid,uuid,text),
  public.bcr_photo_session_open_v1(uuid,date),
  public.bcr_photo_sessions_v1(integer,integer),
  public.bcr_photo_session_reserve_v1(uuid,jsonb),
  public.bcr_photo_session_v1(uuid,integer,integer),
  public.bcr_media_attribute_many_v1(uuid[],text[],uuid,date,text),
  public.bcr_media_publish_many_v1(uuid[],boolean),
  public.bcr_event_matches_v2(uuid,date,text,integer,integer),
  public.bcr_media_takedown_v1(uuid,text,text,text),
  public.bcr_media_takedown_withdraw_v1(uuid),
  public.bcr_my_takedowns_v1(integer,integer),
  public.bcr_admin_takedowns_v1(text,integer,integer),
  public.bcr_admin_takedown_decide_v1(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_photo_session_open_v1(uuid,date),
  public.bcr_photo_sessions_v1(integer,integer),
  public.bcr_photo_session_reserve_v1(uuid,jsonb),
  public.bcr_photo_session_v1(uuid,integer,integer),
  public.bcr_media_attribute_many_v1(uuid[],text[],uuid,date,text),
  public.bcr_media_publish_many_v1(uuid[],boolean),
  public.bcr_event_matches_v2(uuid,date,text,integer,integer),
  public.bcr_media_takedown_v1(uuid,text,text,text),
  public.bcr_media_takedown_withdraw_v1(uuid),
  public.bcr_my_takedowns_v1(integer,integer),
  public.bcr_admin_takedowns_v1(text,integer,integer),
  public.bcr_admin_takedown_decide_v1(uuid,text) to authenticated;
