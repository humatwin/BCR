-- 11 • Attribution des photos aux joueurs et aux matchs. Une transaction après 10.
-- Aucune attribution automatique. Déposer et publier restent deux actes distincts.
-- Décision du propriétaire (2026-12-15) : le photographe publie sous sa responsabilité
-- contractuelle, sans autorisation préalable du joueur, y compris pour un mineur.
-- Le joueur titulaire peut retirer son nom d'une photo. L'administrateur peut tout retirer.
do $$ begin
  if to_regprocedure('public.bcr_profile_v1(text)') is null
    or to_regclass('bcr_app.media_hashes') is not null
  then raise exception 'Installer 11 une seule fois, après 10' using errcode='55000'; end if;
end $$;

-- Intention de publication distincte de la diffusion effective.
-- published_at n'est renseigné qu'une fois la variante autorisée prête (étape 7).
alter table bcr_app.media_files
  add column publish_requested_at timestamptz,
  add column suspended_at timestamptz,
  add constraint media_suspension check(suspended_at is null
    or (publish_requested_at is null and published_at is null));

-- Empreinte SHA-256 déclarée par le client. Elle sera contrôlée sur les octets à l'étape 7.
create table bcr_app.media_hashes (
  author_id uuid not null references bcr_app.users,
  sha256 bytea not null check(length(sha256)=32),
  media_id uuid not null unique references bcr_app.media on delete cascade,
  primary key(author_id,sha256)
);

-- Un retrait par le joueur ou l'administrateur interdit toute nouvelle attribution sur cette photo.
create table bcr_app.media_tag_blocks (
  media_id uuid not null references bcr_app.media on delete cascade,
  id_bcr text not null references bcr_actif.registre,
  by_role text not null check(by_role in ('player','admin')),
  blocked_at timestamptz not null default clock_timestamp(),
  primary key(media_id,id_bcr)
);

-- Trace des attributions et des décisions. Supprimée avec la photo, sans donnée de contact.
create table bcr_app.media_attribution_log (
  entry_id bigint generated always as identity primary key,
  media_id uuid not null references bcr_app.media on delete cascade,
  actor_id uuid not null,
  actor_role text not null check(actor_role in ('author','player','admin')),
  action text not null check(action in ('attribute','untag','publish','unpublish','suspend','restore')),
  detail jsonb not null default '{}',
  at timestamptz not null default clock_timestamp()
);
create index attribution_by_media on bcr_app.media_attribution_log(media_id,entry_id);
create index tag_blocks_by_player on bcr_app.media_tag_blocks(id_bcr);
-- Sélection d'une rencontre par tournoi et jour sans parcourir tous les sièges.
create index seats_match on bcr_stats.seats_v1(tournoi,jour,rencontre);

alter table bcr_app.media_hashes enable row level security;
alter table bcr_app.media_tag_blocks enable row level security;
alter table bcr_app.media_attribution_log enable row level security;
revoke all on bcr_app.media_hashes,bcr_app.media_tag_blocks,bcr_app.media_attribution_log
  from public,anon,authenticated,service_role;

create function bcr_app.media_error(k text) returns jsonb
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

-- Le tournoi provient du calendrier collecté. Aucun titre inventé.
create function bcr_app.ensure_event(target uuid) returns boolean
language plpgsql set search_path=pg_catalog as $$
begin
  if target is null then return false; end if;
  if not exists(select from bcr_app.events where event_id=target) then
    insert into bcr_app.events(event_id,title,starts_on,ends_on)
      select tid,btrim(title),starts_on,ends_on from bcr_sync.tournaments
      where tid=target and length(btrim(title)) between 1 and 500
      order by batch desc limit 1
    on conflict(event_id) do nothing;
  end if;
  return exists(select from bcr_app.events where event_id=target);
end $$;

-- Attribution courante d'une photo, lisible par son auteur et l'API publique.
create function bcr_app.media_attribution(target uuid) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object(
    'event',(select jsonb_build_object('id',e.event_id,'title',e.title,'starts_on',e.starts_on,'ends_on',e.ends_on)
      from bcr_app.media m join bcr_app.events e using(event_id) where m.media_id=target),
    'day',(select min(jour) from bcr_app.media_players where media_id=target),
    'match',(select min(rencontre) from bcr_app.media_players where media_id=target),
    'players',coalesce((select jsonb_agg(jsonb_build_object('id_bcr',t.id_bcr,'name',d.nom) order by t.linked_at,t.id_bcr)
      from bcr_app.media_players t join bcr_app.directory d using(id_bcr) where t.media_id=target),'[]'))
$$;

create function bcr_app.log_media(target uuid,actor uuid,role text,act text,info jsonb default '{}')
returns void language sql set search_path=pg_catalog as $$
  insert into bcr_app.media_attribution_log(media_id,actor_id,actor_role,action,detail)
    values(target,actor,role,act,info)
$$;

-- 08/10 : même contrat, plus une empreinte facultative en SQL pour préserver les appels existants.
-- Le service média l'exige pour les photos de photographe.
drop function public.bcr_media_upload_v1(text,text,integer,text);
create function public.bcr_media_upload_v1(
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

-- 10 : la variante prête rend visible une publication déjà demandée, jamais une autre photo.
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

-- Tournois du calendrier collecté, les plus récents d'abord.
create function public.bcr_find_events_v1(p_query text default null,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; q text:=lower(btrim(p_query));
begin
  if (p_query is not null and (length(q) not between 2 and 100 or p_query~'[[:cntrl:]]'))
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by starts_on desc,id),'[]') into result from (
    select id,title,starts_on,ends_on from (
      select distinct on(tid) tid id,btrim(title) title,starts_on,ends_on from bcr_sync.tournaments
      order by tid,batch desc) t
    where q is null or strpos(lower(title),q)>0
    order by starts_on desc,id limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Rencontres validées d'un tournoi. Les joueurs suspendus du répertoire sont omis.
create function public.bcr_event_matches_v1(p_event uuid,p_day date default null,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_event is null or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by day,match),'[]') into result from (
    select s.jour as day,s.rencontre as match,min(s.discipline) as discipline,
      jsonb_agg(jsonb_build_object('id_bcr',s.player,'name',d.nom,'side',s.side,'won',s.won)
        order by s.side,s.position_in_side) as players
    from bcr_stats.seats_v1 s join bcr_app.directory d on d.id_bcr=s.player
    where s.tournoi=p_event and (p_day is null or s.jour=p_day)
    group by s.jour,s.rencontre order by s.jour,s.rencontre limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Remplace l'attribution complète d'une photo de photographe. Rejouable.
create function public.bcr_media_attribute_v1(
  p_media uuid,p_players text[] default '{}',p_event uuid default null,p_day date default null,p_match text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id(); f bcr_app.media_files; m bcr_app.media; before_value jsonb; after_value jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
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
  -- Une personne identifiée sur une photo de match doit occuper une place validée de cette rencontre.
  if p_match is not null and exists(select from unnest(p_players) p where not exists(
      select from bcr_stats.seats_v1 s join bcr_actif.participations a
        on a.tournoi=s.tournoi and a.jour=s.jour and a.rencontre=s.rencontre and a.id_bcr=s.player
      where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match and s.player=p))
    then return bcr_app.media_error('match_mismatch'); end if;
  before_value:=bcr_app.media_attribution(p_media);
  delete from bcr_app.media_players where media_id=p_media and not (id_bcr=any(p_players));
  -- Détacher les places avant de changer de tournoi afin de respecter la clé (media_id,event_id).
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

-- Publication par l'auteur. La diffusion attend la variante prête de l'étape 7.
create function public.bcr_media_publish_v1(p_media uuid,p_publish boolean) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); f bcr_app.media_files; m bcr_app.media;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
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
      published_at=case when state='ready' then coalesce(published_at,clock_timestamp()) end
      where media_id=p_media returning * into f;
  else
    update bcr_app.media_files set publish_requested_at=null,published_at=null
      where media_id=p_media returning * into f;
  end if;
  perform bcr_app.log_media(p_media,account,'author',case when p_publish then 'publish' else 'unpublish' end);
  return jsonb_build_object('ok',true,'media_id',p_media,'requested',f.publish_requested_at is not null,
    'visible',f.published_at is not null);
end $$;

-- Le titulaire de la fiche ou l'administrateur retire un nom. Aucune réattribution possible ensuite.
create function public.bcr_media_untag_v1(p_media uuid,p_player text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); role text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_media is null or p_player is null then return bcr_app.media_error('invalid_input'); end if;
  if bcr_app.athlete() is not null and bcr_app.profile_owner(p_player)=account then role:='player';
  elsif bcr_app.usage_admin() then role:='admin';
  else return bcr_app.auth_error('role_denied'); end if;
  perform from bcr_app.media_files where media_id=p_media for update;
  if exists(select from bcr_app.media_tag_blocks where media_id=p_media and id_bcr=p_player) then
    return jsonb_build_object('ok',true,'media_id',p_media,'removed',true);
  end if;
  if not exists(select from bcr_app.media_players where media_id=p_media and id_bcr=p_player)
    then return bcr_app.auth_error('role_denied'); end if;
  delete from bcr_app.media_players where media_id=p_media and id_bcr=p_player;
  insert into bcr_app.media_tag_blocks(media_id,id_bcr,by_role) values(p_media,p_player,role);
  perform bcr_app.log_media(p_media,account,role,'untag',jsonb_build_object('player',p_player));
  raise log '%',jsonb_build_object('event','bcr.media.untagged','by',role);
  return jsonb_build_object('ok',true,'media_id',p_media,'removed',true);
end $$;

-- Retrait administratif d'une publication abusive. Le rétablissement exige une nouvelle publication.
create function public.bcr_admin_media_v1(p_media uuid,p_action text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_media is null or p_action is null or p_action not in ('suspend','restore')
    then return bcr_app.media_error('invalid_input'); end if;
  perform from bcr_app.media_files where media_id=p_media and state<>'deleting' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  update bcr_app.media_files set
    suspended_at=case when p_action='suspend' then coalesce(suspended_at,clock_timestamp()) end,
    publish_requested_at=case when p_action='suspend' then null else publish_requested_at end,
    published_at=case when p_action='suspend' then null else published_at end
    where media_id=p_media;
  perform bcr_app.log_media(p_media,account,'admin',p_action);
  return jsonb_build_object('ok',true,'media_id',p_media,'suspended',p_action='suspend');
end $$;

-- Galerie publique d'une fiche. Les liens d'image restent signés par le service média.
create function public.bcr_player_media_v1(p_player text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.profile_error('unavailable'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('media_id',media_id,'published_at',published_at)
      ||bcr_app.media_attribution(media_id) order by linked_at desc,media_id),'[]') into result from (
    select t.media_id,t.linked_at,f.published_at from bcr_app.media_players t
      join bcr_app.media_files f using(media_id)
      where t.id_bcr=p_player and f.state='ready' and f.use_case in ('portfolio','player')
        and f.published_at<=statement_timestamp()
      order by t.linked_at desc,t.media_id limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'items',result);
end $$;

-- Photos du photographe connecté, tous états sauf suppression en cours.
create function public.bcr_my_media_v1(p_limit int default 20,p_offset int default 0)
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


revoke all on function bcr_app.media_error(text),bcr_app.ensure_event(uuid),bcr_app.media_attribution(uuid),
  bcr_app.log_media(uuid,uuid,text,text,jsonb),
  public.bcr_media_upload_v1(text,text,integer,text,text),
  public.bcr_find_events_v1(text,integer,integer),
  public.bcr_event_matches_v1(uuid,date,integer,integer),
  public.bcr_media_attribute_v1(uuid,text[],uuid,date,text),
  public.bcr_media_publish_v1(uuid,boolean),
  public.bcr_media_untag_v1(uuid,text),
  public.bcr_admin_media_v1(uuid,text),
  public.bcr_player_media_v1(text,integer,integer),
  public.bcr_my_media_v1(integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.bcr_player_media_v1(text,integer,integer) to anon,authenticated;
grant execute on function public.bcr_media_upload_v1(text,text,integer,text,text),
  public.bcr_find_events_v1(text,integer,integer),
  public.bcr_event_matches_v1(uuid,date,integer,integer),
  public.bcr_media_attribute_v1(uuid,text[],uuid,date,text),
  public.bcr_media_publish_v1(uuid,boolean),
  public.bcr_media_untag_v1(uuid,text),
  public.bcr_admin_media_v1(uuid,text),
  public.bcr_my_media_v1(integer,integer) to authenticated;
