-- 15 • Fiabilité des résultats officiels et protection contre les abus (étape 9). Une transaction après 14.
-- Aucune donnée sportive n'est modifiée : bcr_actif et bcr_stats sont seulement lus.
do $$ begin
  if to_regclass('bcr_app.match_reports') is null
  then raise exception 'La migration 14 doit être installée avant 15' using errcode='55000'; end if;
  if to_regclass('bcr_app.claim_failures') is not null
  then raise exception '15 est déjà installée' using errcode='55000'; end if;
end $$;

create function bcr_app.safety_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('event_unavailable','Tournoi ou journée introuvable.','Tournament or day not found.'),
    ('claim_locked','Trop de tentatives d''association. Réessaie plus tard ou demande un examen de ta fiche.',
      'Too many linking attempts. Try again later or request a review of your profile.'),
    ('account_unavailable','Compte introuvable ou non modifiable.','Account not found or cannot be changed.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.match_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- 1. État d'un match de tournamentsoftware, déduit de la dernière version observée et de l'instantané publié.
--    validated : publié et la source concorde. correction_pending : la source a changé après validation.
--    pending : reçu, en attente de validation, d'identité ou de la prochaine actualisation des statistiques.
--    no_result : aucun gagnant à la source pour l'instant (jamais présenté comme « en direct »).
--    special : forfait, abandon, annulation ou exempt. unknown : ni publié ni observé.
-- Règle commune. Une version de la source différente de la version validée retire le match de la
-- prochaine actualisation des statistiques (bcr_stats.eligible_v1) : il reste « correction_pending »
-- jusqu'à ce que la collecte l'intègre de nouveau. Jusque-là, l'ancien résultat reste affiché s'il est encore publié.
create function bcr_app.source_status(published boolean,ever_integrated boolean,latest text) returns text
language sql immutable set search_path=pg_catalog as $$
  select case
    when published then case when latest is null or latest in ('intégré','doublon') then 'validated' else 'correction_pending' end
    when latest is null then 'unknown'
    when ever_integrated and latest not in ('intégré','doublon') then 'correction_pending'
    when latest='sans gagnant' then 'no_result'
    when latest='statut spécial' then 'special'
    else 'pending' end
$$;

create function bcr_app.match_source(p_event uuid,p_day date,p_match text) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare latest text; seen timestamptz; published boolean; ever boolean:=false;
begin
  select exists(select from bcr_stats.seats_v1 where tournoi=p_event and jour=p_day and rencontre=p_match) into published;
  if p_match like 'off-%' then
    select etat,recu into latest,seen from bcr_actif.observations
      where tid=p_event and j=p_day and ref=substr(p_match,5) order by recu desc,version desc limit 1;
    select exists(select from bcr_actif.observations where tid=p_event and j=p_day and ref=substr(p_match,5)
      and etat='intégré') into ever;
  end if;
  return jsonb_build_object('status',bcr_app.source_status(published,ever,latest),'observed_at',seen);
end $$;

-- Rencontres d'une journée : clés publiées et références observées, sans nom ni numéro pour les non validées.
create function bcr_app.day_items(p_event uuid,p_day date)
returns table(match text,status text,discipline text,round text,slot text,per_side integer,observed_at timestamptz)
language sql stable set search_path=pg_catalog as $$
  with obs as (
    select distinct on (ref) ref,etat,recu,detail,bool_or(etat='intégré') over (partition by ref) ever
    from bcr_actif.observations where tid=p_event and j=p_day order by ref,recu desc,version desc
  ), pub as (
    select rencontre,min(discipline) discipline,max(jsonb_array_length(roster))/2 per_side
    from bcr_stats.seats_v1 where tournoi=p_event and jour=p_day group by rencontre
  )
  select coalesce(p.rencontre,'off-'||o.ref),
    bcr_app.source_status(p.rencontre is not null,coalesce(o.ever,false),o.etat),
    coalesce(p.discipline,left(o.detail->>'tableau',200)),left(o.detail->>'tour',100),left(o.detail->>'bloc',100),
    coalesce(p.per_side,case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')/2 end),
    o.recu
  from obs o full join pub p on p.rencontre='off-'||o.ref
$$;

-- État de collecte d'une journée, sans le message d'erreur interne.
create function bcr_app.day_collection(p_event uuid,p_day date) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('state',case when lu is null then 'not_read' when etat='ok' then 'ok'
      when erreurs>=5 then 'stopped' else 'error' end,'checked_at',lu)
  from bcr_actif.journees where tid=p_event and j=p_day
$$;

create function bcr_app.event_title(p_event uuid) returns text
language sql stable set search_path=pg_catalog as $$
  select btrim(title) from bcr_sync.tournaments where tid=p_event order by batch desc limit 1
$$;

-- Vue d'ensemble d'un tournoi, ouverte aux invités.
create function public.bcr_event_status_v1(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare title text:=bcr_app.event_title(p_event); stamp timestamptz; days jsonb;
begin
  if p_event is null then return bcr_app.safety_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(jsonb_build_object('day',d,'collection',bcr_app.day_collection(p_event,d),'counts',
      (select jsonb_build_object(
        'validated',count(*) filter(where status='validated'),
        'correction_pending',count(*) filter(where status='correction_pending'),
        'pending',count(*) filter(where status='pending'),
        'no_result',count(*) filter(where status='no_result'),
        'special',count(*) filter(where status='special'))
       from bcr_app.day_items(p_event,d))) order by d),'[]') into days
  from (select j d from bcr_actif.journees where tid=p_event
    union select j from bcr_actif.observations where tid=p_event
    union select jour from bcr_stats.seats_v1 where tournoi=p_event) x;
  if title is null and days='[]'::jsonb then return bcr_app.safety_error('event_unavailable'); end if;
  return jsonb_build_object('ok',true,'snapshot',stamp,'event',jsonb_build_object('id',p_event,'title',title),'days',days);
end $$;

-- Rencontres d'une journée avec leur état, ouvertes aux invités. Seules les validées ont des joueurs (bcr_match_v1).
create function public.bcr_event_day_v1(p_event uuid,p_day date,p_status text default null,
  p_limit integer default 50,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare items jsonb; stamp timestamptz;
begin
  if p_event is null or p_day is null
    or (p_status is not null and p_status not in ('validated','correction_pending','pending','no_result','special'))
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.safety_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(x.item order by x.match),'[]') into items from (
    select i.match,jsonb_build_object('match',i.match,'status',i.status,'discipline',i.discipline,
        'round',i.round,'slot',i.slot,'observed_at',i.observed_at)
      ||(bcr_app.discipline_v1(i.discipline,i.per_side)-'classified_by') item
    from bcr_app.day_items(p_event,p_day) i
    where p_status is null or i.status=p_status
    order by i.match limit p_limit+1 offset p_offset) x;
  if items='[]'::jsonb and p_offset=0 and bcr_app.day_collection(p_event,p_day) is null
    and not exists(select from bcr_app.day_items(p_event,p_day)) then return bcr_app.safety_error('event_unavailable'); end if;
  return jsonb_build_object('ok',true,'snapshot',stamp,
    'event',jsonb_build_object('id',p_event,'title',bcr_app.event_title(p_event)),'day',p_day,
    'collection',bcr_app.day_collection(p_event,p_day),
    'items',case when jsonb_array_length(items)>p_limit then items-p_limit else items end,
    'next_offset',case when jsonb_array_length(items)>p_limit then p_offset+p_limit end);
end $$;

-- 2. Fiche de match : indique si la source a changé depuis la validation. Reste identique sinon (14).
create or replace function public.bcr_match_v1(p_event uuid,p_day date,p_match text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; seats jsonb; head record; title text; round_label text;
begin
  if p_event is null or p_day is null or p_match is null or length(p_match) not between 1 and 200
    then return bcr_app.match_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select s.discipline,s.origine,s.games,s.roster,
      jsonb_array_length(s.roster)/2 per_side,
      bool_or(s.won) filter(where s.side='A') a_won
    into head from bcr_stats.seats_v1 s
    where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match
    group by s.discipline,s.origine,s.games,s.roster;
  if not found then return bcr_app.match_error('match_unavailable'); end if;
  select jsonb_object_agg(side,players) into seats from (
    select case when i<=head.per_side then 'A' else 'B' end side,
      jsonb_agg(case when d.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
        else jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom) end order by i) players
    from jsonb_array_elements_text(head.roster) with ordinality r(id,i)
    left join bcr_app.directory d on d.id_bcr=r.id
    group by 1) x;
  title:=bcr_app.event_title(p_event);
  select m.tour into round_label from bcr_actif.matchs_lies m
    where m.tournoi=p_event and m.jour=p_day and m.rencontre=p_match limit 1;
  return jsonb_build_object('ok',true,'snapshot',stamp,
    'event',jsonb_build_object('id',p_event,'title',title),'day',p_day,'match',p_match,
    'discipline',head.discipline)
    ||bcr_app.discipline_v1(head.discipline,head.per_side)
    ||jsonb_build_object('round',round_label,'source',head.origine,
      'winner',case when head.a_won then 'A' else 'B' end,'games',head.games,'sides',seats,
      'source_status',bcr_app.match_source(p_event,p_day,p_match)->>'status');
end $$;

-- 3. Suivi des corrections : chaque signalement indique l'état de la source et une nouvelle version observée depuis.
create function bcr_app.report_source(r bcr_app.match_reports) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select bcr_app.match_source(r.tournoi,r.jour,r.rencontre)||jsonb_build_object('changed_since_report',
    r.rencontre like 'off-%' and exists(select from bcr_actif.observations o where o.tid=r.tournoi and o.j=r.jour
      and o.ref=substr(r.rencontre,5) and o.recu>r.created_at))
$$;

create or replace function public.bcr_my_match_reports_v1(p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.match_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by created_at desc,report_id),'[]') into result from (
    select r.report_id,r.tournoi as event,r.jour as day,r.rencontre as match,r.id_bcr,r.reason,r.note,r.status,
      r.created_at,r.decided_at,r.decision_note,bcr_app.report_source(r) as source
    from bcr_app.match_reports r where r.user_id=account
    order by r.created_at desc,r.report_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create or replace function public.bcr_admin_match_reports_v1(p_status text default 'open',p_limit int default 25,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_status is null or p_status not in ('open','withdrawn','confirmed','rejected')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by created_at,report_id),'[]') into result from (
    select r.report_id,r.tournoi as event,r.jour as day,r.rencontre as match,r.id_bcr,g.nom as name,
      r.user_id,r.reason,r.note,r.status,r.created_at,r.decided_at,r.decided_by,r.decision_note,
      exists(select from bcr_stats.seats_v1 s where s.player=r.id_bcr and s.tournoi=r.tournoi
        and s.jour=r.jour and s.rencontre=r.rencontre) as still_published,
      bcr_app.report_source(r) as source
    from bcr_app.match_reports r join bcr_actif.registre g using(id_bcr)
    where r.status=p_status order by r.created_at,r.report_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- 4. Association des fiches : échecs comptés par compte, blocage temporaire, alertes à l'administrateur.
--    Au plus 5 échecs par heure glissante et 20 par 24 heures. La demande d'examen manuel reste ouverte.
create table bcr_app.claim_failures (
  failure_id bigint generated always as identity primary key,
  user_id uuid not null references bcr_app.users,
  id_bcr text references bcr_actif.registre on delete set null,
  reason text not null check(reason in ('no_match','held','closed','name_conflict','own_limit')),
  attempted_at timestamptz not null default clock_timestamp()
);
create index claim_failures_by_user on bcr_app.claim_failures(user_id,attempted_at desc);
create index claim_failures_by_player on bcr_app.claim_failures(id_bcr,attempted_at desc) where id_bcr is not null;
alter table bcr_app.claim_failures enable row level security;
revoke all on bcr_app.claim_failures from public,anon,authenticated,service_role;

-- Fin du blocage, ou null. Le 5e échec de l'heure ou le 20e des 24 heures fixe l'échéance.
create function bcr_app.claim_locked_until(account uuid) returns timestamptz
language sql stable set search_path=pg_catalog as $$
  select nullif(greatest(
    coalesce((select attempted_at+interval '1 hour' from bcr_app.claim_failures
      where user_id=account and attempted_at>clock_timestamp()-interval '1 hour'
      order by attempted_at desc offset 4 limit 1),'-infinity'),
    coalesce((select attempted_at+interval '24 hours' from bcr_app.claim_failures
      where user_id=account and attempted_at>clock_timestamp()-interval '24 hours'
      order by attempted_at desc offset 19 limit 1),'-infinity')),'-infinity')
$$;

-- Trace l'échec puis renvoie la réponse habituelle, sans révéler la cause. Purge au-delà de 30 jours.
create function bcr_app.claim_denied(account uuid,target text,why text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
begin
  delete from bcr_app.claim_failures where user_id=account and attempted_at<clock_timestamp()-interval '30 days';
  insert into bcr_app.claim_failures(user_id,id_bcr,reason) values(account,target,why);
  return bcr_app.profile_error('unavailable');
end $$;

create or replace function public.bcr_claim_profile_v1(p_name text,p_member text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.athlete(); code text:=upper(btrim(p_member)); canonical text;
  target text; saved text; state text; denied jsonb:=bcr_app.profile_error('unavailable'); until timestamptz;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if code is null or code !~ '^[A-Z]{2,3}[0-9]{1,12}$' or p_name is null
     or length(btrim(p_name)) not between 2 and 150 or p_name~'[[:cntrl:]<>]' then return denied; end if;
  -- Verrou du compte : le décompte des échecs reste exact sous concurrence. Le blocage vaut aussi pour une bonne réponse.
  perform from bcr_app.users where user_id=account for update;
  until:=bcr_app.claim_locked_until(account);
  if until is not null then
    return bcr_app.safety_error('claim_locked')||jsonb_build_object('retry_after',until);
  end if;
  canonical:=bcr_actif.nom_cle(p_name);
  select r.id_bcr,r.nom into target,saved from bcr_actif.registre r
    where r.cle_interne='member|'||code for update;
  if not found then return bcr_app.claim_denied(account,null,'no_match'); end if;
  if nullif(canonical,'') is null or canonical is distinct from bcr_actif.nom_cle(saved)
    or not exists(select from bcr_app.directory where id_bcr=target)
    then return bcr_app.claim_denied(account,target,'no_match'); end if;
  select status into state from bcr_app.current_links where user_id=account and id_bcr=target;
  if not found then
    -- Une dissociation ne réouvre jamais une course au premier inscrit.
    if exists(select from bcr_app.player_claims where id_bcr=target and status in ('withdrawn','revoked'))
      then return bcr_app.claim_denied(account,target,'closed'); end if;
    if exists(select from bcr_sync.current_abc where member_no=code
          and nullif(btrim(full_name),'') is not null and bcr_actif.nom_cle(full_name)<>canonical)
       or exists(select from bcr_actif.candidats where num=code and bcr_actif.nom_cle(nom)<>canonical)
      then return bcr_app.claim_denied(account,target,'name_conflict'); end if;
    begin
      insert into bcr_app.player_claims(user_id,id_bcr,status) values(account,target,'linked');
      update bcr_app.player_claims set status='rejected' where user_id=account and id_bcr=target and status='pending';
      state:='linked';
    exception when unique_violation then
      -- Fiche détenue par un autre compte, avec nom et numéro exacts : usurpation ou contestation à examiner.
      -- Sinon le compte détient déjà une fiche ou son courriel en couvre une autre (own_limit).
      return bcr_app.claim_denied(account,target,case when exists(select from bcr_app.player_claims
        where id_bcr=target and status in ('linked','approved') and user_id<>account) then 'held' else 'own_limit' end);
    end;
    raise log '%',jsonb_build_object('event','bcr.profile.linked');
  end if;
  return jsonb_build_object('ok',true,'id_bcr',target,'status',state);
end $$;

-- Alertes : fiches visées par plusieurs comptes ou déjà détenues, et comptes actuellement bloqués.
create function public.bcr_admin_claim_alerts_v1(p_days integer default 7,p_limit integer default 25,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare since timestamptz; fiches jsonb; locked jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.safety_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 30 or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000 then return bcr_app.safety_error('invalid_input'); end if;
  since:=clock_timestamp()-make_interval(days=>p_days);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.accounts desc,x.last_attempt desc,x.id_bcr),'[]') into fiches from (
    select f.id_bcr,g.nom as name,count(distinct f.user_id) accounts,count(*) failures,
      bool_or(f.reason='held') held_attempts,max(f.attempted_at) last_attempt,
      array_agg(distinct f.reason order by f.reason) reasons,
      (select user_id from bcr_app.current_links l where l.id_bcr=f.id_bcr limit 1) holder
    from bcr_app.claim_failures f join bcr_actif.registre g using(id_bcr)
    where f.attempted_at>since
    group by f.id_bcr,g.nom
    having count(distinct f.user_id)>=2 or bool_or(f.reason='held')
    order by count(distinct f.user_id) desc,max(f.attempted_at) desc,f.id_bcr limit p_limit offset p_offset) x;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.locked_until desc,y.user_id),'[]') into locked from (
    select u.user_id,bcr_app.claim_locked_until(u.user_id) locked_until,
      (select count(*) from bcr_app.claim_failures c where c.user_id=u.user_id
        and c.attempted_at>clock_timestamp()-interval '24 hours') failures_24h
    from (select distinct user_id from bcr_app.claim_failures
      where attempted_at>clock_timestamp()-interval '24 hours') u
    where bcr_app.claim_locked_until(u.user_id) is not null limit 50) y;
  return jsonb_build_object('ok',true,'since',since,'profiles',fiches,'locked_accounts',locked);
end $$;

-- 5. Suspension d'un compte : blocked_at (07) ferme déjà toute session BCR. Décisions tracées.
create table bcr_app.account_suspensions (
  event_id bigint generated always as identity primary key,
  user_id uuid not null references bcr_app.users,
  action text not null check(action in ('suspend','restore')),
  note text check(length(note) between 1 and 500),
  decided_by uuid not null references bcr_app.users,
  decided_at timestamptz not null default clock_timestamp(),
  check(action<>'suspend' or note is not null),
  check(decided_by<>user_id)
);
create index suspensions_by_user on bcr_app.account_suspensions(user_id,decided_at desc);
alter table bcr_app.account_suspensions enable row level security;
revoke all on bcr_app.account_suspensions from public,anon,authenticated,service_role;

create function public.bcr_admin_account_suspend_v1(p_user uuid,p_action text,p_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); clean text:=bcr_app.clean_note(p_note); current_block timestamptz;
begin
  if not bcr_app.usage_admin() then return bcr_app.safety_error('role_denied'); end if;
  if p_user is null or p_action is null or p_action not in ('suspend','restore')
    or (p_note is not null and clean is null and btrim(p_note)<>'') or (p_action='suspend' and clean is null)
    then return bcr_app.safety_error('invalid_input'); end if;
  select blocked_at into current_block from bcr_app.account_settings where user_id=p_user for update;
  -- Ni soi-même, ni un administrateur : le seul administrateur ne peut pas se fermer l'accès.
  if not found or p_user=account or exists(select from bcr_app.user_roles where user_id=p_user and role='admin')
    then return bcr_app.safety_error('account_unavailable'); end if;
  if (p_action='suspend')=(current_block is not null) then
    return jsonb_build_object('ok',true,'user_id',p_user,'suspended',current_block is not null,'since',current_block);
  end if;
  update bcr_app.account_settings set blocked_at=case when p_action='suspend' then clock_timestamp() end
    where user_id=p_user returning blocked_at into current_block;
  insert into bcr_app.account_suspensions(user_id,action,note,decided_by) values(p_user,p_action,clean,account);
  raise log '%',jsonb_build_object('event','bcr.account.'||p_action);
  return jsonb_build_object('ok',true,'user_id',p_user,'suspended',current_block is not null,'since',current_block);
end $$;

create function public.bcr_admin_account_suspensions_v1(p_user uuid default null,p_limit integer default 25,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.safety_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.safety_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by decided_at desc,event_id desc),'[]') into result from (
    select s.event_id,s.user_id,s.action,s.note,s.decided_by,s.decided_at,
      (a.blocked_at is not null) currently_suspended
    from bcr_app.account_suspensions s join bcr_app.account_settings a using(user_id)
    where p_user is null or s.user_id=p_user
    order by s.decided_at desc,s.event_id desc limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Le compte suspendu reçoit session_required partout. Cette lecture lui dit pourquoi, sans la note interne.
create function public.bcr_account_suspension_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare since timestamptz; known boolean;
begin
  select true,a.blocked_at into known,since from auth.users u
    join auth.sessions s on s.user_id=u.id
    join bcr_app.account_settings a on a.user_id=u.id
    where u.id=auth.uid() and s.id=nullif(auth.jwt()->>'session_id','')::uuid
      and auth.jwt()->>'role'='authenticated' and u.deleted_at is null
      and (s.not_after is null or s.not_after>statement_timestamp());
  if known is null then return bcr_app.safety_error('session_required'); end if;
  return jsonb_build_object('ok',true,'suspended',since is not null,'since',since);
end $$;

-- 6. Privilèges.
revoke all on function bcr_app.safety_error(text),bcr_app.source_status(boolean,boolean,text),bcr_app.match_source(uuid,date,text),
  bcr_app.day_items(uuid,date),bcr_app.day_collection(uuid,date),bcr_app.event_title(uuid),
  bcr_app.report_source(bcr_app.match_reports),bcr_app.claim_locked_until(uuid),bcr_app.claim_denied(uuid,text,text),
  public.bcr_event_status_v1(uuid),public.bcr_event_day_v1(uuid,date,text,integer,integer),
  public.bcr_admin_claim_alerts_v1(integer,integer,integer),
  public.bcr_admin_account_suspend_v1(uuid,text,text),
  public.bcr_admin_account_suspensions_v1(uuid,integer,integer),
  public.bcr_account_suspension_v1() from public,anon,authenticated,service_role;
grant execute on function public.bcr_event_status_v1(uuid),public.bcr_event_day_v1(uuid,date,text,integer,integer)
  to anon,authenticated;
grant execute on function public.bcr_admin_claim_alerts_v1(integer,integer,integer),
  public.bcr_admin_account_suspend_v1(uuid,text,text),
  public.bcr_admin_account_suspensions_v1(uuid,integer,integer),
  public.bcr_account_suspension_v1() to authenticated;

-- 7. Déclencheur Supabase hors dépôt : il ne sert qu'aux événements DDL, jamais aux clients.
do $$ begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public,anon,authenticated;
  end if;
end $$;
