-- 19 • Chaîne de montage des shorts (étape 12/20). Une transaction après 18.
-- Un enregistrement de live (copie locale faite par OBS pendant la diffusion YouTube) est découpé en
-- extraits verticaux 9:16 avec le logo BCR et une image d'aperçu. Le découpage tourne dans le service
-- média (Node, ffmpeg). La source n'entre jamais dans Storage ni en base : seuls son identifiant, sa
-- durée et sa date d'effacement sont connus ici. Aucun cron, webhook ni fournisseur vidéo.
-- Décisions du propriétaire (2026-12-15) : fond flouté pour garder tout le terrain, extraits de 5 à
-- 60 secondes, logo BCR, demandes réservées au système et à l'administrateur, aucun extrait visible
-- avant le consentement à l'image (étape 17).
do $$ begin
  if to_regclass('bcr_sync.national') is null
  then raise exception 'La migration 18 doit être installée avant 19' using errcode='55000'; end if;
  if to_regclass('bcr_app.video_recordings') is not null
  then raise exception '19 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Conteneur privé des extraits et de leurs aperçus. Aucune politique client : seul le service
-- dépose et signe. 50 Mio couvre 60 s en 1080×1920 au débit plafonné par le service.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
  values('bcr-clips','bcr-clips',false,52428800,array['video/mp4','image/webp']);

-- 2. Réglages ajustables, une seule ligne. Plafonds de staging, aucun quota commercial.
create table bcr_app.video_limits (
  singleton boolean primary key default true check(singleton),
  min_clip_ms integer not null default 5000 check(min_clip_ms between 1000 and 60000),
  max_clip_ms integer not null default 60000 check(max_clip_ms between 1000 and 180000),
  max_recording_ms integer not null default 14400000 check(max_recording_ms between 60000 and 43200000),
  source_ttl interval not null default '72 hours' check(source_ttl between interval '1 hour' and interval '7 days'),
  max_clips integer not null default 40 check(max_clips between 1 and 1000000),
  clip_bytes integer not null default 52428800 check(clip_bytes between 1048576 and 52428800),
  poster_bytes integer not null default 1048576 check(poster_bytes between 10240 and 5242880),
  signed_seconds integer not null default 60 check(signed_seconds between 10 and 300),
  check(min_clip_ms<=max_clip_ms)
);
insert into bcr_app.video_limits default values;

-- 3. Enregistrement d'un live. Le fichier vit sur la machine du service sous <recording_id>.<container>,
-- jusqu'à son effacement. Le match est une référence de la source (jour + rencontre), facultative :
-- un live peut précéder la publication du résultat. L'attribution vérifiée relève de l'étape 13.
create table bcr_app.video_recordings (
  recording_id uuid primary key default gen_random_uuid(),
  event_id uuid not null references bcr_app.events,
  match_day date,
  match_ref text check(length(match_ref) between 1 and 200 and match_ref !~ '[[:cntrl:]]'),
  court text check(length(court) between 1 and 40 and court=btrim(court) and court !~ '[[:cntrl:]<>]'),
  container text not null check(container in ('mp4','mov','mkv')),
  duration_ms integer not null check(duration_ms>=1000),
  origin text not null check(origin in ('admin','system')),
  registered_by uuid references bcr_app.users,
  created_at timestamptz not null default clock_timestamp(),
  purge_after timestamptz not null,
  closed_at timestamptz,
  purged_at timestamptz,
  check((match_day is null)=(match_ref is null)),
  check((origin='admin')=(registered_by is not null)),
  check(purge_after>created_at)
);
create index video_recordings_due on bcr_app.video_recordings(purge_after,recording_id) where purged_at is null;
alter table bcr_app.video_recordings enable row level security;
revoke all on bcr_app.video_recordings from public,anon,authenticated,service_role;

-- 4. File des extraits. process_after sert de bail, comme pour les photos (12).
create table bcr_app.video_clips (
  clip_id uuid primary key default gen_random_uuid(),
  recording_id uuid not null references bcr_app.video_recordings,
  start_ms integer not null check(start_ms>=0),
  end_ms integer not null,
  origin text not null check(origin in ('admin','system')),
  requested_by uuid references bcr_app.users,
  state text not null default 'queued' check(state in ('queued','ready','rejected','deleting')),
  attempts smallint not null default 0 check(attempts between 0 and 5),
  process_after timestamptz,
  process_error text check(process_error in
    ('source_unavailable','storage_unavailable','watermark_unavailable','processing_error')),
  reject_code text check(reject_code in
    ('source_missing','source_unreadable','source_mismatch','source_too_small','clip_out_of_range',
     'output_too_large','source_expired')),
  clip_bytes integer check(clip_bytes>0),
  poster_bytes integer check(poster_bytes>0),
  created_at timestamptz not null default clock_timestamp(),
  ready_at timestamptz,
  check(end_ms>start_ms),
  check((origin='admin')=(requested_by is not null)),
  check((state='rejected')<=(reject_code is not null) and (reject_code is null or state in ('rejected','deleting'))),
  check((state='ready')<=(ready_at is not null and clip_bytes is not null and poster_bytes is not null)),
  unique(recording_id,start_ms,end_ms)
);
create index video_clips_queue on bcr_app.video_clips(process_after nulls first,clip_id)
  where state='queued' and attempts<5;
create index video_clips_by_recording on bcr_app.video_clips(recording_id,start_ms);
alter table bcr_app.video_clips enable row level security;
revoke all on bcr_app.video_clips,bcr_app.video_limits from public,anon,authenticated,service_role;
alter table bcr_app.video_limits enable row level security;

-- Chemins opaques et déterministes dans bcr-clips.
create function bcr_app.clip_key(id uuid) returns text
language sql immutable strict set search_path=pg_catalog as $$ select id::text||'/clip.mp4' $$;
create function bcr_app.poster_key(id uuid) returns text
language sql immutable strict set search_path=pg_catalog as $$ select id::text||'/poster.webp' $$;
create function bcr_app.recording_file(r bcr_app.video_recordings) returns text
language sql immutable strict set search_path=pg_catalog as $$ select r.recording_id::text||'.'||r.container $$;

-- Qui demande : la clé de service (le système, puis l'IA de l'étape dédiée) ou un administrateur connecté.
-- Le mode actif et les métadonnées JWT ne donnent jamais le rôle administrateur (voir usage_admin, 09).
create function bcr_app.video_actor() returns text
language sql stable set search_path=pg_catalog as $$
  select case when auth.jwt()->>'role'='service_role' then 'system'
    when bcr_app.usage_admin() then 'admin' end
$$;

create function bcr_app.video_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('event_unavailable','Tournoi introuvable.','Tournament not found.'),
    ('recording_unavailable','Enregistrement introuvable, fermé ou déjà effacé.','Recording not found, closed or already erased.'),
    ('clip_length','Un extrait dure de 5 à 60 secondes.','A clip lasts 5 to 60 seconds.'),
    ('clip_out_of_range','L''extrait dépasse la durée de l''enregistrement.','The clip goes past the end of the recording.'),
    ('clip_quota','Limite d''extraits atteinte.','Clip limit reached.'),
    ('cleanup_pending','Fichiers encore présents. Suppression à terminer.','Files still present. Deletion pending.'),
    ('confirm_deletion','Confirme la suppression définitive.','Confirm permanent deletion.'),
    ('source_missing','Enregistrement introuvable sur la machine de traitement.','Recording missing on the processing machine.'),
    ('source_unreadable','Enregistrement illisible ou sans image.','Recording unreadable or without video.'),
    ('source_mismatch','La durée du fichier ne correspond pas à l''enregistrement déclaré.','The file duration does not match the declared recording.'),
    ('source_too_small','Image de l''enregistrement trop petite (640×360 minimum).','Recording picture too small (640×360 minimum).'),
    ('output_too_large','Extrait trop lourd après compression.','Clip too large after compression.'),
    ('source_expired','Enregistrement effacé avant le découpage.','Recording erased before cutting.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- 5. Déclarer un enregistrement. Le fichier doit ensuite être déposé par l'opérateur sous le nom
-- renvoyé, dans le dossier des enregistrements du service. Il sera effacé au plus tard à purge_after.
create function public.bcr_video_recording_v1(
  p_event uuid,p_container text,p_duration_ms integer,
  p_day date default null,p_match text default null,p_court text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor text:=bcr_app.video_actor(); account uuid:=bcr_app.session_user_id();
  limits bcr_app.video_limits; r bcr_app.video_recordings; clean_court text;
begin
  if actor is null then return bcr_app.auth_error('role_denied'); end if;
  if actor='admin' and not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select * into strict limits from bcr_app.video_limits where singleton;
  clean_court:=nullif(regexp_replace(btrim(coalesce(p_court,'')),'\s+',' ','g'),'');
  if p_event is null or p_container is null or p_container not in ('mp4','mov','mkv')
    or p_duration_ms is null or p_duration_ms not between limits.min_clip_ms and limits.max_recording_ms
    or (p_day is null)<>(p_match is null)
    or (p_match is not null and (length(btrim(p_match)) not between 1 and 200 or p_match~'[[:cntrl:]]'))
    or (clean_court is not null and (length(clean_court)>40 or clean_court~'[[:cntrl:]<>]'))
    then return bcr_app.video_error('invalid_input'); end if;
  if not bcr_app.ensure_event(p_event) then return bcr_app.video_error('event_unavailable'); end if;
  insert into bcr_app.video_recordings(event_id,match_day,match_ref,court,container,duration_ms,origin,
      registered_by,purge_after)
    values(p_event,p_day,btrim(p_match),clean_court,p_container,p_duration_ms,actor,
      case when actor='admin' then account end,clock_timestamp()+limits.source_ttl)
    returning * into r;
  raise log '%',jsonb_build_object('event','bcr.video.recording','origin',actor);
  return jsonb_build_object('ok',true,'recording_id',r.recording_id,'file',bcr_app.recording_file(r),
    'purge_after',r.purge_after);
end $$;

-- Plus aucune demande d'extrait. La source sera effacée dès que la file de cet enregistrement est vide.
create function public.bcr_video_recording_close_v1(p_recording uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor text:=bcr_app.video_actor(); r bcr_app.video_recordings;
begin
  if actor is null then return bcr_app.auth_error('role_denied'); end if;
  if actor='admin' and not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  update bcr_app.video_recordings set closed_at=coalesce(closed_at,clock_timestamp())
    where recording_id=p_recording and purged_at is null returning * into r;
  if not found then return bcr_app.video_error('recording_unavailable'); end if;
  return jsonb_build_object('ok',true,'closed_at',r.closed_at);
end $$;

-- 6. Demander un extrait. Une même plage sur le même enregistrement renvoie l'extrait existant.
create function public.bcr_video_clip_v1(p_recording uuid,p_start_ms integer,p_end_ms integer) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor text:=bcr_app.video_actor(); account uuid:=bcr_app.session_user_id();
  limits bcr_app.video_limits; r bcr_app.video_recordings; c bcr_app.video_clips;
begin
  if actor is null then return bcr_app.auth_error('role_denied'); end if;
  if actor='admin' and not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_recording is null or p_start_ms is null or p_end_ms is null or p_start_ms<0 or p_end_ms<=p_start_ms
    then return bcr_app.video_error('invalid_input'); end if;
  -- Verrou du plafond global : deux demandes simultanées ne le dépassent jamais.
  select * into strict limits from bcr_app.video_limits where singleton for update;
  select * into r from bcr_app.video_recordings where recording_id=p_recording for share;
  if not found or r.closed_at is not null or r.purged_at is not null or r.purge_after<=clock_timestamp()
    then return bcr_app.video_error('recording_unavailable'); end if;
  if p_end_ms-p_start_ms not between limits.min_clip_ms and limits.max_clip_ms
    then return bcr_app.video_error('clip_length'); end if;
  if p_end_ms>r.duration_ms then return bcr_app.video_error('clip_out_of_range'); end if;
  select * into c from bcr_app.video_clips where recording_id=p_recording and start_ms=p_start_ms and end_ms=p_end_ms;
  if found then
    return jsonb_build_object('ok',true,'clip_id',c.clip_id,'state',c.state,'duplicate',true);
  end if;
  if (select count(*) from bcr_app.video_clips)>=limits.max_clips then return bcr_app.video_error('clip_quota'); end if;
  insert into bcr_app.video_clips(recording_id,start_ms,end_ms,origin,requested_by)
    values(p_recording,p_start_ms,p_end_ms,actor,case when actor='admin' then account end) returning * into c;
  raise log '%',jsonb_build_object('event','bcr.video.clip.queued','origin',actor);
  return jsonb_build_object('ok',true,'clip_id',c.clip_id,'state',c.state,'duplicate',false);
end $$;

-- 7. File du service. Bail de 15 minutes, cinq tentatives au plus. Une source effacée ou échue
-- n'est jamais prise en charge : son extrait sera refusé au moment de l'effacement.
create function public.bcr_video_claim_v1(p_limit integer default 2) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_limit is null or p_limit not between 1 and 10 then return bcr_app.video_error('invalid_input'); end if;
  with next_clips as (
    select c.clip_id from bcr_app.video_clips c join bcr_app.video_recordings r using(recording_id)
    where c.state='queued' and c.attempts<5
      and (c.process_after is null or c.process_after<=clock_timestamp())
      and r.purged_at is null and r.purge_after>clock_timestamp()
    order by c.process_after nulls first,c.clip_id limit p_limit for update of c skip locked
  ), claimed as (
    update bcr_app.video_clips c set attempts=c.attempts+1,process_after=clock_timestamp()+interval '15 minutes'
    from next_clips n where c.clip_id=n.clip_id
    returning c.clip_id,c.recording_id,c.start_ms,c.end_ms,c.attempts
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',c.clip_id,'recording',c.recording_id,
      'file',bcr_app.recording_file(r),'duration_ms',r.duration_ms,'start_ms',c.start_ms,'end_ms',c.end_ms,
      'attempt',c.attempts,'clip',bcr_app.clip_key(c.clip_id),'poster',bcr_app.poster_key(c.clip_id),
      'max_clip_bytes',l.clip_bytes,'max_poster_bytes',l.poster_bytes)
    order by c.clip_id),'[]') into result
  from claimed c join bcr_app.video_recordings r using(recording_id) cross join bcr_app.video_limits l;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Échec passager : nouvel essai après 2, 4, 8 puis 16 minutes.
create function public.bcr_video_fail_v1(p_clip uuid,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare c bcr_app.video_clips;
begin
  if p_clip is null or p_code is null or p_code not in
    ('source_unavailable','storage_unavailable','watermark_unavailable','processing_error')
    then return bcr_app.video_error('invalid_input'); end if;
  update bcr_app.video_clips set process_error=p_code,
    process_after=clock_timestamp()+make_interval(mins=>(2^attempts)::int)
    where clip_id=p_clip and state='queued' returning * into c;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  raise log '%',jsonb_build_object('event','bcr.video.clip','ok',false,'code',p_code,'attempt',c.attempts);
  return jsonb_build_object('ok',true,'attempts',c.attempts,'gave_up',c.attempts>=5);
end $$;

-- Refus définitif. Le service retire d'abord les fichiers déposés, ce qui est vérifié ici.
create function public.bcr_video_reject_v1(p_clip uuid,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if p_clip is null or p_code is null or p_code not in
    ('source_missing','source_unreadable','source_mismatch','source_too_small','clip_out_of_range','output_too_large')
    then return bcr_app.video_error('invalid_input'); end if;
  perform from bcr_app.video_clips where clip_id=p_clip and state='queued' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if bcr_app.object_info('bcr-clips',bcr_app.clip_key(p_clip)) is not null
    or bcr_app.object_info('bcr-clips',bcr_app.poster_key(p_clip)) is not null
    then return bcr_app.video_error('cleanup_pending'); end if;
  update bcr_app.video_clips set state='rejected',reject_code=p_code,process_after=null where clip_id=p_clip;
  raise log '%',jsonb_build_object('event','bcr.video.clip.rejected','code',p_code);
  return jsonb_build_object('ok',true,'state','rejected');
end $$;

-- Les deux fichiers doivent être présents, du bon type et sous les plafonds. Rien n'est publié.
create function public.bcr_video_ready_v1(p_clip uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare limits bcr_app.video_limits; clip jsonb; poster jsonb;
begin
  select * into strict limits from bcr_app.video_limits where singleton;
  perform from bcr_app.video_clips where clip_id=p_clip and state='queued' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  clip:=bcr_app.object_info('bcr-clips',bcr_app.clip_key(p_clip));
  poster:=bcr_app.object_info('bcr-clips',bcr_app.poster_key(p_clip));
  if clip is null or poster is null
    or not coalesce(clip->>'mime'='video/mp4' and poster->>'mime'='image/webp',false)
    or not coalesce((clip->>'bytes')::bigint between 1 and limits.clip_bytes
      and (poster->>'bytes')::bigint between 1 and limits.poster_bytes,false)
    then return bcr_app.video_error('invalid_input'); end if;
  update bcr_app.video_clips set state='ready',ready_at=clock_timestamp(),process_after=null,process_error=null,
    clip_bytes=(clip->>'bytes')::int,poster_bytes=(poster->>'bytes')::int where clip_id=p_clip;
  raise log '%',jsonb_build_object('event','bcr.video.clip.ready');
  return jsonb_build_object('ok',true,'state','ready');
end $$;

-- 8. Effacement des sources. Échue, ou fermée sans extrait encore réalisable.
create function public.bcr_video_sources_due_v1(p_limit integer default 20) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_limit is null or p_limit not between 1 and 100 then return bcr_app.video_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',r.recording_id,'file',bcr_app.recording_file(r))
      order by r.purge_after,r.recording_id),'[]') into result from (
    select * from bcr_app.video_recordings r
    where r.purged_at is null and (r.purge_after<=clock_timestamp() or (r.closed_at is not null and not exists(
      select from bcr_app.video_clips c where c.recording_id=r.recording_id and c.state='queued' and c.attempts<5)))
    order by r.purge_after,r.recording_id limit p_limit) r;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Le service confirme l'effacement local. Les extraits encore en file sont refusés (source_expired).
create function public.bcr_video_source_purged_v1(p_recording uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare expired integer;
begin
  update bcr_app.video_recordings set purged_at=clock_timestamp(),closed_at=coalesce(closed_at,clock_timestamp())
    where recording_id=p_recording and purged_at is null;
  if not found then return bcr_app.video_error('recording_unavailable'); end if;
  -- Aucun fichier d'extrait ne peut exister pour une tâche jamais terminée : ready les aurait attestés.
  -- Un dépôt partiel reste possible : la suppression administrative le retire.
  update bcr_app.video_clips set state='rejected',reject_code='source_expired',process_after=null
    where recording_id=p_recording and state='queued';
  get diagnostics expired=row_count;
  raise log '%',jsonb_build_object('event','bcr.video.source.purged','expired_clips',expired);
  return jsonb_build_object('ok',true,'expired_clips',expired);
end $$;

-- 9. Lecture administrateur. Aucun extrait n'est lisible par les autres comptes ni par les invités.
create function public.bcr_admin_video_recordings_v1(p_limit integer default 20,p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.video_error('invalid_input'); end if;
  select coalesce(jsonb_agg(x order by (x->>'created_at') desc,x->>'recording_id'),'[]') into result from (
    select jsonb_build_object('recording_id',r.recording_id,'event',jsonb_build_object('id',e.event_id,'title',e.title),
      'day',r.match_day,'match',r.match_ref,'court',r.court,'file',bcr_app.recording_file(r),'duration_ms',r.duration_ms,
      'origin',r.origin,'created_at',r.created_at,'purge_after',r.purge_after,
      'state',case when r.purged_at is not null then 'purged' when r.closed_at is not null then 'closed' else 'open' end,
      'clips',(select jsonb_build_object('queued',count(*) filter(where c.state='queued' and c.attempts<5),
          'failed',count(*) filter(where c.state='queued' and c.attempts>=5),
          'ready',count(*) filter(where c.state='ready'),'rejected',count(*) filter(where c.state='rejected'))
        from bcr_app.video_clips c where c.recording_id=r.recording_id)) x
    from bcr_app.video_recordings r join bcr_app.events e using(event_id)
    order by r.created_at desc,r.recording_id limit p_limit offset p_offset) y;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_admin_video_clips_v1(p_recording uuid default null,p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.video_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('clip_id',c.clip_id,'recording_id',c.recording_id,
      'start_ms',c.start_ms,'end_ms',c.end_ms,'origin',c.origin,'state',c.state,'created_at',c.created_at,
      'ready_at',c.ready_at,'attempts',c.attempts,'processing_failed',c.state='queued' and c.attempts>=5,
      'last_error',c.process_error,
      'rejected',case when c.reject_code is not null then bcr_app.video_error(c.reject_code)-'ok' end,
      'bytes',c.clip_bytes,'visible',false) order by c.created_at desc,c.clip_id),'[]') into result
  from (select * from bcr_app.video_clips c where c.state<>'deleting' and (p_recording is null or c.recording_id=p_recording)
    order by c.created_at desc,c.clip_id limit p_limit offset p_offset) c;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Aperçu par l'administrateur seul. Le service média signe le chemin renvoyé.
create function public.bcr_video_clip_access_v1(p_clip uuid,p_part text default 'clip') returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  if p_clip is null or p_part is null or p_part not in ('clip','poster') then return bcr_app.video_error('invalid_input'); end if;
  perform from bcr_app.video_clips where clip_id=p_clip and state='ready';
  if not found then return bcr_app.auth_error('role_denied'); end if;
  return jsonb_build_object('ok',true,'bucket','bcr-clips',
    'path',case when p_part='clip' then bcr_app.clip_key(p_clip) else bcr_app.poster_key(p_clip) end,
    'ttl',(select signed_seconds from bcr_app.video_limits where singleton));
end $$;

-- 10. Suppression définitive par l'administrateur, après confirmation. Le service retire les fichiers
-- puis efface la ligne. Une reprise ne demande aucune nouvelle autorisation.
create function public.bcr_admin_video_clip_delete_v1(p_clip uuid,p_confirm boolean default false) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  if p_clip is null or p_confirm is null then return bcr_app.video_error('invalid_input'); end if;
  perform from bcr_app.video_clips where clip_id=p_clip and state<>'deleting' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if not p_confirm then return bcr_app.video_error('confirm_deletion'); end if;
  update bcr_app.video_clips set state='deleting',process_after=null where clip_id=p_clip;
  raise log '%',jsonb_build_object('event','bcr.video.clip.deleting');
  return jsonb_build_object('ok',true,'state','deleting');
end $$;

create function public.bcr_video_cleanup_v1(p_limit integer default 20) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_limit is null or p_limit not between 1 and 100 then return bcr_app.video_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',clip_id,'clip',bcr_app.clip_key(clip_id),
      'poster',bcr_app.poster_key(clip_id)) order by clip_id),'[]') into result
  from (select clip_id from bcr_app.video_clips where state='deleting' order by clip_id limit p_limit) c;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_video_clip_purge_v1(p_clip uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  perform from bcr_app.video_clips where clip_id=p_clip and state='deleting' for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if bcr_app.object_info('bcr-clips',bcr_app.clip_key(p_clip)) is not null
    or bcr_app.object_info('bcr-clips',bcr_app.poster_key(p_clip)) is not null
    then return bcr_app.video_error('cleanup_pending'); end if;
  delete from bcr_app.video_clips where clip_id=p_clip;
  raise log '%',jsonb_build_object('event','bcr.video.clip.deleted');
  return jsonb_build_object('ok',true,'state','deleted');
end $$;

revoke all on function bcr_app.clip_key(uuid),bcr_app.poster_key(uuid),
  bcr_app.recording_file(bcr_app.video_recordings),bcr_app.video_actor(),bcr_app.video_error(text),
  public.bcr_video_recording_v1(uuid,text,integer,date,text,text),
  public.bcr_video_recording_close_v1(uuid),
  public.bcr_video_clip_v1(uuid,integer,integer),
  public.bcr_video_claim_v1(integer),
  public.bcr_video_fail_v1(uuid,text),
  public.bcr_video_reject_v1(uuid,text),
  public.bcr_video_ready_v1(uuid),
  public.bcr_video_sources_due_v1(integer),
  public.bcr_video_source_purged_v1(uuid),
  public.bcr_admin_video_recordings_v1(integer,integer),
  public.bcr_admin_video_clips_v1(uuid,integer,integer),
  public.bcr_video_clip_access_v1(uuid,text),
  public.bcr_admin_video_clip_delete_v1(uuid,boolean),
  public.bcr_video_cleanup_v1(integer),
  public.bcr_video_clip_purge_v1(uuid) from public,anon,authenticated,service_role;
-- Déclaration, fermeture et demande : administrateur (session) ou système (clé de service).
grant execute on function public.bcr_video_recording_v1(uuid,text,integer,date,text,text),
  public.bcr_video_recording_close_v1(uuid),
  public.bcr_video_clip_v1(uuid,integer,integer) to authenticated,service_role;
grant execute on function public.bcr_admin_video_recordings_v1(integer,integer),
  public.bcr_admin_video_clips_v1(uuid,integer,integer),
  public.bcr_video_clip_access_v1(uuid,text),
  public.bcr_admin_video_clip_delete_v1(uuid,boolean) to authenticated;
grant execute on function public.bcr_video_claim_v1(integer),
  public.bcr_video_fail_v1(uuid,text),
  public.bcr_video_reject_v1(uuid,text),
  public.bcr_video_ready_v1(uuid),
  public.bcr_video_sources_due_v1(integer),
  public.bcr_video_source_purged_v1(uuid),
  public.bcr_video_cleanup_v1(integer),
  public.bcr_video_clip_purge_v1(uuid) to service_role;
