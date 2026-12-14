-- 07 • Authentification et rôles. Appliquer en une seule transaction après 06.
-- Aucun déclencheur sur auth.users, aucune création de compte, aucun envoi.
create table bcr_app.account_settings (
  user_id uuid primary key references bcr_app.users,
  locale text not null check (locale in ('fr','en')),
  age_band text not null check (age_band in ('minor','adult')),
  last_role text check (last_role in ('athlete','parent','coach','photographer','admin')),
  declared_at timestamptz not null default clock_timestamp(),
  blocked_at timestamptz
);
-- Une seule ligne de limitation par utilisateur confirmé, y compris avant l'inscription BCR.
create table bcr_app.auth_limits (
  user_id uuid primary key references auth.users(id) on delete cascade,
  since timestamptz not null,
  attempts int not null check (attempts>0)
);
alter table bcr_app.account_settings enable row level security;
alter table bcr_app.auth_limits enable row level security;
revoke all on bcr_app.account_settings,bcr_app.auth_limits from public,anon,authenticated,service_role;
create unique index single_launch_admin on bcr_app.user_roles(role) where role='admin';
create index latest_contract on bcr_app.photographer_contracts(published_at desc,version desc);

-- On ne consulte jamais les rôles, le BCR ou le courriel des métadonnées du client.
-- Une session retirée doit cesser de fonctionner même avant expiration du JWT.
create function bcr_app.session_user_id() returns uuid
language sql stable set search_path=pg_catalog as $$
  select u.id from auth.users u
  join auth.sessions s on s.user_id=u.id
  left join bcr_app.account_settings a on a.user_id=u.id
  where u.id=auth.uid() and s.id=nullif(auth.jwt()->>'session_id','')::uuid
    and auth.jwt()->>'role'='authenticated'
    and u.email_confirmed_at is not null and nullif(u.email,'') is not null
    and u.is_anonymous is not true and u.deleted_at is null
    and (u.banned_until is null or u.banned_until<=statement_timestamp())
    and (s.not_after is null or s.not_after>statement_timestamp())
    and a.blocked_at is null
$$;

-- Les refus métier sont des réponses, pour conserver le compteur même en cas de refus.
create function bcr_app.auth_error(code text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into strict f,e from (values
    ('session_required','Reconnecte-toi avec un courriel confirmé.','Sign in again with a confirmed email.'),
    ('onboarding_required','Termine ton inscription BCR.','Complete your BCR registration.'),
    ('already_registered','Ton compte BCR est déjà configuré.','Your BCR account is already set up.'),
    ('invalid_input','Vérifie les renseignements fournis.','Check the information provided.'),
    ('guardian_required','Passe par un parent ou tuteur vérifié.','Continue with a verified parent or guardian.'),
    ('role_denied','Rôle indisponible.','Role unavailable.'),
    ('contract_unavailable','Aucun contrat publié.','No published agreement.'),
    ('contract_required','Lis le contrat et coche la case pour accepter.','Read the agreement and check the box to accept.'),
    ('contract_changed','Le contrat a changé. Relis la nouvelle version.','The agreement changed. Read the new version.'),
    ('rate_limited','Trop de demandes. Réessaie dans une minute.','Too many requests. Try again in a minute.')
  ) t(k,fr,en) where t.k=code;
  return jsonb_build_object('ok',false,'code',code,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Contrat courant déterministe. Les anciennes preuves restent dans 06.
create function bcr_app.latest_contract() returns bcr_app.photographer_contracts
language sql stable set search_path=pg_catalog as $$
  select * from bcr_app.photographer_contracts order by published_at desc,version desc limit 1
$$;

create function bcr_app.enabled_roles(account uuid) returns text[]
language sql stable set search_path=pg_catalog as $$
  select coalesce(array_agg(r.role order by r.role),'{}'::text[])
  from bcr_app.user_roles r join bcr_app.account_settings a using(user_id)
  where r.user_id=account and a.blocked_at is null
    and (r.role<>'photographer' or
      (a.age_band='adult' and r.contract_version=(bcr_app.latest_contract()).version))
$$;

-- Portée limitée au compte courant. Un rôle choisi est une préférence, jamais une preuve.
create function bcr_app.account_state(account uuid) returns jsonb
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

create function public.bcr_me_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid;
begin
  if auth.uid() is null and coalesce(auth.jwt()->>'role','anon')='anon' then
    return jsonb_build_object('ok',true,'state','guest','roles','[]'::jsonb);
  end if;
  account:=bcr_app.session_user_id();
  if account is null then return bcr_app.auth_error('session_required'); end if;
  return bcr_app.account_state(account);
end $$;

create function public.bcr_roles_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb:=public.bcr_me_v1();
begin
  if result->>'state'='ready' then
    return jsonb_build_object('ok',true,'roles',result->'roles','active_role',result->'active_role');
  end if;
  if result->>'state'='onboarding' then return bcr_app.auth_error('onboarding_required'); end if;
  return bcr_app.auth_error('session_required');
end $$;

create function public.bcr_contract_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare doc bcr_app.photographer_contracts;
begin
  if bcr_app.session_user_id() is null then return bcr_app.auth_error('session_required'); end if;
  doc:=bcr_app.latest_contract();
  if doc.version is null then return bcr_app.auth_error('contract_unavailable'); end if;
  return jsonb_build_object('ok',true,'version',doc.version,'body',doc.body,'published_at',doc.published_at);
end $$;

-- Un seul chemin d'écriture. Le verrou du compteur sérialise les demandes de ce compte.
create function bcr_app.change_account(
  action text, p_roles text[] default null, p_locale text default null,
  p_age integer default null, p_province text default null, p_understood boolean default null,
  p_version text default null, p_checked boolean default null
) returns jsonb language plpgsql set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  prefs bcr_app.account_settings;
  selected text:=p_roles[1];
  band text;
  doc_version text;
  stamp timestamptz:=clock_timestamp();
  window_size constant interval:=interval '1 minute';
  max_attempts constant integer:=20;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  insert into bcr_app.auth_limits as l(user_id,since,attempts) values(account,stamp,1)
  on conflict(user_id) do update set
    attempts=case when l.since<=stamp-window_size then 1 else l.attempts+1 end,
    since=case when l.since<=stamp-window_size then stamp else l.since end
  where l.attempts<max_attempts or l.since<=stamp-window_size;
  if not found then
    raise log '%',jsonb_build_object('event','bcr.auth.limit','action',action);
    return bcr_app.auth_error('rate_limited');
  end if;

  select * into prefs from bcr_app.account_settings where user_id=account for update;
  if prefs.blocked_at is not null then return bcr_app.auth_error('session_required'); end if;
  if action='onboard' then
    if prefs.user_id is not null then return bcr_app.auth_error('already_registered'); end if;
    -- Règle de prudence BCR. L'âge exact et la province ne sont pas conservés dans la table.
    if p_age is null or p_age not between 0 and 120 or p_province is null
      or p_province not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
      or p_locale is null or p_locale not in ('fr','en') then
      return bcr_app.auth_error('invalid_input');
    end if;
    if p_age<14 or p_understood is not true then return bcr_app.auth_error('guardian_required'); end if;
    band:=case when p_age >= (case when p_province in ('AB','MB','ON','PE','QC','SK') then 18 else 19 end)
      then 'adult' else 'minor' end;
    -- Tableau vide pour une inscription qui commence par la lecture du contrat photographe.
    if p_roles is null or cardinality(p_roles)>3 or coalesce(array_ndims(p_roles),1)<>1
       or coalesce(array_lower(p_roles,1),1)<>1
       or exists(select from unnest(p_roles) r where r is null or r not in ('athlete','coach','parent'))
       or cardinality(p_roles)<>(select count(distinct r) from unnest(p_roles) r) then
      return bcr_app.auth_error('role_denied');
    end if;
    insert into bcr_app.users(user_id) values(account) on conflict do nothing;
    insert into bcr_app.account_settings(user_id,locale,age_band,last_role)
    values(account,p_locale,band,selected);
    insert into bcr_app.user_roles(user_id,role) select account,r from unnest(p_roles) r
    on conflict do nothing;
  elsif prefs.user_id is null then
    return bcr_app.auth_error('onboarding_required');
  elsif action='add' then
    if selected is null or selected not in ('athlete','parent','coach') then
      return bcr_app.auth_error('role_denied');
    end if;
    insert into bcr_app.user_roles(user_id,role) values(account,selected) on conflict do nothing;
  elsif action='switch' then
    if selected is null or not (selected=any(bcr_app.enabled_roles(account))) then
      return bcr_app.auth_error('role_denied');
    end if;
    update bcr_app.account_settings set last_role=selected where user_id=account;
  elsif action='sign' then
    if prefs.age_band<>'adult' then return bcr_app.auth_error('guardian_required'); end if;
    if p_checked is not true then return bcr_app.auth_error('contract_required'); end if;
    -- Une publication concurrente ne peut pas changer la version entre lecture et signature.
    lock table bcr_app.photographer_contracts in share mode;
    doc_version:=(bcr_app.latest_contract()).version;
    if doc_version is null then return bcr_app.auth_error('contract_unavailable'); end if;
    if p_version is distinct from doc_version then return bcr_app.auth_error('contract_changed'); end if;
    insert into bcr_app.photographer_acceptances(user_id,version,checked)
      values(account,doc_version,true) on conflict do nothing;
    insert into bcr_app.user_roles(user_id,role,contract_version)
      values(account,'photographer',doc_version)
      on conflict(user_id,role) do update set contract_version=excluded.contract_version
      where bcr_app.user_roles.contract_version is distinct from excluded.contract_version;
    update bcr_app.account_settings set last_role='photographer' where user_id=account and last_role is null;
  else
    return bcr_app.auth_error('invalid_input');
  end if;
  raise log '%',jsonb_build_object('event','bcr.auth.change','action',action,'ok',true);
  return bcr_app.account_state(account);
end $$;

create function public.bcr_onboard_v1(p_roles text[], p_locale text, p_age integer, p_province text, p_understood boolean)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select bcr_app.change_account('onboard',p_roles,p_locale,p_age,p_province,p_understood)
$$;

create function public.bcr_add_role_v1(p_role text)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select bcr_app.change_account('add',array[p_role])
$$;

create function public.bcr_switch_role_v1(p_role text)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select bcr_app.change_account('switch',array[p_role])
$$;

create function public.bcr_accept_contract_v1(p_version text, p_checked boolean)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select bcr_app.change_account('sign',p_version=>p_version,p_checked=>p_checked)
$$;

-- Aucun « premier inscrit administrateur ». Exécuter hors API après identification indépendante.
create function bcr_app.assign_owner(p_id uuid,p_expected_email text) returns void
language plpgsql set search_path=pg_catalog as $$
begin
  perform from auth.users u join bcr_app.account_settings a on a.user_id=u.id
    where u.id=p_id and u.email=p_expected_email and u.email_confirmed_at is not null
      and u.is_anonymous is not true and u.deleted_at is null and a.blocked_at is null
      and (u.banned_until is null or u.banned_until<=statement_timestamp())
      and a.age_band='adult' for share of u,a;
  if not found then raise exception 'Compte propriétaire non admissible' using errcode='42501'; end if;
  insert into bcr_app.user_roles(user_id,role) values(p_id,'admin') on conflict(user_id,role) do nothing;
  raise log '%',jsonb_build_object('event','bcr.auth.owner','ok',true);
end $$;

revoke all on function bcr_app.assign_owner(uuid,text),
  bcr_app.change_account(text,text[],text,integer,text,boolean,text,boolean),
  bcr_app.account_state(uuid),
  bcr_app.enabled_roles(uuid),
  bcr_app.latest_contract(),
  bcr_app.auth_error(text),
  bcr_app.session_user_id() from public,anon,authenticated,service_role;
revoke all on function public.bcr_me_v1(),
  public.bcr_roles_v1(),
  public.bcr_contract_v1(),
  public.bcr_onboard_v1(text[],text,integer,text,boolean),
  public.bcr_add_role_v1(text),
  public.bcr_switch_role_v1(text),
  public.bcr_accept_contract_v1(text,boolean)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_me_v1(),
  public.bcr_roles_v1(),
  public.bcr_contract_v1(),
  public.bcr_onboard_v1(text[],text,integer,text,boolean),
  public.bcr_add_role_v1(text),
  public.bcr_switch_role_v1(text),
  public.bcr_accept_contract_v1(text,boolean)
  to authenticated;
grant execute on function public.bcr_me_v1() to anon;
