-- Retrait à vide uniquement, sans CASCADE ni effacement d'un profil.
lock table bcr_app.player_claims,bcr_app.profile_details,bcr_app.profile_reviews,
  bcr_app.amateur_profiles,bcr_app.media_files,bcr_app.profile_limits in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.player_claims) or exists(select from bcr_app.profile_details)
    or exists(select from bcr_app.profile_reviews) or exists(select from bcr_app.amateur_profiles)
    or exists(select from bcr_app.media_files where use_case='cover')
    or exists(select from bcr_app.profile_limits)
    then raise exception 'Données de profil présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
create or replace function bcr_app.account_state(account uuid) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare
  prefs bcr_app.account_settings; roles text[]; official text; amateur text;
begin
  select * into prefs from bcr_app.account_settings where user_id=account;
  if not found then
    return jsonb_build_object('ok',true,'state','onboarding','roles','[]'::jsonb);
  end if;
  roles:=bcr_app.enabled_roles(account);
  if 'athlete'=any(roles) then
    select c.id_bcr into official from bcr_app.player_claims c
      join bcr_app.identity_verifications v on v.verification_id=c.verification_id
        and v.user_id=c.user_id and v.purpose='athlete' and v.id_bcr=c.id_bcr
      where c.user_id=account and c.status='approved';
    select id_bcr into amateur from bcr_app.amateur_profiles where user_id=account;
  end if;
  return jsonb_build_object('ok',true,'state','ready','locale',prefs.locale,
    'roles',roles,'active_role',case when prefs.last_role=any(roles) then prefs.last_role end,
    'athlete_id',official,'amateur_id',amateur,
    'has_guardianship','parent'=any(roles) and exists(
      select from bcr_app.guardians where user_id=account),
    'has_club','coach'=any(roles) and exists(
      select from bcr_app.club_coaches where user_id=account),
    'contract_accepted','photographer'=any(roles));
end $$;

create or replace function bcr_app.preview_key(id uuid, purpose text) returns text
language sql immutable strict set search_path=pg_catalog as $$
  select id::text||case when purpose='avatar' then '/avatar' else '/watermarked' end
$$;

create or replace function public.bcr_media_upload_v1(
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

create or replace function public.bcr_media_ready_v1(p_media uuid,p_variant text) returns jsonb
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

create or replace function public.bcr_media_access_v1(p_media uuid,p_download boolean default false)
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

create or replace function public.bcr_track_event_v1(
  p_event text, p_consent boolean default false, p_guest uuid default null,
  p_player text default null, p_province text default null,
  p_feature text default null, p_ms integer default null, p_failed boolean default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  stamp timestamptz:=bcr_app.usage_now();
  d date:=bcr_app.usage_day(stamp);
  jwt_role text:=coalesce(auth.jwt()->>'role','anon');
  is_guest boolean:=jwt_role='anon' and auth.uid() is null;
  account uuid; actor_key uuid; guest_key uuid; registered timestamptz;
  first_visit timestamptz; first_day date; age_days int;
  prior bcr_app.activity_days;
  features constant text[]:=array['rankings','stats','profile','matches','photos','tournaments','search'];
  success constant jsonb:='{"ok":true}'::jsonb;
  invalid constant jsonb:=bcr_app.auth_error('invalid_input');
begin
  if p_event='performance' then
    -- Mesure technique de confiance sans identité. Aucun échantillon individuel conservé.
    if jwt_role<>'service_role' then return bcr_app.auth_error('role_denied'); end if;
    if p_feature is null or not (p_feature=any(features||array['auth','media','api']))
      or p_ms is null or p_ms not between 0 and 300000 or p_failed is null
      or num_nonnulls(p_guest,p_player,p_province)<>0 then return invalid; end if;
    perform bcr_app.add_usage(d,'tech',p_feature,p_ms,p_failed);
    return success;
  end if;
  if p_consent is not true then return '{"ok":true,"tracked":false}'::jsonb; end if;
  if p_event is null or not (p_event=any(features||array['open','interaction','signup']))
    or num_nonnulls(p_feature,p_ms,p_failed)<>0
    or (p_event='profile')<>(p_player is not null)
    or (p_province is not null and (is_guest or p_event<>'open' or
        p_province not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')))
    or (p_guest is not null and p_guest::text !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]')
    or ((is_guest or p_event='signup')<>(p_guest is not null))
    or (is_guest and p_event='signup') then return invalid; end if;
  if p_player is not null and (length(p_player)>64 or not exists(
    select from bcr_app.player_settings where id_bcr=p_player and is_public))
    then return invalid; end if;

  guest_key:=bcr_app.usage_actor(p_guest,true);
  if is_guest then
    actor_key:=guest_key;
  else
    account:=bcr_app.session_user_id();
    if account is null then return bcr_app.auth_error('session_required'); end if;
    select u.created_at into registered from bcr_app.users u
      join bcr_app.account_settings a using(user_id) where u.user_id=account;
    if not found then return bcr_app.auth_error('onboarding_required'); end if;
    actor_key:=bcr_app.usage_actor(account,false);
    age_days:=d-bcr_app.usage_day(registered);
  end if;
  perform bcr_app.trim_usage(32);
  -- Sérialiser les signaux d'un même compte, même s'ils arrivent de deux appareils.
  perform pg_advisory_xact_lock(hashtextextended(actor_key::text,9));
  if p_event='signup' then
    -- Une attribution maximum par compte et par visiteur. Réponse uniforme, aucune paire stockée.
    if registered<stamp-interval '24 hours' or registered>stamp then return success; end if;
    perform pg_advisory_xact_lock(hashtextextended(guest_key::text,9));
    select min(day),min(first_seen) into first_day,first_visit from bcr_app.activity_days
      where activity_days.guest and actor=guest_key and day>=d-89;
    if first_visit is null or first_visit>registered or first_visit<registered-interval '168 hours'
      or exists(select from bcr_app.activity_days where actor in (actor_key,guest_key) and converted and day>=d-89)
      then return success; end if;
    update bcr_app.activity_days set converted=true where day=first_day and activity_days.guest and actor=guest_key;
    insert into bcr_app.activity_days(day,guest,actor,first_seen,converted)
      values(d,false,actor_key,stamp,true)
      on conflict on constraint activity_days_pkey do update set converted=true;
    perform bcr_app.add_usage(first_day,'daily','converted');
    return success;
  end if;

  select * into prior from bcr_app.activity_days a
    where a.day=d and a.guest=is_guest and a.actor=actor_key;
  if not found then
    if is_guest then
      -- Garde-fou de staging contre la rotation illimitée de jetons anonymes.
      insert into bcr_app.usage_totals as t(day,metric,dimension,n) values(d,'daily','guest_slots',1)
        on conflict(day,metric,dimension) do update set n=t.n+1 where t.n<2000;
      if not found then return bcr_app.auth_error('rate_limited'); end if;
      if not exists(select from bcr_app.activity_days a where a.guest and a.actor=actor_key and day>=d-89) then
        perform bcr_app.add_usage(d,'daily','new_guests');
      end if;
    end if;
    insert into bcr_app.activity_days(day,guest,actor,first_seen)
      values(d,is_guest,actor_key,stamp) returning * into prior;
  end if;
  if prior.calls>=300 then return bcr_app.auth_error('rate_limited'); end if;
  update bcr_app.activity_days a set opened=a.opened or p_event='open',
    engaged=a.engaged or p_event<>'open',province=coalesce(p_province,a.province),calls=a.calls+1
    where a.day=d and a.guest=is_guest and a.actor=actor_key;
  if (p_event='open' and not prior.opened) or (p_event<>'open' and not prior.engaged) then
    perform bcr_app.add_usage(d,'daily',(case when is_guest then 'guest_' else 'member_' end)||
      (case when p_event='open' then 'open' else 'engaged' end));
    if not is_guest and age_days in (1,7,30) then
      perform bcr_app.add_usage(d-age_days,'retention',
        (case when p_event='open' then 'open_' else 'engaged_' end)||age_days::text);
    end if;
  end if;
  if p_event=any(features) then perform bcr_app.add_usage(d,'feature',p_event); end if;
  if p_event='profile' then perform bcr_app.add_usage(d,'profile',p_player); end if;
  return success;
end $$;

create or replace function public.bcr_admin_metrics_v1(
  p_days integer default 30, p_limit integer default 10, p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  d date:=bcr_app.usage_day(bcr_app.usage_now());
  since date;
  eligible bigint; claimed bigint; guests bigint; conversions bigint;
  activity jsonb; features jsonb; top_profiles jsonb; tech jsonb; roles jsonb;
  provinces jsonb; clubs jsonb; registrations jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 90 or p_limit is null or p_limit not between 1 and 50
     or p_offset is null or p_offset not between 0 and 100000 then
    return bcr_app.auth_error('invalid_input');
  end if;
  since:=d-p_days+1;
  select count(*) into eligible from bcr_actif.registre where cle_interne not like 'amateur|%';
  select count(*) into claimed from bcr_app.player_claims where status='approved';
  select coalesce(sum(n) filter(where dimension='new_guests'),0),
         coalesce(sum(n) filter(where dimension='converted'),0) into guests,conversions
    from bcr_app.usage_totals where day between since and d and metric='daily';

  with by_actor as (
    select guest,actor,max(day) filter(where opened) last_open,max(day) filter(where engaged) last_action
    from bcr_app.activity_days where day between d-29 and d group by guest,actor
  ), windows as (
    select days,
      count(*) filter(where not guest and last_open>d-days) member_open,
      count(*) filter(where not guest and last_action>d-days) member_engaged,
      count(*) filter(where guest and last_open>d-days) guest_open,
      count(*) filter(where guest and last_action>d-days) guest_engaged
    from unnest(array[1,7,30]) days left join by_actor on true group by days
  )
  select jsonb_object_agg(days::text,to_jsonb(w)-'days') into activity from windows w;
  select jsonb_build_object('1',coalesce(sum(signups) filter(where day=d),0),
      '7',coalesce(sum(signups) filter(where day>=d-6),0),'30',coalesce(sum(signups),0))
      into registrations from bcr_app.registration_days(d-29,d);

  -- Un compte multirôle compte une fois dans chaque rôle, même s'il a changé de mode.
  select coalesce(jsonb_object_agg(role,n),'{}') into roles from (
    select r.role,count(*) n from bcr_app.user_roles r join bcr_app.account_settings a using(user_id)
    where a.blocked_at is null and (r.role<>'photographer' or
      (a.age_band='adult' and r.contract_version=(bcr_app.latest_contract()).version)) group by r.role
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by views desc,feature),'[]') into features from (
    select dimension feature,sum(n) views from bcr_app.usage_totals where metric='feature'
      and day between since and d group by dimension
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by views desc,id_bcr),'[]') into top_profiles from (
    select s.id_bcr,r.nom,sum(t.n) views from bcr_app.usage_totals t
    join bcr_app.player_settings s on s.id_bcr=t.dimension and s.is_public
    join bcr_actif.registre r on r.id_bcr=s.id_bcr
    where metric='profile' and day between since and d group by s.id_bcr,r.nom
    order by views desc,s.id_bcr limit p_limit offset p_offset
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by feature),'[]') into tech from (
    select dimension feature,sum(n) samples,sum(failed) errors,
      round(sum(elapsed_ms)/nullif(sum(n),0),1) mean_ms,
      round(100*sum(failed)/nullif(sum(n),0),2) error_pct
    from bcr_app.usage_totals where metric='tech' and day between since and d group by dimension
  ) q;
  -- Province facultative de la dernière ouverture renseignée, sans géolocalisation.
  select coalesce(jsonb_object_agg(province,n),'{}') into provinces from (
    select province,count(*) n from (
      select distinct on(actor) actor,province from bcr_app.activity_days
      where not guest and day between since and d and province is not null order by actor,day desc
    ) v group by province
  ) q;
  -- Appartenance connue, sans déduire le club d'un favori, d'un nom ou d'un numéro.
  with members as (
    select club_id,user_id from bcr_app.club_coaches
    union select c.club_id,p.user_id from bcr_app.club_members c join bcr_app.player_claims p using(id_bcr)
      where p.status='approved'
    union select c.club_id,a.user_id from bcr_app.club_members c join bcr_app.amateur_profiles a using(id_bcr)
  )
  select coalesce(jsonb_agg(to_jsonb(q) order by accounts desc,club_id),'[]') into clubs from (
    select c.club_id,c.name,count(*) accounts from members m join bcr_app.clubs c using(club_id)
    where exists(select from bcr_app.activity_days a where not a.guest
      and a.actor=bcr_app.usage_actor(m.user_id,false) and a.day between since and d and (a.opened or a.engaged))
    group by c.club_id,c.name order by accounts desc,c.club_id limit p_limit offset p_offset
  ) q;
  return jsonb_build_object('ok',true,'through',d,'days',p_days,
    'accounts',(select count(*) from bcr_app.users),'signups',registrations,'activity',activity,
    'profiles',jsonb_build_object('eligible',eligible,'claimed',claimed,
       'claimed_pct',round(100.0*claimed/nullif(eligible,0),2)),
    'guest_cohort',jsonb_build_object('visitors',guests,'converted',conversions,
       'conversion_pct',round(100.0*conversions/nullif(guests,0),2)),
    'paid_subscribers',null,'roles',roles,'features',features,'top_profiles',top_profiles,
    'provinces',provinces,'clubs',clubs,'performance',tech,'limit',p_limit,'offset',p_offset);
end $$;
alter table bcr_app.media_files drop constraint media_files_use_case_check,
  add constraint media_files_use_case_check check(use_case in ('avatar','portfolio','player'));
drop function public.bcr_amateur_create_v1(text),
  public.bcr_claim_profile_v1(text,text),
  public.bcr_request_profile_v1(text),
  public.bcr_update_profile_v1(text,jsonb,bigint),
  public.bcr_admin_profile_cases_v1(text,integer,integer),
  public.bcr_admin_review_profile_v1(uuid,text,uuid,uuid),
  public.bcr_profile_v1(text),
  public.bcr_find_profiles_v1(text,integer,integer),
  public.bcr_profile_timeline_v1(text,integer,integer,timestamptz);
drop trigger claim_binding on bcr_app.player_claims;
drop view bcr_app.directory,bcr_app.current_links;
drop function bcr_app.mail_key(uuid),
  bcr_app.bind_claim(),
  bcr_app.profile_error(text),
  bcr_app.profile_rate(uuid),
  bcr_app.athlete(),
  bcr_app.valid_profile_patch(jsonb),
  bcr_app.profile_owner(text);
drop table bcr_app.profile_reviews,bcr_app.profile_details,bcr_app.profile_limits;
drop index bcr_app.cases_by_date,bcr_app.one_owner,bcr_app.one_competitive_profile,
  bcr_app.one_competitive_email,bcr_app.one_competitive_member,bcr_actif.player_names;
alter table bcr_app.player_claims drop constraint declared_link,drop column email_hash,drop column member_key,
  drop constraint player_claims_status_check,
  add constraint player_claims_status_check check(status in ('pending','approved','rejected','revoked'));
create unique index one_owner on bcr_app.player_claims(id_bcr) where status='approved';
create unique index one_competitive_profile on bcr_app.player_claims(user_id) where status='approved';
