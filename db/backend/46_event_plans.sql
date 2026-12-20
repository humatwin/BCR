-- 46 • Mes tournois : rappel sur l'accueil (groupe B de TASKS.md). Une transaction après 23 et 37.
-- Choix du propriétaire le 2026-12-20 : le joueur appuie « J'y participe » (pas de collecte des inscriptions).
--  1. Le joueur indique qu'il participe à un tournoi (bouton « J'y participe » de la fiche du tournoi).
--     Les inscriptions ne sont pas collectées (limite connue de l'étape 15) : c'est le joueur qui le dit.
--  2. L'accueil reçoit, à chaque ouverture, un rappel par tournoi à venir ou en cours, jusqu'à la fin du tournoi
--     (dates de Montréal) : « Dans 5 jours », « Demain », « Aujourd'hui ».
--  3. Un tournoi en cours où une fiche du compte a déjà un match publié s'affiche aussi, sans action du joueur.
--  4. Au plus 50 tournois à venir enregistrés par compte ; même débit que les favoris (60 écritures par minute).
-- Aucun cron, fournisseur ni coût. Pas de notification (à décider séparément).
do $$ begin
  if to_regprocedure('bcr_app.favorite_account(uuid)') is null or to_regprocedure('bcr_app.event_info(uuid)') is null
  then raise exception 'Les migrations 23 et 37 doivent être installées avant 46' using errcode='55000'; end if;
  if to_regclass('bcr_app.event_plans') is not null then raise exception '46 est déjà installée' using errcode='55000'; end if;
end $$;

create table bcr_app.event_plans (
  user_id uuid not null references bcr_app.users on delete cascade,
  tid uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key(user_id,tid)
);
create index event_plans_by_event on bcr_app.event_plans(tid);
alter table bcr_app.event_plans enable row level security;
revoke all on bcr_app.event_plans from public,anon,authenticated,service_role;

create function bcr_app.event_plan_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('event_unavailable','Tournoi introuvable.','Tournament not found.'),
    ('event_finished','Ce tournoi est terminé.','This tournament is over.'),
    ('plans_full','Tu suis déjà 50 tournois à venir. Retires-en un pour en ajouter un autre.',
      'You already follow 50 upcoming tournaments. Remove one to add another.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Libellé du rappel : jours restants (dates de Montréal).
create function bcr_app.event_reminder_label(p_starts date,p_ends date,p_today date) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select case
    when p_starts is null then jsonb_build_object('fr','Date à confirmer','en','Date to be confirmed')
    when p_starts>p_today+1 then jsonb_build_object('fr','Dans '||(p_starts-p_today)||' jours','en','In '||(p_starts-p_today)||' days')
    when p_starts=p_today+1 then jsonb_build_object('fr','Demain','en','Tomorrow')
    when p_starts<p_today then jsonb_build_object('fr','En cours, jour '||(p_today-p_starts+1),'en','Under way, day '||(p_today-p_starts+1))
    else jsonb_build_object('fr','Aujourd''hui','en','Today') end $$;

-- 1. « J'y participe ». Répéter la même demande ne change rien.
create function public.bcr_event_plan_set_v1(p_event uuid,p_going boolean default true) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); info jsonb; n integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if p_event is null or p_going is null then return bcr_app.event_plan_error('invalid_input'); end if;
  if not bcr_app.favorite_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if not p_going then
    delete from bcr_app.event_plans where user_id=account and tid=p_event;
  elsif not exists(select from bcr_app.event_plans where user_id=account and tid=p_event) then
    info:=bcr_app.event_info(p_event);
    if info is null then return bcr_app.event_plan_error('event_unavailable'); end if;
    if info->>'state'='finished' then return bcr_app.event_plan_error('event_finished'); end if;
    perform from bcr_app.users where user_id=account for update;
    select count(*) into n from bcr_app.event_plans p
      cross join lateral (select bcr_app.event_info(p.tid) i) x
      where p.user_id=account and coalesce(x.i->>'state','upcoming')<>'finished';
    if n>=50 then return bcr_app.event_plan_error('plans_full'); end if;
    insert into bcr_app.event_plans(user_id,tid) values(account,p_event) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true,'event',p_event,'going',p_going);
end $$;

-- 2. État du bouton sur la fiche du tournoi.
create function public.bcr_event_plan_v1(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if p_event is null then return bcr_app.event_plan_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'event',p_event,
    'going',exists(select from bcr_app.event_plans where user_id=account and tid=p_event));
end $$;

-- 3. Rappels de l'accueil : tournois enregistrés à venir ou en cours, puis tournois en cours où une fiche du compte
-- a un match publié. Triés par date de début.
create function public.bcr_home_events_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  mine text[];
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  mine:=bcr_app.my_profiles(account);
  return jsonb_build_object('ok',true,'today',today,'items',coalesce((
    select jsonb_agg(i||jsonb_build_object('source',src,
        'label',bcr_app.event_reminder_label((i->>'starts_on')::date,(i->>'ends_on')::date,today),
        'days_until',case when i->>'starts_on' is null then null else greatest((i->>'starts_on')::date-today,0) end)
      order by (i->>'starts_on')::date nulls last,i->>'title')
    from (select tid,min(src) src from (
        select tid,'plan' src from bcr_app.event_plans where user_id=account
        union all select distinct tournoi,'playing' from bcr_actif.participations
          where id_bcr=any(mine) and jour>=today-7) s group by tid) q,
      lateral (select bcr_app.event_info(q.tid) i) x
    where i is not null and i->>'state' in ('upcoming','ongoing')),'[]'));
end $$;

revoke all on function bcr_app.event_plan_error(text),bcr_app.event_reminder_label(date,date,date),
  public.bcr_event_plan_set_v1(uuid,boolean),public.bcr_event_plan_v1(uuid),public.bcr_home_events_v1()
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_event_plan_set_v1(uuid,boolean),public.bcr_event_plan_v1(uuid),
  public.bcr_home_events_v1() to authenticated;
