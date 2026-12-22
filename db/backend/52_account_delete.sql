-- 52 • Suppression du compte par son titulaire (règle Apple 5.1.1(v)). Une transaction après 51 et le site BCR Photos.
--  1. public.bcr_account_delete_v1() efface tout de suite le compte de connexion de l'appelant et ses données :
--     courriel, sessions, rôles, réglages, favoris, « À propos », photo de profil, notifications, jetons, fiches amateurs.
--  2. La fiche sportive publique reste. Elle n'est jamais libérée pour le premier venu (docs/etape-02-auth.md) :
--     bcr_app.released_profiles la réserve à un examen par l'administrateur, sans garder d'identité.
--  3. Ventes : les commandes payées restent (comptabilité, remboursements). Une photo déjà vendue quitte le public
--     et la vente, son original reste téléchargeable par ses acheteurs. Les autres photos sont effacées.
--  4. Une ligne bcr_app.users anonyme ne subsiste que si une vente, un contrat signé ou une décision
--     d'administrateur en dépend. Elle ne mène plus à aucun compte ni courriel.
--  5. Fichiers et abonnement mensuel Stripe : file bcr_app.cleanup_tasks, vidée par la fonction Edge
--     bcr-account-cleanup (l'API Storage et Stripe ne s'appellent pas en SQL). File vide : aucun appel.
do $$ begin
  if to_regprocedure('public.bcr_media_attribute_each_v1(jsonb,uuid)') is null or to_regclass('bcr_photo_web.plans') is null
    or to_regclass('bcr_app.web_handoffs') is null
  then raise exception '52 exige 51, bcr_web_photos et bcr_web_handoff' using errcode='55000'; end if;
  if to_regclass('cron.job') is null
    or to_regprocedure('extensions.http_post(character varying,character varying,character varying)') is null
  then raise exception 'pg_cron et http requis' using errcode='55000'; end if;
  if to_regclass('bcr_app.cleanup_tasks') is not null then raise exception '52 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Lien vers la connexion. auth_id vaut user_id tant que le compte existe : la protection « restrict » de 06
--    demeure (aucun compte effacé depuis le tableau de bord sans passer par ici), mais une trace anonyme est possible.
alter table bcr_app.users add column deleted_at timestamptz;
alter table bcr_app.users
  add column auth_id uuid generated always as (case when deleted_at is null then user_id end) stored,
  add constraint users_auth_id_fkey foreign key (auth_id) references auth.users(id) on delete restrict;
create unique index users_auth_id on bcr_app.users(auth_id);
alter table bcr_app.users drop constraint users_user_id_fkey;

-- 2. Fiches rendues par une suppression de compte. Aucun compte, courriel ni empreinte.
create table bcr_app.released_profiles (
  id_bcr text primary key references bcr_actif.registre,
  released_at timestamptz not null default clock_timestamp()
);

-- 3. Photo gardée pour ses seuls acheteurs.
alter table bcr_app.media_files add column archived_at timestamptz,
  add constraint media_archive check(archived_at is null or published_at is null);
create index media_archived on bcr_app.media_files(archived_at) where archived_at is not null;
create index photo_orders_by_media on bcr_app.photo_orders(media_id);

-- 4. File de nettoyage. next_at sert de bail et de délai avant reprise. Une ligne disparaît une fois la tâche faite.
create table bcr_app.cleanup_tasks (
  task_id bigint generated always as identity primary key,
  kind text not null check(kind in ('file','subscription')),
  bucket text not null default '' check(bucket in ('','bcr-avatars','bcr-originals','bcr-previews')),
  target text not null check(length(target) between 1 and 300),
  created_at timestamptz not null default clock_timestamp(),
  next_at timestamptz not null default clock_timestamp(),
  attempts integer not null default 0,
  unique(kind,bucket,target),
  check((kind='file')=(bucket<>'')),
  check(kind<>'subscription' or target ~ '^cs_(test|live)_[A-Za-z0-9]+$')
);
create index cleanup_due on bcr_app.cleanup_tasks(next_at,task_id);
create table bcr_app.cleanup_settings (
  id boolean primary key default true check(id),
  enabled boolean not null default true,
  service_url text not null check(service_url ~ '^https://[a-z0-9.-]+$'),
  last_wake_at timestamptz,
  last_status text check(last_status is null or last_status ~ '^(http_[0-9]{3}|network_error)$')
);
-- Adresse du projet Supabase (staging). En production : https://lzqcugneykyvfzttbjdm.supabase.co.
insert into bcr_app.cleanup_settings(service_url) values('https://tfhofsevbgrdeypryuqk.supabase.co');

alter table bcr_app.released_profiles enable row level security;
alter table bcr_app.cleanup_tasks enable row level security;
alter table bcr_app.cleanup_settings enable row level security;
revoke all on bcr_app.released_profiles,bcr_app.cleanup_tasks,bcr_app.cleanup_settings
  from public,anon,authenticated,service_role;

create function bcr_app.cleanup_file(p_bucket text,p_path text) returns void
language sql set search_path=pg_catalog as $$
  insert into bcr_app.cleanup_tasks(kind,bucket,target) values('file',p_bucket,p_path)
    on conflict(kind,bucket,target) do update set created_at=clock_timestamp(),next_at=clock_timestamp(),attempts=0
$$;

-- Une commande compte si de l'argent a circulé, ou si sa caisse Stripe peut encore être payée (marge de 7 jours).
create function bcr_app.order_kept(o bcr_app.photo_orders) returns boolean
language sql stable set search_path=pg_catalog as $$
  select o.payment_intent is not null or o.status='paid' or o.created_at>statement_timestamp()-interval '7 days'
$$;

-- Efface des photos et met leurs fichiers en file. Refusé par clé étrangère si une commande à garder existe.
create function bcr_app.media_erase(p_media uuid[]) returns void
language plpgsql set search_path=pg_catalog as $$
begin
  perform bcr_app.cleanup_file('bcr-originals',bcr_app.original_key(media_id)),
      bcr_app.cleanup_file('bcr-previews',bcr_app.preview_key(media_id,use_case)),
      bcr_app.cleanup_file('bcr-previews',bcr_app.thumb_key(media_id))
    from bcr_app.media_files where media_id=any(p_media);
  delete from bcr_app.photo_orders o where media_id=any(p_media) and not bcr_app.order_kept(o);
  delete from bcr_app.photo_prices where media_id=any(p_media);
  delete from bcr_app.media_players where media_id=any(p_media);
  delete from bcr_app.media_files where media_id=any(p_media);
  delete from bcr_app.media where media_id=any(p_media);
end $$;

-- 5. Suppression. Tout ou rien : une erreur annule l'ensemble et le compte reste intact.
create function public.bcr_account_delete_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); kept uuid[]; erased uuid[]; amateur text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  -- Deux appels simultanés : le second attend, puis constate que le compte n'existe plus.
  perform from auth.users where id=account for update;
  if not found then return bcr_app.auth_error('session_required'); end if;
  -- BCR doit garder un administrateur. Verrou commun : deux administrateurs ne partent pas ensemble.
  if exists(select from bcr_app.user_roles where user_id=account and role='admin') then
    perform pg_advisory_xact_lock(hashtextextended('bcr-last-admin',0));
    if not exists(select from bcr_app.user_roles where role='admin' and user_id<>account) then
      return jsonb_build_object('ok',false,'code','last_admin','message',jsonb_build_object(
        'fr','Tu es le seul administrateur de BCR. Nomme un autre administrateur avant de supprimer ton compte.',
        'en','You are the only BCR administrator. Appoint another one before deleting your account.'));
    end if;
  end if;

  -- Photo de profil et tout fichier déposé par ce compte. Les originaux vendus sont retirés de la file plus bas.
  perform bcr_app.cleanup_file('bcr-avatars',id_bcr||'/avatar.jpg') from bcr_app.profile_avatars where user_id=account;
  perform bcr_app.cleanup_file(bucket_id,name) from storage.objects
    where owner_id=account::text and bucket_id in ('bcr-avatars','bcr-originals','bcr-previews');
  delete from bcr_app.profile_avatars where user_id=account;

  -- Photos déposées : gardées pour leurs acheteurs, sinon effacées.
  select coalesce(array_agg(media_id) filter(where sold),'{}'),coalesce(array_agg(media_id) filter(where not sold),'{}')
    into kept,erased from (select m.media_id,exists(select from bcr_app.photo_orders o
      where o.media_id=m.media_id and bcr_app.order_kept(o)) sold from bcr_app.media m where m.author_id=account) x;
  delete from bcr_app.photo_sessions where author_id=account;
  delete from bcr_app.media_hashes where author_id=account;
  delete from bcr_app.photo_prices where media_id=any(kept);
  perform bcr_app.media_erase(erased);
  update bcr_app.media_files set archived_at=clock_timestamp(),published_at=null,publish_requested_at=null,credit_name=null
    where media_id=any(kept);
  perform bcr_app.cleanup_file('bcr-previews',bcr_app.preview_key(media_id,use_case)),
      bcr_app.cleanup_file('bcr-previews',bcr_app.thumb_key(media_id))
    from bcr_app.media_files where media_id=any(kept);
  delete from bcr_app.cleanup_tasks t using unnest(kept) k(id)
    where t.kind='file' and t.bucket='bcr-originals' and t.target=bcr_app.original_key(k.id);
  delete from bcr_app.photographer_credits where user_id=account;

  -- Argent : l'abonnement mensuel est arrêté chez Stripe par la file. Le compte Stripe du photographe lui appartient,
  -- BCR oublie seulement le lien. Les commandes payées restent, sans rien qui mène à la personne.
  insert into bcr_app.cleanup_tasks(kind,target) select 'subscription',checkout from bcr_photo_web.plans
    where photographer=account on conflict do nothing;
  delete from bcr_photo_web.plans where photographer=account;
  delete from bcr_app.stripe_accounts where user_id=account;
  delete from bcr_app.photo_orders o where buyer_id=account and not bcr_app.order_kept(o);

  -- Fiche de compétition : lien effacé, fiche réservée à un examen.
  insert into bcr_app.released_profiles(id_bcr) select distinct id_bcr from bcr_app.player_claims
    where user_id=account and status in ('linked','approved','withdrawn','revoked') on conflict do nothing;
  delete from bcr_app.profile_details where author_id=account;
  delete from bcr_app.profile_reviews r using bcr_app.player_claims c where c.claim_id=r.claim_id and c.user_id=account;
  delete from bcr_app.player_claims where user_id=account;
  delete from bcr_app.guardians where user_id=account;
  delete from bcr_app.identity_verifications where user_id=account;
  -- Fiche amateur : créée par la personne avec son nom, donc anonymisée et masquée.
  delete from bcr_app.amateur_profiles where user_id=account returning id_bcr into amateur;
  if amateur is not null then
    update bcr_actif.registre set nom='Compte supprimé',cle_interne='amateur|'||gen_random_uuid() where id_bcr=amateur;
    insert into bcr_app.player_settings(id_bcr,is_public) values(amateur,false)
      on conflict(id_bcr) do update set is_public=false;
  end if;

  -- Demande de retrait en attente : la photo reste traitée par l'administrateur, sans le texte de la personne.
  delete from bcr_app.media_takedowns where requester_id=account and status<>'pending';
  update bcr_app.media_takedowns set note=null where requester_id=account;

  delete from bcr_app.favorites where user_id=account;
  delete from bcr_app.favorite_requests where user_id=account;
  delete from bcr_app.event_plans where user_id=account;
  delete from bcr_app.match_reports where user_id=account;
  delete from bcr_app.claim_failures where user_id=account;
  delete from bcr_app.account_suspensions where user_id=account;
  delete from bcr_app.profile_limits where user_id=account;
  delete from bcr_app.analyst_accounts where user_id=account;
  delete from bcr_app.notification_deliveries where user_id=account;
  delete from bcr_app.notifications where user_id=account;
  delete from bcr_app.notification_keys where user_id=account;
  delete from bcr_app.notification_devices where user_id=account;
  delete from bcr_app.notification_prefs where user_id=account;
  delete from bcr_app.notification_settings where user_id=account;
  delete from bcr_app.activity_days where not guest and actor=bcr_app.usage_actor(account,false);
  delete from bcr_app.club_coaches where user_id=account;
  delete from bcr_app.account_settings where user_id=account;
  delete from bcr_app.user_roles where user_id=account;

  -- Ligne anonyme seulement si quelque chose en dépend encore.
  update bcr_app.users set deleted_at=clock_timestamp() where user_id=account;
  if not exists(select from bcr_app.media_takedowns where requester_id=account) then
    begin
      delete from bcr_app.users where user_id=account;
    exception when foreign_key_violation or restrict_violation then null; end;
  end if;

  -- Connexion : sessions, identités, 2FA et jetons partent en cascade ; le reste n'a pas de clé étrangère.
  delete from auth.flow_state where user_id=account;
  delete from auth.refresh_tokens where user_id=account::text;
  delete from auth.audit_log_entries where payload->>'actor_id'=account::text;
  delete from auth.users where id=account;
  raise log '%',jsonb_build_object('event','bcr.account.deleted');
  return jsonb_build_object('ok',true);
end $$;

-- 6. File : réservée au rôle serveur de la fonction Edge.
create function public.bcr_account_cleanup_claim_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  -- Un fichier redéposé depuis au même endroit (nouvelle photo de profil) n'est plus à effacer.
  delete from bcr_app.cleanup_tasks t using storage.objects o
    where t.kind='file' and t.next_at<=clock_timestamp() and o.bucket_id=t.bucket and o.name=t.target
      and greatest(o.created_at,o.updated_at)>t.created_at;
  with due as (
    select task_id from bcr_app.cleanup_tasks where next_at<=clock_timestamp()
      order by next_at,task_id limit 100 for update skip locked
  ), taken as (
    -- Prochaine reprise si la tâche échoue : 5 min, 10 min, 20 min… un jour au plus. Jamais abandonnée.
    update bcr_app.cleanup_tasks t set attempts=t.attempts+1,
      next_at=clock_timestamp()+least(interval '5 minutes'*power(2,least(t.attempts,10)),interval '1 day')
    from due where t.task_id=due.task_id returning t.task_id,t.kind,t.bucket,t.target
  ) select coalesce(jsonb_agg(jsonb_build_object('id',task_id,'kind',kind,'bucket',bucket,'target',target)
      order by task_id),'[]') into result from taken;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_account_cleanup_done_v1(p_ids bigint[]) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare n integer;
begin
  if p_ids is null or cardinality(p_ids)>100 then return bcr_app.auth_error('invalid_input'); end if;
  -- Un fichier encore présent garde sa tâche, quoi qu'en dise l'appelant.
  delete from bcr_app.cleanup_tasks t where task_id=any(p_ids) and (kind<>'file'
    or not exists(select from storage.objects o where o.bucket_id=t.bucket and o.name=t.target));
  get diagnostics n=row_count;
  return jsonb_build_object('ok',true,'done',n);
end $$;

-- Réveil par pg_cron. Une photo archivée dont aucune vente n'a abouti est effacée ici.
create function bcr_app.cleanup_wake() returns text
language plpgsql security definer set search_path=pg_catalog as $$
declare s bcr_app.cleanup_settings; r extensions.http_response; code text; stale uuid[];
begin
  select array_agg(media_id) into stale from (select f.media_id from bcr_app.media_files f
    where f.archived_at is not null and not exists(select from bcr_app.photo_orders o
      where o.media_id=f.media_id and bcr_app.order_kept(o)) limit 50) x;
  if stale is not null then perform bcr_app.media_erase(stale); end if;
  select * into s from bcr_app.cleanup_settings where id;
  if not found or not s.enabled then return 'disabled'; end if;
  if not exists(select from bcr_app.cleanup_tasks where next_at<=clock_timestamp()) then return 'idle'; end if;
  begin
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','50');
    r:=extensions.http_post(s.service_url||'/functions/v1/bcr-account-cleanup','','application/json');
    code:='http_'||r.status;
  exception when others then
    code:='network_error';
  end;
  update bcr_app.cleanup_settings set last_wake_at=clock_timestamp(),last_status=code where id;
  return code;
end $$;

-- 7. Fonctions existantes : remplacements exacts, chacun attendu un nombre précis de fois.
do $$
declare item record; body text;
begin
  for item in select * from (values
    ('public.bcr_claim_profile_v1(text,text)',
     'where id_bcr=target and status in (''withdrawn'',''revoked''))',
     'where id_bcr=target and status in (''withdrawn'',''revoked''))'||chr(10)
       ||'      or exists(select from bcr_app.released_profiles where id_bcr=target)'),
    ('public.bcr_photo_download_v1(uuid)',
     '(f.published_at is null or f.published_at>statement_timestamp()',
     '((f.archived_at is null or f.held_at is not null) and (f.published_at is null or f.published_at>statement_timestamp())'),
    ('bcr_app.sale_visible(uuid)',
     'and f.published_at is not null and f.published_at<=statement_timestamp()',
     'and (f.published_at<=statement_timestamp() or (f.archived_at is not null and f.held_at is null))'),
    ('public.bcr_admin_metrics_v1(integer,integer,integer)',
     '(select count(*) from bcr_app.users)','(select count(*) from bcr_app.users where deleted_at is null)')
  ) x(fn,old,new) loop
    body:=pg_get_functiondef(item.fn::regprocedure);
    if (length(body)-length(replace(body,item.old,'')))/length(item.old)<>1
      then raise exception 'Texte inattendu dans %',item.fn using errcode='55000'; end if;
    execute replace(body,item.old,item.new);
  end loop;
end $$;

revoke all on function bcr_app.cleanup_file(text,text),bcr_app.order_kept(bcr_app.photo_orders),
  bcr_app.media_erase(uuid[]),bcr_app.cleanup_wake(),public.bcr_account_delete_v1(),
  public.bcr_account_cleanup_claim_v1(),public.bcr_account_cleanup_done_v1(bigint[])
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_account_delete_v1() to authenticated;
grant execute on function public.bcr_account_cleanup_claim_v1(),public.bcr_account_cleanup_done_v1(bigint[]) to service_role;

-- En production, la tâche s'appelle bcr-account-cleanup.
select cron.schedule('bcr-staging-account-cleanup','* * * * *','select bcr_app.cleanup_wake();');
