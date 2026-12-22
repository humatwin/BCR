-- 54 • Achats Analyste dans l'app iPhone (StoreKit). Une transaction après 32 et 52.
--  Reprend le registre SQLite du service local BCR-analyst-service, sans sa partie Stripe (achat web non ouvert).
--  1. bcr_app.analyst_accounts reçoit un jeton aléatoire, transmis à Apple (appAccountToken) à la place du compte.
--  2. Reçus vérifiés par le service média (route /analyst/), seul à pouvoir écrire. Une révocation signée prime sur un rejeu.
--  3. Un rapport n'est débité qu'une fois. Ordre : illimité, forfait, essai gratuit, unité.
--  Tout est lié à analyst_accounts en cascade : bcr_account_delete_v1 (52) efface donc aussi ces lignes.
do $$ begin
  if to_regprocedure('public.bcr_analyst_access_v1(uuid,uuid)') is null
    or to_regprocedure('public.bcr_account_delete_v1()') is null
  then raise exception '54 exige 32 et 52' using errcode='55000'; end if;
  if to_regclass('bcr_app.analyst_receipts') is not null then raise exception '54 est déjà installée' using errcode='55000'; end if;
end $$;

alter table bcr_app.analyst_accounts add column token uuid not null default gen_random_uuid(),
  add constraint analyst_accounts_token unique(token);

-- Interrupteur : à faux, l'app cache les boutons d'achat. Les droits déjà payés restent valables.
create table bcr_app.analyst_settings (
  id boolean primary key default true check(id),
  selling boolean not null default true
);
insert into bcr_app.analyst_settings default values;

create table bcr_app.analyst_receipts (
  transaction_id text primary key check(transaction_id ~ '^[0-9]{1,40}$'),
  user_id uuid not null references bcr_app.analyst_accounts(user_id) on delete cascade,
  product text not null check(product in ('ca.bcrapp.analyst.single','ca.bcrapp.premium.monthly','ca.bcrapp.coach.monthly')),
  environment text not null check(environment in ('Production','Sandbox')),
  purchased_at timestamptz not null,
  expires_at timestamptz,
  signed_at timestamptz not null,
  revoked boolean not null,
  spent boolean not null default false,
  check((product='ca.bcrapp.analyst.single')=(expires_at is null)),
  check(not spent or expires_at is null)
);
create index analyst_receipts_owner on bcr_app.analyst_receipts(user_id,product);

-- source : 'admin', 'trial' ou le numéro de la transaction Apple.
create table bcr_app.analyst_reports (
  user_id uuid not null references bcr_app.analyst_accounts(user_id) on delete cascade,
  report uuid not null,
  source text not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key(user_id,report)
);
create index analyst_reports_source on bcr_app.analyst_reports(user_id,source);

alter table bcr_app.analyst_settings enable row level security;
alter table bcr_app.analyst_receipts enable row level security;
alter table bcr_app.analyst_reports enable row level security;
revoke all on bcr_app.analyst_settings,bcr_app.analyst_receipts,bcr_app.analyst_reports
  from public,anon,authenticated,service_role;

-- Abonnement en cours. Coachs / Parents l'emporte pendant un changement de forfait.
create function bcr_app.analyst_plan(account uuid) returns bcr_app.analyst_receipts
language sql stable set search_path=pg_catalog as $$
  select * from bcr_app.analyst_receipts where user_id=account and not revoked and expires_at>clock_timestamp()
    order by product='ca.bcrapp.coach.monthly' desc,expires_at desc limit 1
$$;

-- Même forme que AnalystAccess dans l'app. Aucun numéro de transaction n'en sort.
create function bcr_app.analyst_state(account uuid) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare a bcr_app.analyst_accounts; p bcr_app.analyst_receipts; coach boolean; unlimited boolean;
begin
  select * into strict a from bcr_app.analyst_accounts where user_id=account;
  p:=bcr_app.analyst_plan(account);
  coach:=p.product='ca.bcrapp.coach.monthly';
  unlimited:=bcr_app.analyst_unlimited(account);
  return jsonb_build_object('ok',true,'token',a.token,'free',a.trial_report is null,'unlimited',unlimited,
    'store',not unlimited and coalesce((select selling from bcr_app.analyst_settings),false),
    'credits',(select count(*) from bcr_app.analyst_receipts where user_id=account
      and product='ca.bcrapp.analyst.single' and not revoked and not spent),
    'member',p.transaction_id is not null,'appleMember',p.transaction_id is not null,
    'plan',case when coach then 'coach' when p.transaction_id is not null then 'monthly' end,
    'remaining',case when p.transaction_id is null or coach then 0 else greatest(0,5-(select count(*)
      from bcr_app.analyst_reports where user_id=account and source=p.transaction_id)) end,
    'expires',(extract(epoch from p.expires_at)*1000)::bigint);
end $$;

-- Droits de l'appelant, et débit d'un rapport si p_report est fourni. Rejouer le même rapport ne coûte rien.
-- p_source dit ce que l'app a annoncé : une unité payée n'est jamais dépensée si l'app annonçait autre chose.
create function public.bcr_analyst_wallet_v1(p_report uuid default null,p_source text default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); a bcr_app.analyst_accounts; s jsonb; paid text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not exists(select from bcr_app.account_settings where user_id=account and blocked_at is null)
    then return bcr_app.auth_error('onboarding_required'); end if;
  if p_report is null and p_source is not null or p_source not in ('included','trial','credit')
    then return bcr_app.auth_error('invalid_input'); end if;
  insert into bcr_app.analyst_accounts(user_id) values(account) on conflict do nothing;
  if p_report is null then return bcr_app.analyst_state(account); end if;

  -- Un seul débit à la fois par compte, y compris depuis deux appareils.
  select * into strict a from bcr_app.analyst_accounts where user_id=account for update;
  if a.trial_report=p_report or exists(select from bcr_app.analyst_reports where user_id=account and report=p_report)
    then return bcr_app.analyst_state(account); end if;
  s:=bcr_app.analyst_state(account);
  if (s->>'unlimited')::boolean then paid:='admin';
  elsif s->>'plan'='coach' or (s->>'remaining')::int>0 then paid:=(bcr_app.analyst_plan(account)).transaction_id;
  elsif a.trial_report is null then
    paid:='trial';
    update bcr_app.analyst_accounts set trial_report=p_report where user_id=account;
  elsif p_source='credit' then
    update bcr_app.analyst_receipts set spent=true where transaction_id=(select transaction_id from bcr_app.analyst_receipts
      where user_id=account and product='ca.bcrapp.analyst.single' and not revoked and not spent
      order by purchased_at,transaction_id limit 1) returning transaction_id into paid;
  end if;
  if paid is null then return jsonb_build_object('ok',false,'code','exhausted','message',jsonb_build_object(
    'fr','Aucune analyse disponible.','en','No analysis available.')); end if;
  insert into bcr_app.analyst_reports(user_id,report,source) values(account,p_report,paid);
  return bcr_app.analyst_state(account);
end $$;

-- Réservée au service média, après vérification de la signature d'Apple. Dates en millisecondes, comme chez Apple.
-- p_tx : transactionId, productId, appAccountToken, purchaseDate, expiresDate, signedDate, revoked, environment.
create function public.bcr_analyst_record_v1(p_tx jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid; tx text:=p_tx->>'transactionId'; old bcr_app.analyst_receipts;
begin
  select user_id into account from bcr_app.analyst_accounts where token=(p_tx->>'appAccountToken')::uuid for update;
  -- Compte supprimé depuis l'achat : plus personne à qui donner le droit.
  if not found then return jsonb_build_object('ok',false,'code','unknown_account'); end if;
  select * into old from bcr_app.analyst_receipts where transaction_id=tx;
  if found and (old.user_id<>account or old.product<>p_tx->>'productId')
    then return jsonb_build_object('ok',false,'code','conflict'); end if;
  insert into bcr_app.analyst_receipts as r(transaction_id,user_id,product,environment,purchased_at,expires_at,signed_at,revoked)
    values(tx,account,p_tx->>'productId',p_tx->>'environment',
      to_timestamp((p_tx->>'purchaseDate')::bigint/1000.0),to_timestamp((p_tx->>'expiresDate')::bigint/1000.0),
      to_timestamp((p_tx->>'signedDate')::bigint/1000.0),(p_tx->>'revoked')::boolean)
    on conflict(transaction_id) do update set signed_at=excluded.signed_at,revoked=excluded.revoked,expires_at=excluded.expires_at
      where excluded.signed_at>r.signed_at or (excluded.signed_at=r.signed_at and excluded.revoked);
  return jsonb_build_object('ok',true);
end $$;

revoke all on function bcr_app.analyst_plan(uuid),bcr_app.analyst_state(uuid),
  public.bcr_analyst_wallet_v1(uuid,text),public.bcr_analyst_record_v1(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.bcr_analyst_wallet_v1(uuid,text) to authenticated;
grant execute on function public.bcr_analyst_record_v1(jsonb) to service_role;
