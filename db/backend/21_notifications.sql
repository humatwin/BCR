-- 21 • Notifications (étape 14/20). Une transaction après 20.
-- Boîte de réception dans l'app, préférences par catégorie et par canal, appareils iPhone, file d'envoi
-- rejouable. Les envois sont faits par le service Node (`node server.mjs notify`), jamais planifiés ici.
-- Aucun cron, webhook, fournisseur ni coût.
-- Décisions du propriétaire (2026-12-16), plan validé avec les cinq recommandations :
--  1. Seul le titulaire de la fiche concernée reçoit (favoris et abonnements : étape 15).
--  2. Événements : photo publiée où il est identifié, moment fort diffusé (muet jusqu'à l'étape 17),
--     changement de cote après l'actualisation (une notification qui regroupe les disciplines),
--     décision sur un signalement de match ou sur un dossier d'association.
--  3. Push iPhone directement par Apple (APNs), sans Firebase.
--  4. Courriel désactivé par défaut, activable par catégorie, lien de désabonnement ; aucun fournisseur.
--  5. Pas de push entre 22 h et 8 h (heure de Montréal), photos regroupées par heure, textes sans le
--     nom d'une autre personne ni de lieu.
-- Les fonctions déjà publiées ne sont pas remplacées : les événements sont captés par des déclencheurs
-- qui n'empêchent jamais l'action d'origine (une erreur de notification est journalisée puis ignorée).
do $$ begin
  if to_regclass('bcr_app.highlights') is null
  then raise exception 'La migration 20 doit être installée avant 21' using errcode='55000'; end if;
  if to_regclass('bcr_app.notifications') is not null
  then raise exception '21 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Réglages d'exploitation. Une seule ligne, ajustable sans migration.
create table bcr_app.notification_limits (
  singleton boolean primary key default true check(singleton),
  photo_window interval not null default '1 hour' check(photo_window between '0' and '6 hours'),
  quiet_start smallint not null default 22 check(quiet_start between 0 and 23),
  quiet_end smallint not null default 8 check(quiet_end between 0 and 23),
  max_attempts smallint not null default 5 check(max_attempts between 1 and 10),
  retention_days smallint not null default 90 check(retention_days between 7 and 400),
  max_devices smallint not null default 10 check(max_devices between 1 and 50),
  requests_per_minute smallint not null default 60 check(requests_per_minute between 1 and 600)
);
insert into bcr_app.notification_limits default values;

-- 2. Catégories fixes. Le push est actif par défaut, le courriel jamais.
create function bcr_app.notification_category(k text) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select jsonb_build_object('code',t.code,'fr',t.fr,'en',t.en) from (values
    ('photo','Photos de toi','Photos of you'),
    ('highlight','Moments forts','Highlights'),
    ('rating','Cote BCR','BCR rating'),
    ('account','Mon compte et ma fiche','My account and profile')
  ) t(code,fr,en) where t.code=k
$$;

-- Préférences : une ligne seulement quand le titulaire s'écarte du réglage par défaut.
create table bcr_app.notification_prefs (
  user_id uuid not null references bcr_app.users on delete cascade,
  category text not null check(bcr_app.notification_category(category) is not null),
  push boolean not null,
  email boolean not null,
  updated_at timestamptz not null default clock_timestamp(),
  primary key(user_id,category)
);
-- Jeton de désabonnement des courriels, aléatoire, créé au premier courriel.
create table bcr_app.notification_settings (
  user_id uuid primary key references bcr_app.users on delete cascade,
  email_token uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default clock_timestamp()
);

-- 3. Appareils iPhone. Le jeton APNs identifie l'appareil : il suit le dernier compte connecté.
create table bcr_app.notification_devices (
  token text primary key check(token ~ '^[0-9a-f]{64,200}$'),
  user_id uuid not null references bcr_app.users on delete cascade,
  environment text not null check(environment in ('sandbox','production')),
  created_at timestamptz not null default clock_timestamp(),
  last_seen_at timestamptz not null default clock_timestamp(),
  disabled_at timestamptz,
  disabled_reason text check(disabled_reason in ('signed_out','replaced','invalid','limit')),
  check((disabled_at is null)=(disabled_reason is null))
);
create index notification_devices_active on bcr_app.notification_devices(user_id,last_seen_at desc) where disabled_at is null;

-- 4. Boîte de réception. Le contenu est rendu à la lecture, dans les deux langues, sans nom de tiers.
-- group_until : fin de la fenêtre de regroupement (photos) ; les envois attendent cette heure.
create table bcr_app.notifications (
  notification_id uuid primary key default gen_random_uuid(),
  user_id uuid not null references bcr_app.users on delete cascade,
  category text not null check(bcr_app.notification_category(category) is not null),
  payload jsonb not null check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=4000),
  created_at timestamptz not null default clock_timestamp(),
  group_until timestamptz,
  read_at timestamptz
);
create index notifications_inbox on bcr_app.notifications(user_id,created_at desc,notification_id desc);
create index notifications_unread on bcr_app.notifications(user_id) where read_at is null;
create index notifications_grouping on bcr_app.notifications(user_id,category,group_until) where group_until is not null;
create index notifications_age on bcr_app.notifications(created_at);

-- Un même fait (photo et joueur, moment et joueur, décision) ne notifie qu'une fois, même republié.
create table bcr_app.notification_keys (
  user_id uuid not null references bcr_app.users on delete cascade,
  key text not null check(length(key) between 3 and 200),
  created_at timestamptz not null default clock_timestamp(),
  primary key(user_id,key)
);
create index notification_keys_age on bcr_app.notification_keys(created_at);

-- 5. File d'envoi : un envoi par notification et par canal.
create table bcr_app.notification_deliveries (
  delivery_id bigint generated always as identity primary key,
  notification_id uuid not null references bcr_app.notifications on delete cascade,
  user_id uuid not null references bcr_app.users on delete cascade,
  channel text not null check(channel in ('push','email')),
  state text not null default 'queued' check(state in ('queued','sending','sent','failed','skipped')),
  not_before timestamptz not null,
  attempts smallint not null default 0 check(attempts between 0 and 10),
  claimed_at timestamptz,
  finished_at timestamptz,
  code text check(code ~ '^[a-z][a-z0-9_]{0,39}$'),
  unique(notification_id,channel),
  check((state='sending')=(claimed_at is not null)),
  check((state in ('sent','failed','skipped'))=(finished_at is not null))
);
create index notification_queue on bcr_app.notification_deliveries(channel,not_before,delivery_id) where state='queued';
create index notification_sending on bcr_app.notification_deliveries(claimed_at) where state='sending';
create index notification_deliveries_by_user on bcr_app.notification_deliveries(user_id,state);

-- Dernière cote notifiée par fiche et discipline (entier arrondi, comme à l'affichage).
create table bcr_app.notification_rating_marks (
  id_bcr text not null references bcr_actif.registre,
  pool text not null check(pool in ('singles','doubles','mixed')),
  rating integer not null,
  updated_at timestamptz not null default clock_timestamp(),
  primary key(id_bcr,pool)
);

-- Compteur d'appels propre aux notifications, pour ne pas consommer le quota média ou profil.
create table bcr_app.notification_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  since timestamptz not null, calls integer not null check(calls>0)
);

alter table bcr_app.notification_limits enable row level security;
alter table bcr_app.notification_prefs enable row level security;
alter table bcr_app.notification_settings enable row level security;
alter table bcr_app.notification_devices enable row level security;
alter table bcr_app.notifications enable row level security;
alter table bcr_app.notification_keys enable row level security;
alter table bcr_app.notification_deliveries enable row level security;
alter table bcr_app.notification_rating_marks enable row level security;
alter table bcr_app.notification_requests enable row level security;
revoke all on bcr_app.notification_limits,bcr_app.notification_prefs,bcr_app.notification_settings,
  bcr_app.notification_devices,bcr_app.notifications,bcr_app.notification_keys,bcr_app.notification_deliveries,
  bcr_app.notification_rating_marks,bcr_app.notification_requests from public,anon,authenticated,service_role;

-- 6. Fonctions internes.
create function bcr_app.notify_rate(account uuid) returns boolean
language plpgsql set search_path=pg_catalog as $$
declare cutoff timestamptz:=clock_timestamp()-interval '1 minute';
begin
  insert into bcr_app.notification_requests as r values(account,clock_timestamp(),1)
  on conflict(user_id) do update set
    since=case when r.since<=cutoff then excluded.since else r.since end,
    calls=case when r.since<=cutoff then 1 else r.calls+1 end
  where r.since<=cutoff or r.calls<(select requests_per_minute from bcr_app.notification_limits where singleton);
  return found;
end $$;

create function bcr_app.notification_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('invalid_input','Vérifie les renseignements fournis.','Check the information provided.'),
    ('email_unavailable','Aucun courriel confirmé sur ce compte.','No confirmed email on this account.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Heure d'envoi d'un push hors de la plage de silence (heure de Montréal, comme les mesures de l'étape 4).
create function bcr_app.notify_quiet_after(ts timestamptz) returns timestamptz
language plpgsql stable set search_path=pg_catalog as $$
declare l bcr_app.notification_limits; t timestamp:=ts at time zone 'America/Toronto'; h integer;
begin
  select * into strict l from bcr_app.notification_limits where singleton;
  if l.quiet_start=l.quiet_end then return ts; end if;
  h:=extract(hour from t);
  if (l.quiet_start>l.quiet_end and (h>=l.quiet_start or h<l.quiet_end))
    or (l.quiet_start<l.quiet_end and h>=l.quiet_start and h<l.quiet_end) then
    return (case when h>=l.quiet_end and l.quiet_start>l.quiet_end then t::date+1 else t::date end
      + make_interval(hours=>l.quiet_end)) at time zone 'America/Toronto';
  end if;
  return ts;
end $$;

-- Préférence effective : push actif et courriel inactif par défaut.
create function bcr_app.notification_pref(account uuid,cat text,chan text) returns boolean
language sql stable set search_path=pg_catalog as $$
  select coalesce((select case when chan='push' then p.push else p.email end
    from bcr_app.notification_prefs p where p.user_id=account and p.category=cat),chan='push')
$$;

-- Courriel de connexion confirmé, lu seulement pour l'envoi. Jamais renvoyé à un client.
create function bcr_app.notification_email(account uuid) returns text
language sql stable set search_path=pg_catalog as $$
  select u.email from auth.users u where u.id=account and u.email_confirmed_at is not null
    and nullif(u.email,'') is not null and u.deleted_at is null
$$;

-- Destinataire valable : compte BCR configuré et non suspendu.
create function bcr_app.notification_recipient(account uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select from bcr_app.account_settings where user_id=account and blocked_at is null)
$$;

-- Crée les envois d'une notification selon les préférences du moment.
create function bcr_app.notification_queue(n bcr_app.notifications) returns void
language plpgsql set search_path=pg_catalog as $$
declare due timestamptz:=greatest(coalesce(n.group_until,n.created_at),n.created_at);
begin
  if bcr_app.notification_pref(n.user_id,n.category,'push') then
    insert into bcr_app.notification_deliveries(notification_id,user_id,channel,not_before)
      values(n.notification_id,n.user_id,'push',bcr_app.notify_quiet_after(due)) on conflict do nothing;
  end if;
  if bcr_app.notification_pref(n.user_id,n.category,'email') and bcr_app.notification_email(n.user_id) is not null then
    insert into bcr_app.notification_deliveries(notification_id,user_id,channel,not_before)
      values(n.notification_id,n.user_id,'email',due) on conflict do nothing;
  end if;
end $$;

-- Point d'entrée unique. Renvoie l'identifiant créé, ou null (doublon, destinataire absent ou suspendu).
create function bcr_app.notify(account uuid,cat text,data jsonb,dedup text default null) returns uuid
language plpgsql set search_path=pg_catalog as $$
declare n bcr_app.notifications;
begin
  if account is null or not bcr_app.notification_recipient(account) then return null; end if;
  if dedup is not null then
    insert into bcr_app.notification_keys(user_id,key) values(account,dedup) on conflict do nothing;
    if not found then return null; end if;
  end if;
  insert into bcr_app.notifications(user_id,category,payload) values(account,cat,data) returning * into n;
  perform bcr_app.notification_queue(n);
  raise log '%',jsonb_build_object('event','bcr.notify.created','category',cat);
  return n.notification_id;
end $$;

-- Titulaires d'une fiche : lien de compétition courant ou profil amateur (étape 5).
create function bcr_app.notification_owners(target text) returns setof uuid
language sql stable set search_path=pg_catalog as $$
  select distinct user_id from (select user_id from bcr_app.current_links where id_bcr=target
    union all select user_id from bcr_app.amateur_profiles where id_bcr=target) o where user_id is not null
$$;

-- Photo : une notification par fait (photo, joueur), regroupée dans la fenêtre ouverte du titulaire.
create function bcr_app.notify_photo(target uuid,player text) returns void
language plpgsql set search_path=pg_catalog as $$
declare account uuid; author uuid; n bcr_app.notifications; window_len interval;
begin
  select author_id into author from bcr_app.media where media_id=target;
  select photo_window into strict window_len from bcr_app.notification_limits where singleton;
  for account in select bcr_app.notification_owners(player) loop
    -- Le photographe qui s'identifie lui-même n'est pas notifié.
    continue when account=author or not bcr_app.notification_recipient(account);
    insert into bcr_app.notification_keys(user_id,key) values(account,'photo:'||target||':'||player)
      on conflict do nothing;
    continue when not found;
    select * into n from bcr_app.notifications where user_id=account and category='photo'
      and group_until>clock_timestamp() and read_at is null
      order by group_until desc limit 1 for update;
    if found then
      update bcr_app.notifications set payload=jsonb_build_object(
          'count',(payload->>'count')::int+1,
          'media',case when jsonb_array_length(payload->'media')<20 and not payload->'media' ? target::text
            then payload->'media'||to_jsonb(target::text) else payload->'media' end,
          'players',case when payload->'players' ? player then payload->'players' else payload->'players'||to_jsonb(player) end)
        where notification_id=n.notification_id;
    else
      insert into bcr_app.notifications(user_id,category,payload,group_until)
        values(account,'photo',jsonb_build_object('count',1,'media',jsonb_build_array(target),'players',jsonb_build_array(player)),
          clock_timestamp()+window_len)
        returning * into n;
      perform bcr_app.notification_queue(n);
      raise log '%',jsonb_build_object('event','bcr.notify.created','category','photo');
    end if;
  end loop;
end $$;

-- Moment fort : seulement s'il est diffusable (approuvé, extrait prêt, consentement de l'étape 17).
-- L'étape 17 appellera cette fonction pour chaque moment devenu diffusable par un consentement.
create function bcr_app.notify_highlight(target uuid) returns integer
language plpgsql set search_path=pg_catalog as $$
declare p record; account uuid; made integer:=0;
begin
  if not bcr_app.highlight_visible(target) then return 0; end if;
  for p in select id_bcr from bcr_app.highlight_players where clip_id=target loop
    for account in select bcr_app.notification_owners(p.id_bcr) loop
      if bcr_app.notify(account,'highlight',jsonb_build_object('clip',target,'player',p.id_bcr),
          'highlight:'||target||':'||p.id_bcr) is not null then made:=made+1; end if;
    end loop;
  end loop;
  return made;
end $$;

-- 7. Déclencheurs. Ils ne bloquent jamais l'action d'origine.
create function bcr_app.notify_on_media_publish() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare p text;
begin
  begin
    if new.published_at is not null and old.published_at is null and new.use_case in ('portfolio','player') then
      for p in select id_bcr from bcr_app.media_players where media_id=new.media_id order by id_bcr loop
        perform bcr_app.notify_photo(new.media_id,p);
      end loop;
    end if;
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source','media_publish','state',sqlstate);
  end;
  return null;
end $$;
create trigger notify_media_publish after update of published_at on bcr_app.media_files
  for each row execute function bcr_app.notify_on_media_publish();

create function bcr_app.notify_on_media_tag() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  begin
    if exists(select from bcr_app.media_files where media_id=new.media_id and published_at is not null
        and state='ready' and use_case in ('portfolio','player')) then
      perform bcr_app.notify_photo(new.media_id,new.id_bcr);
    end if;
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source','media_tag','state',sqlstate);
  end;
  return null;
end $$;
create trigger notify_media_tag after insert on bcr_app.media_players
  for each row execute function bcr_app.notify_on_media_tag();

create function bcr_app.notify_on_highlight() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  begin
    perform bcr_app.notify_highlight(new.clip_id);
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source',tg_table_name,'state',sqlstate);
  end;
  return null;
end $$;
create trigger notify_highlight_state after insert or update of state,suspended_at on bcr_app.highlights
  for each row execute function bcr_app.notify_on_highlight();
create trigger notify_highlight_player after insert on bcr_app.highlight_players
  for each row execute function bcr_app.notify_on_highlight();
create trigger notify_highlight_clip after update of state on bcr_app.video_clips
  for each row when (new.state='ready' and old.state is distinct from 'ready')
  execute function bcr_app.notify_on_highlight();

create function bcr_app.notify_on_match_report() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  begin
    if old.status='open' and new.status in ('confirmed','rejected') then
      perform bcr_app.notify(new.user_id,'account',jsonb_build_object('kind','match_report',
        'report_id',new.report_id,'status',new.status,'event',new.tournoi,'day',new.jour,'match',new.rencontre),
        'report:'||new.report_id);
    end if;
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source','match_report','state',sqlstate);
  end;
  return null;
end $$;
create trigger notify_match_report after update of status on bcr_app.match_reports
  for each row execute function bcr_app.notify_on_match_report();

create function bcr_app.notify_on_profile_review() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare c bcr_app.player_claims;
begin
  begin
    select * into c from bcr_app.player_claims where claim_id=new.claim_id;
    perform bcr_app.notify(c.user_id,'account',jsonb_build_object('kind','profile_review',
      'decision',new.decision,'player',c.id_bcr),'review:'||new.review_id);
  exception when others then
    raise log '%',jsonb_build_object('event','bcr.notify.trigger_failed','source','profile_review','state',sqlstate);
  end;
  return null;
end $$;
create trigger notify_profile_review after insert on bcr_app.profile_reviews
  for each row execute function bcr_app.notify_on_profile_review();

-- 8. Textes. Jamais le nom d'une autre personne, d'un tournoi ou d'un lieu (écran verrouillé, mineurs).
create function bcr_app.notification_text(cat text,data jsonb) returns jsonb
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

-- Lien de navigation de l'app, sans donnée de contact.
create function bcr_app.notification_item(n bcr_app.notifications) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',n.notification_id,'category',bcr_app.notification_category(n.category),
    'data',case n.category
      when 'photo' then jsonb_build_object('count',n.payload->'count','media',n.payload->'media','players',n.payload->'players')
      when 'highlight' then jsonb_build_object('clip',n.payload->'clip','player',n.payload->'player')
      when 'rating' then jsonb_build_object('changes',n.payload->'changes')
      else n.payload end,
    'created_at',n.created_at,'read',n.read_at is not null)||bcr_app.notification_text(n.category,n.payload)
$$;

-- Photos encore visibles d'une notification (une photo dépubliée ou un nom retiré ne comptent plus).
create function bcr_app.notification_photo_count(data jsonb) returns integer
language sql stable set search_path=pg_catalog as $$
  select count(distinct f.media_id)::int from bcr_app.media_files f
    join bcr_app.media_players t using(media_id)
  where f.media_id::text in (select jsonb_array_elements_text(data->'media'))
    and t.id_bcr in (select jsonb_array_elements_text(data->'players'))
    and f.state='ready' and f.published_at is not null and f.use_case in ('portfolio','player')
$$;

-- 9. API du compte (session requise).

-- Enregistrer ou retirer l'appareil courant. Le jeton est celui donné par iOS (hexadécimal).
create function public.bcr_notification_device_v1(p_token text,p_environment text default 'production',
  p_enabled boolean default true) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); clean text:=lower(btrim(p_token)); cap integer; n integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.notification_recipient(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if not bcr_app.notify_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if clean is null or clean !~ '^[0-9a-f]{64,200}$' or p_enabled is null
    or p_environment is null or p_environment not in ('sandbox','production')
    then return bcr_app.notification_error('invalid_input'); end if;
  if not p_enabled then
    update bcr_app.notification_devices set disabled_at=clock_timestamp(),disabled_reason='signed_out'
      where token=clean and user_id=account and disabled_at is null;
    return jsonb_build_object('ok',true,'enabled',false);
  end if;
  insert into bcr_app.notification_devices as d(token,user_id,environment) values(clean,account,p_environment)
  on conflict(token) do update set user_id=excluded.user_id,environment=excluded.environment,
    last_seen_at=clock_timestamp(),disabled_at=null,disabled_reason=null,
    created_at=case when d.user_id=excluded.user_id then d.created_at else clock_timestamp() end;
  -- Au-delà du plafond, les appareils les moins récemment vus du compte sont désactivés.
  select max_devices into strict cap from bcr_app.notification_limits where singleton;
  update bcr_app.notification_devices set disabled_at=clock_timestamp(),disabled_reason='limit'
    where token in (select token from bcr_app.notification_devices where user_id=account and disabled_at is null
      order by last_seen_at desc,token offset cap);
  select count(*) into n from bcr_app.notification_devices where user_id=account and disabled_at is null;
  return jsonb_build_object('ok',true,'enabled',true,'devices',n);
end $$;

-- Préférences par catégorie, nombre d'appareils et disponibilité du courriel.
create function public.bcr_notification_settings_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.notification_recipient(account) then return bcr_app.auth_error('onboarding_required'); end if;
  return jsonb_build_object('ok',true,
    'categories',(select jsonb_agg(bcr_app.notification_category(c)||jsonb_build_object(
        'push',bcr_app.notification_pref(account,c,'push'),'email',bcr_app.notification_pref(account,c,'email')) order by o)
      from unnest(array['photo','highlight','rating','account']) with ordinality t(c,o)),
    'devices',(select count(*) from bcr_app.notification_devices where user_id=account and disabled_at is null),
    'email_available',bcr_app.notification_email(account) is not null,
    'quiet_hours',(select jsonb_build_object('start',quiet_start,'end',quiet_end,'time_zone','America/Toronto')
      from bcr_app.notification_limits where singleton));
end $$;

-- Modifier une catégorie. Une valeur nulle garde le réglage actuel. Les envois en attente suivent.
create function public.bcr_notification_settings_set_v1(p_category text,p_push boolean default null,
  p_email boolean default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); push_on boolean; email_on boolean;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.notification_recipient(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if not bcr_app.notify_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_category is null or bcr_app.notification_category(p_category) is null or (p_push is null and p_email is null)
    then return bcr_app.notification_error('invalid_input'); end if;
  if p_email and bcr_app.notification_email(account) is null then return bcr_app.notification_error('email_unavailable'); end if;
  push_on:=coalesce(p_push,bcr_app.notification_pref(account,p_category,'push'));
  email_on:=coalesce(p_email,bcr_app.notification_pref(account,p_category,'email'));
  insert into bcr_app.notification_prefs(user_id,category,push,email) values(account,p_category,push_on,email_on)
  on conflict(user_id,category) do update set push=excluded.push,email=excluded.email,updated_at=clock_timestamp();
  -- Un canal coupé annule ses envois en attente. Un canal rallumé ne vaut que pour les prochains faits.
  update bcr_app.notification_deliveries d set state='skipped',finished_at=clock_timestamp(),code='preference_off'
    from bcr_app.notifications n
    where n.notification_id=d.notification_id and d.user_id=account and n.category=p_category and d.state='queued'
      and ((d.channel='push' and not push_on) or (d.channel='email' and not email_on));
  return jsonb_build_object('ok',true)||bcr_app.notification_category(p_category)||
    jsonb_build_object('push',push_on,'email',email_on);
end $$;

-- Boîte de réception, du plus récent au plus ancien, avec curseur et nombre de non lus.
create function public.bcr_notifications_v1(p_limit integer default 20,p_before timestamptz default null,
  p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); page jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or (p_before is null)<>(p_before_id is null)
    then return bcr_app.notification_error('invalid_input'); end if;
  select coalesce(jsonb_agg(bcr_app.notification_item(s.n) order by (s.n).created_at desc,(s.n).notification_id desc),'[]')
    into page from (select n from bcr_app.notifications n
      where n.user_id=account and (p_before is null or (n.created_at,n.notification_id)<(p_before,p_before_id))
      order by n.created_at desc,n.notification_id desc limit p_limit+1) s;
  return jsonb_build_object('ok',true,
    'unread',(select count(*) from bcr_app.notifications where user_id=account and read_at is null),
    'items',(select coalesce(jsonb_agg(e order by i),'[]') from jsonb_array_elements(page) with ordinality t(e,i) where i<=p_limit),
    'next',case when jsonb_array_length(page)>p_limit then jsonb_build_object(
      'before',page->(p_limit-1)->'created_at','before_id',page->(p_limit-1)->'id') end);
end $$;

-- Marquer comme lues : une liste, ou tout (p_ids absent). Un push pas encore parti n'est plus envoyé.
create function public.bcr_notifications_read_v1(p_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); n integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.notify_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_ids is not null and (cardinality(p_ids) not between 1 and 100 or array_position(p_ids,null) is not null)
    then return bcr_app.notification_error('invalid_input'); end if;
  update bcr_app.notifications set read_at=clock_timestamp(),
    group_until=case when group_until>clock_timestamp() then clock_timestamp() else group_until end
    where user_id=account and read_at is null and (p_ids is null or notification_id=any(p_ids));
  get diagnostics n=row_count;
  return jsonb_build_object('ok',true,'marked',n,
    'unread',(select count(*) from bcr_app.notifications where user_id=account and read_at is null));
end $$;

-- 10. Désabonnement par le lien du courriel, sans session. Réponse identique pour un jeton inconnu.
create function public.bcr_notification_unsubscribe_v1(p_token uuid,p_category text default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid; c text;
begin
  if p_token is null or (p_category is not null and bcr_app.notification_category(p_category) is null)
    then return bcr_app.notification_error('invalid_input'); end if;
  select user_id into account from bcr_app.notification_settings where email_token=p_token;
  if found then
    for c in select x from unnest(array['photo','highlight','rating','account']) x where p_category is null or x=p_category loop
      insert into bcr_app.notification_prefs(user_id,category,push,email)
        values(account,c,bcr_app.notification_pref(account,c,'push'),false)
      on conflict(user_id,category) do update set email=false,updated_at=clock_timestamp();
    end loop;
    update bcr_app.notification_deliveries d set state='skipped',finished_at=clock_timestamp(),code='preference_off'
      from bcr_app.notifications n where n.notification_id=d.notification_id and d.user_id=account
        and d.channel='email' and d.state='queued' and (p_category is null or n.category=p_category);
    raise log '%',jsonb_build_object('event','bcr.notify.unsubscribed','category',coalesce(p_category,'all'));
  end if;
  return jsonb_build_object('ok',true,'unsubscribed',true,'category',p_category);
end $$;

-- 11. Service d'envoi (clé de service uniquement).

-- Réserver un lot d'envois dus. Un envoi bloqué en « sending » depuis 15 minutes est repris.
-- Les envois devenus sans objet sont clos ici (préférence coupée, lu, photo retirée, aucun appareil).
create function public.bcr_notify_claim_v1(p_channels text[] default array['push'],p_limit integer default 50) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare d bcr_app.notification_deliveries; n bcr_app.notifications; why text; items jsonb:='[]'; payload jsonb;
  account_locale text; targets jsonb; photos integer; skipped integer:=0;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then return bcr_app.auth_error('role_denied'); end if;
  if p_channels is null or cardinality(p_channels) not between 1 and 2 or not p_channels<@array['push','email']
    or p_limit is null or p_limit not between 1 and 200 then return bcr_app.notification_error('invalid_input'); end if;
  for d in select * from bcr_app.notification_deliveries
      where channel=any(p_channels) and ((state='queued' and not_before<=clock_timestamp())
        or (state='sending' and claimed_at<clock_timestamp()-interval '15 minutes'))
      order by not_before,delivery_id limit p_limit for update skip locked loop
    select * into strict n from bcr_app.notifications where notification_id=d.notification_id for update;
    why:=null; payload:=n.payload;
    if not bcr_app.notification_recipient(n.user_id) then why:='recipient_unavailable';
    elsif not bcr_app.notification_pref(n.user_id,n.category,d.channel) then why:='preference_off';
    elsif n.read_at is not null then why:='already_read';
    elsif d.attempts>=(select max_attempts from bcr_app.notification_limits where singleton) then why:='attempts_exhausted';
    elsif n.category='photo' then
      photos:=bcr_app.notification_photo_count(n.payload);
      if photos=0 then why:='content_withdrawn'; else payload:=jsonb_set(payload,'{count}',to_jsonb(photos)); end if;
    elsif n.category='highlight' and not bcr_app.highlight_visible((n.payload->>'clip')::uuid) then why:='content_withdrawn';
    end if;
    if why is null and d.channel='push' then
      select coalesce(jsonb_agg(jsonb_build_object('token',token,'environment',environment) order by last_seen_at desc),'[]')
        into targets from bcr_app.notification_devices where user_id=n.user_id and disabled_at is null;
      if jsonb_array_length(targets)=0 then why:='no_device'; end if;
    elsif why is null then
      targets:=to_jsonb(bcr_app.notification_email(n.user_id));
      if targets is null then why:='email_unavailable'; end if;
    end if;
    if why is not null then
      update bcr_app.notification_deliveries set state=case when why='attempts_exhausted' then 'failed' else 'skipped' end,
        claimed_at=null,finished_at=clock_timestamp(),code=why where delivery_id=d.delivery_id;
      skipped:=skipped+1;
      continue;
    end if;
    update bcr_app.notification_deliveries set state='sending',claimed_at=clock_timestamp(),attempts=attempts+1
      where delivery_id=d.delivery_id;
    select locale into account_locale from bcr_app.account_settings where user_id=n.user_id;
    if d.channel='email' then
      insert into bcr_app.notification_settings(user_id) values(n.user_id) on conflict do nothing;
    end if;
    -- Un seul élément par envoi : l'objet est fusionné avant d'être ajouté au tableau.
    items:=items||jsonb_build_array(jsonb_build_object('id',d.delivery_id,'channel',d.channel,'notification_id',n.notification_id,
      'category',n.category,'locale',account_locale,'attempt',d.attempts+1,
      'title',bcr_app.notification_text(n.category,payload)->'title'->>account_locale,
      'body',bcr_app.notification_text(n.category,payload)->'body'->>account_locale,
      'badge',(select count(*) from bcr_app.notifications where user_id=n.user_id and read_at is null))
      ||case when d.channel='push' then jsonb_build_object('devices',targets)
        else jsonb_build_object('email',targets,'unsubscribe_token',
          (select email_token from bcr_app.notification_settings where user_id=n.user_id)) end);
  end loop;
  return jsonb_build_object('ok',true,'items',items,'skipped',skipped);
end $$;

-- Résultat d'un envoi. retry : nouvel essai avec délai croissant (2, 4, 8… minutes), échec au-delà du plafond.
-- p_invalid_tokens : jetons refusés définitivement par Apple, désactivés pour ce compte.
create function public.bcr_notify_result_v1(p_delivery bigint,p_outcome text,p_code text default null,
  p_invalid_tokens text[] default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare d bcr_app.notification_deliveries; final_state text; cap smallint; n integer:=0;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then return bcr_app.auth_error('role_denied'); end if;
  if p_delivery is null or p_outcome is null or p_outcome not in ('sent','retry','failed','skipped')
    or (p_code is not null and p_code !~ '^[a-z][a-z0-9_]{0,39}$')
    or (p_invalid_tokens is not null and (cardinality(p_invalid_tokens)>50
      or exists(select from unnest(p_invalid_tokens) t where t is null or t !~ '^[0-9a-f]{64,200}$')))
    then return bcr_app.notification_error('invalid_input'); end if;
  select * into d from bcr_app.notification_deliveries where delivery_id=p_delivery for update;
  if not found or d.state<>'sending' then return bcr_app.notification_error('invalid_input'); end if;
  if p_invalid_tokens is not null then
    update bcr_app.notification_devices set disabled_at=clock_timestamp(),disabled_reason='invalid'
      where user_id=d.user_id and token=any(p_invalid_tokens) and disabled_at is null;
    get diagnostics n=row_count;
  end if;
  select max_attempts into strict cap from bcr_app.notification_limits where singleton;
  final_state:=case when p_outcome='retry' and d.attempts>=cap then 'failed' when p_outcome='retry' then 'queued' else p_outcome end;
  update bcr_app.notification_deliveries set state=final_state,claimed_at=null,code=p_code,
    finished_at=case when final_state='queued' then null else clock_timestamp() end,
    not_before=case when final_state='queued' then
      case when channel='push' then bcr_app.notify_quiet_after(clock_timestamp()+make_interval(mins=>power(2,d.attempts)::int))
        else clock_timestamp()+make_interval(mins=>power(2,d.attempts)::int) end
      else not_before end
    where delivery_id=p_delivery;
  raise log '%',jsonb_build_object('event','bcr.notify.result','channel',d.channel,'state',final_state,'code',p_code);
  return jsonb_build_object('ok',true,'id',p_delivery,'state',final_state,'devices_disabled',n);
end $$;

-- Changements de cote depuis la dernière notification, à appeler après l'actualisation des statistiques
-- (bcr_stats.refresh_v1). Premier appel : mémorise les cotes sans rien notifier.
-- Une notification par compte, qui regroupe ses fiches et disciplines. Rejouable : un second appel ne trouve rien.
create function public.bcr_notify_ratings_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor text:=bcr_app.video_actor(); seeding boolean; changed integer:=0; made integer:=0; r record;
begin
  if actor is null then return bcr_app.auth_error('role_denied'); end if;
  perform pg_advisory_xact_lock(hashtext('bcr_notify_ratings_v1'));
  seeding:=not exists(select from bcr_app.notification_rating_marks);
  create temporary table rating_changes on commit drop as
    select c.id_bcr,c.pool,m.rating before_value,round(c.rating)::int after_value,c.provisional
    from bcr_app.ratings c left join bcr_app.notification_rating_marks m using(id_bcr,pool)
    where m.rating is distinct from round(c.rating)::int;
  insert into bcr_app.notification_rating_marks(id_bcr,pool,rating)
    select id_bcr,pool,after_value from rating_changes
  on conflict(id_bcr,pool) do update set rating=excluded.rating,updated_at=clock_timestamp();
  get diagnostics changed=row_count;
  if not seeding then
    for r in select o.user_id,jsonb_agg(jsonb_build_object('player',x.id_bcr,'pool',x.pool,'before',x.before_value,
          'after',x.after_value,'provisional',x.provisional)
        order by x.id_bcr,array_position(array['singles','doubles','mixed'],x.pool)) changes
      from rating_changes x cross join lateral bcr_app.notification_owners(x.id_bcr) o(user_id)
      group by o.user_id loop
      if bcr_app.notify(r.user_id,'rating',jsonb_build_object('changes',r.changes)) is not null then made:=made+1; end if;
    end loop;
  end if;
  drop table rating_changes;
  raise log '%',jsonb_build_object('event','bcr.notify.ratings','seeded',seeding,'changed',changed,'notifications',made);
  return jsonb_build_object('ok',true,'seeded',seeding,'changed',changed,'notifications',made);
end $$;

-- Purge : notifications au-delà de la conservation (90 jours), clés de doublon après un an,
-- appareils désactivés depuis 90 jours, compteurs d'appels périmés.
create function public.bcr_notifications_cleanup_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare keep interval; a integer; b integer; c integer;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then return bcr_app.auth_error('role_denied'); end if;
  select make_interval(days=>retention_days) into strict keep from bcr_app.notification_limits where singleton;
  delete from bcr_app.notifications where created_at<clock_timestamp()-keep;
  get diagnostics a=row_count;
  delete from bcr_app.notification_keys where created_at<clock_timestamp()-interval '365 days';
  get diagnostics b=row_count;
  delete from bcr_app.notification_devices where disabled_at<clock_timestamp()-interval '90 days';
  get diagnostics c=row_count;
  delete from bcr_app.notification_requests where since<clock_timestamp()-interval '1 day';
  return jsonb_build_object('ok',true,'notifications',a,'keys',b,'devices',c);
end $$;

-- 12. Suivi pour l'administrateur : volumes par canal et état sur 7 jours, sans contenu ni destinataire.
create function public.bcr_admin_notifications_v1(p_days integer default 7) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 90 then return bcr_app.notification_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'days',p_days,
    'created',(select coalesce(jsonb_object_agg(category,n),'{}') from (select category,count(*) n from bcr_app.notifications
      where created_at>=clock_timestamp()-make_interval(days=>p_days) group by category) x),
    'deliveries',(select coalesce(jsonb_agg(jsonb_build_object('channel',channel,'state',state,'code',code,'count',n)
        order by channel,state,code),'[]')
      from (select d.channel,d.state,d.code,count(*) n from bcr_app.notification_deliveries d
        join bcr_app.notifications x using(notification_id)
        where x.created_at>=clock_timestamp()-make_interval(days=>p_days) group by 1,2,3) y),
    'due',(select count(*) from bcr_app.notification_deliveries where state='queued' and not_before<=clock_timestamp()),
    'devices',(select count(*) from bcr_app.notification_devices where disabled_at is null));
end $$;

revoke all on function bcr_app.notify_rate(uuid),bcr_app.notification_error(text),bcr_app.notification_category(text),
  bcr_app.notify_quiet_after(timestamptz),bcr_app.notification_pref(uuid,text,text),bcr_app.notification_email(uuid),
  bcr_app.notification_recipient(uuid),bcr_app.notification_queue(bcr_app.notifications),
  bcr_app.notify(uuid,text,jsonb,text),bcr_app.notification_owners(text),bcr_app.notify_photo(uuid,text),
  bcr_app.notify_highlight(uuid),bcr_app.notify_on_media_publish(),bcr_app.notify_on_media_tag(),
  bcr_app.notify_on_highlight(),bcr_app.notify_on_match_report(),bcr_app.notify_on_profile_review(),
  bcr_app.notification_text(text,jsonb),bcr_app.notification_item(bcr_app.notifications),
  bcr_app.notification_photo_count(jsonb),
  public.bcr_notification_device_v1(text,text,boolean),
  public.bcr_notification_settings_v1(),
  public.bcr_notification_settings_set_v1(text,boolean,boolean),
  public.bcr_notifications_v1(integer,timestamptz,uuid),
  public.bcr_notifications_read_v1(uuid[]),
  public.bcr_notification_unsubscribe_v1(uuid,text),
  public.bcr_notify_claim_v1(text[],integer),
  public.bcr_notify_result_v1(bigint,text,text,text[]),
  public.bcr_notify_ratings_v1(),
  public.bcr_notifications_cleanup_v1(),
  public.bcr_admin_notifications_v1(integer) from public,anon,authenticated,service_role;
grant execute on function public.bcr_notification_device_v1(text,text,boolean),
  public.bcr_notification_settings_v1(),
  public.bcr_notification_settings_set_v1(text,boolean,boolean),
  public.bcr_notifications_v1(integer,timestamptz,uuid),
  public.bcr_notifications_read_v1(uuid[]),
  public.bcr_admin_notifications_v1(integer) to authenticated;
grant execute on function public.bcr_notification_unsubscribe_v1(uuid,text) to anon,authenticated;
grant execute on function public.bcr_notify_claim_v1(text[],integer),
  public.bcr_notify_result_v1(bigint,text,text,text[]),
  public.bcr_notifications_cleanup_v1() to service_role;
grant execute on function public.bcr_notify_ratings_v1() to authenticated,service_role;
