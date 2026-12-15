-- 09 • Mesures d'utilisation, sans extension, tâche planifiée ni appel externe.
-- Appliquer dans une transaction après 08. Les seules lignes détaillées sont journalières.
create table bcr_app.activity_days (
  day date not null,
  guest boolean not null,
  actor uuid not null,
  first_seen timestamptz not null,
  opened boolean not null default false,
  engaged boolean not null default false,
  converted boolean not null default false,
  province text check(province in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')),
  calls smallint not null default 0,
  primary key(day,guest,actor),
  check(not guest or province is null)
);
create index activity_actor on bcr_app.activity_days(guest,actor,day);
create index analytics_registrations on bcr_app.users(created_at);
create table bcr_app.usage_totals (
  day date not null,
  metric text not null check(metric in ('daily','feature','profile','tech','retention')),
  dimension text not null,
  n bigint not null default 0,
  failed bigint not null default 0,
  elapsed_ms bigint not null default 0,
  primary key(day,metric,dimension)
);
create index usage_profiles_expiry on bcr_app.usage_totals(day) where metric='profile';
alter table bcr_app.activity_days enable row level security;
alter table bcr_app.usage_totals enable row level security;
revoke all on bcr_app.activity_days,bcr_app.usage_totals from public,anon,authenticated,service_role;

-- Les jours sont civils, y compris lors des changements d'heure. L'appelant ne date rien.
create function bcr_app.usage_now() returns timestamptz
language sql stable set search_path=pg_catalog as $$ select statement_timestamp() $$;

create function bcr_app.usage_day(t timestamptz) returns date
language sql immutable strict set search_path=pg_catalog as $$
  select (t at time zone 'America/Toronto')::date
$$;

-- Pseudonyme séparé selon le type. Le jeton invité aléatoire ne figure jamais dans les tables.
create function bcr_app.usage_actor(id uuid, guest boolean) returns uuid
language sql immutable strict set search_path=pg_catalog as $$
  select substr(encode(sha256(convert_to((case when guest then 'guest/' else 'user/' end)||id::text,'UTF8')),'hex'),1,32)::uuid
$$;

create function bcr_app.add_usage(d date, m text, k text, ms integer default 0, err boolean default false)
returns void language sql set search_path=pg_catalog as $$
  insert into bcr_app.usage_totals as t(day,metric,dimension,n,elapsed_ms,failed)
    values(d,m,k,1,ms,err::int)
  on conflict(day,metric,dimension) do update
    set n=t.n+1,elapsed_ms=t.elapsed_ms+excluded.elapsed_ms,failed=t.failed+excluded.failed
$$;

-- Purge bornée sur les écritures. Le service peut vider les lots restants sans nouvelle collecte.
-- Ne pas garder de classement par joueur au-delà de la fenêtre de 90 jours.
create function bcr_app.trim_usage(batch_size integer) returns integer
language plpgsql set search_path=pg_catalog as $$
declare cutoff date:=bcr_app.usage_day(bcr_app.usage_now())-89; a int; b int;
begin
  delete from bcr_app.activity_days where ctid in (
    select ctid from bcr_app.activity_days where day<cutoff order by day limit batch_size
    for update skip locked);
  get diagnostics a=row_count;
  delete from bcr_app.usage_totals where ctid in (
    select ctid from bcr_app.usage_totals where metric='profile' and day<cutoff
    order by day limit batch_size for update skip locked);
  get diagnostics b=row_count;
  return a+b;
end $$;

create function public.bcr_usage_cleanup_v1() returns integer
language sql security definer set search_path=pg_catalog as $$
  select bcr_app.trim_usage(5000)
$$;

-- Uniquement des catégories fermées. Aucun JSON libre, chemin, appareil, erreur brute ou position.
create function public.bcr_track_event_v1(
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

-- Le mode actif et les métadonnées JWT ne peuvent donner des droits d'administration.
create function bcr_app.usage_admin() returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select from bcr_app.user_roles where role='admin' and user_id=bcr_app.session_user_id())
$$;

create function bcr_app.registration_days(start_day date, end_day date)
returns table(day date,signups bigint) language sql stable set search_path=pg_catalog as $$
  select bcr_app.usage_day(created_at),count(*) from bcr_app.users
  where created_at>=start_day::timestamp at time zone 'America/Toronto'
    and created_at<(end_day+1)::timestamp at time zone 'America/Toronto'
  group by 1
$$;

-- Les fenêtres glissantes comptent des acteurs distincts et non une somme de jours.
create function public.bcr_admin_metrics_v1(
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

-- Fenêtre historique de 90 dates maximum par appel, déplaçable sans pagination profonde.
create function public.bcr_admin_growth_v1(p_days integer default 30,p_end date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  today date:=bcr_app.usage_day(bcr_app.usage_now());
  last_day date:=coalesce(p_end,today); rows_json jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 90 or last_day>today or last_day<date '2000-01-01'
    then return bcr_app.auth_error('invalid_input'); end if;
  with totals as (
    select day,jsonb_object_agg(dimension,n) as counts from bcr_app.usage_totals
      where metric='daily' and day between last_day-p_days+1 and last_day
        and dimension<>'guest_slots' group by day
  )
  select jsonb_agg(jsonb_build_object('day',x.day,'signups',coalesce(s.signups,0),
      'member_open',coalesce(t.counts->'member_open','0'),
      'member_engaged',coalesce(t.counts->'member_engaged','0'),
      'guest_open',coalesce(t.counts->'guest_open','0'),
      'guest_engaged',coalesce(t.counts->'guest_engaged','0'),
      'new_guests',coalesce(t.counts->'new_guests','0'),
      'converted',coalesce(t.counts->'converted','0')) order by x.day)
    into rows_json from (select last_day-i as day from generate_series(0,p_days-1) i) x
      left join totals t using(day)
      left join bcr_app.registration_days(last_day-p_days+1,last_day) s using(day);
  return jsonb_build_object('ok',true,'days',rows_json);
end $$;

create function public.bcr_admin_retention_v1(p_days integer default 30,p_end date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  today date:=bcr_app.usage_day(bcr_app.usage_now());
  last_day date:=coalesce(p_end,today); rows_json jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 90 or last_day>today or last_day<date '2000-01-01'
    then return bcr_app.auth_error('invalid_input'); end if;
  with cohorts as (
    select s.day,s.signups,jsonb_object_agg(t.dimension,t.n) filter(where t.dimension is not null) counts
      from bcr_app.registration_days(last_day-p_days+1,last_day) s
      left join bcr_app.usage_totals t on t.day=s.day and t.metric='retention' group by s.day,s.signups
  ), rates as (
    select day,signups,jsonb_object_agg(delta::text,
      case when day+delta<today then jsonb_build_object(
        'open_pct',round(100.0*coalesce((counts->>('open_'||delta))::bigint,0)/signups,2),
        'engaged_pct',round(100.0*coalesce((counts->>('engaged_'||delta))::bigint,0)/signups,2)
      ) end) as returns
    from cohorts cross join unnest(array[1,7,30]) delta group by day,signups
  )
  select coalesce(jsonb_agg(to_jsonb(r) order by day),'[]') into rows_json from rates r;
  return jsonb_build_object('ok',true,'cohorts',rows_json);
end $$;

revoke all on function bcr_app.usage_now(),bcr_app.usage_day(timestamptz),bcr_app.usage_actor(uuid,boolean),
  bcr_app.add_usage(date,text,text,integer,boolean),bcr_app.trim_usage(integer),
  bcr_app.usage_admin(),bcr_app.registration_days(date,date),
  public.bcr_usage_cleanup_v1(),public.bcr_track_event_v1(text,boolean,uuid,text,text,text,integer,boolean),
  public.bcr_admin_metrics_v1(integer,integer,integer),public.bcr_admin_growth_v1(integer,date),
  public.bcr_admin_retention_v1(integer,date) from public,anon,authenticated,service_role;
grant execute on function public.bcr_track_event_v1(text,boolean,uuid,text,text,text,integer,boolean)
  to anon,authenticated,service_role;
grant execute on function public.bcr_usage_cleanup_v1() to service_role;
grant execute on function public.bcr_admin_metrics_v1(integer,integer,integer),
  public.bcr_admin_growth_v1(integer,date),public.bcr_admin_retention_v1(integer,date) to authenticated;
