-- Retrait de 28 à vide uniquement, sans CASCADE. Refusé dès qu'une séance, une demande de retrait, une photo
-- masquée ou une trace de masquage existe. Restaure les fonctions de 11, 12, 13 et 21 telles qu'elles étaient.
lock table bcr_app.photo_sessions,bcr_app.photo_session_media,bcr_app.media_takedowns,bcr_app.media_files
  in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.photo_sessions) or exists(select from bcr_app.media_takedowns)
    or exists(select from bcr_app.media_files where held_at is not null)
    or exists(select from bcr_app.media_attribution_log where action in ('hold','release'))
  then raise exception 'Données de 28 présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;

-- 13 : dépôt.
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

-- 11 : attribution.
create or replace function public.bcr_media_attribute_v1(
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

-- 11 : publication.
create or replace function public.bcr_media_publish_v1(p_media uuid,p_publish boolean) returns jsonb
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

-- 12 : variante prête.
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

-- 21 : textes des notifications.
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

drop function public.bcr_photo_session_open_v1(uuid,date),public.bcr_photo_sessions_v1(integer,integer),
  public.bcr_photo_session_reserve_v1(uuid,jsonb),public.bcr_photo_session_v1(uuid,integer,integer),
  public.bcr_media_attribute_many_v1(uuid[],text[],uuid,date,text),public.bcr_media_publish_many_v1(uuid[],boolean),
  public.bcr_event_matches_v2(uuid,date,text,integer,integer),public.bcr_media_takedown_v1(uuid,text,text,text),
  public.bcr_media_takedown_withdraw_v1(uuid),public.bcr_my_takedowns_v1(integer,integer),
  public.bcr_admin_takedowns_v1(text,integer,integer),public.bcr_admin_takedown_decide_v1(uuid,text),
  bcr_app.photo_session_json(bcr_app.photo_sessions),bcr_app.notify_takedown(uuid,text,text,uuid),
  bcr_app.media_release(uuid,uuid,text),bcr_app.media_reserve(uuid,text,text,integer,text,text),
  bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text),bcr_app.media_publish(uuid,uuid,boolean),
  bcr_app.photo_tool_error(text);
drop table bcr_app.media_takedowns,bcr_app.photo_session_media,bcr_app.photo_sessions,bcr_app.photo_tool_limits;
alter table bcr_app.media_files drop constraint media_hold,drop column held_at;
alter table bcr_app.media_attribution_log
  drop constraint media_attribution_log_action_check,
  add constraint media_attribution_log_action_check check(action in
    ('attribute','untag','publish','unpublish','suspend','restore'));
