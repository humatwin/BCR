-- 47 • BCR Photos : vente des photos sans filigrane avec Stripe Connect. Une transaction après 13, 16 et 28.
-- Demande du propriétaire le 2026-12-21 : « je veux que ce soit les photographes qui paient Stripe ».
--  1. Chaque photographe ouvre son propre compte Stripe (Accounts v2, inscription hébergée par Stripe,
--     tableau de bord Stripe complet). Frais Stripe et pertes (remboursements, litiges) à la charge du compte
--     du photographe : defaults.responsibilities.fees_collector = losses_collector = 'stripe'.
--  2. Charges directes : le paiement est créé sur le compte du photographe (en-tête Stripe-Account),
--     BCR prélève sa commission par application_fee_amount. BCR ne touche jamais au reste.
--  3. Le photographe fixe le prix de chacune de ses photos publiées, entre le plancher et le plafond réglés ici.
--  4. Après paiement confirmé par le webhook signé, l'acheteur télécharge la photo sans logo, rendue à la demande
--     par le service média depuis l'original (métadonnées retirées). Aucune copie supplémentaire n'est stockée.
--  5. Remboursement ou litige : l'accès au fichier est retiré. Photo retirée, suspendue ou masquée : plus de vente
--     ni de téléchargement.
-- Mode test Stripe sur staging seulement. Aucun cron. Aucune clé dans la base : les secrets restent dans la fonction Edge.
do $$ begin
  if to_regprocedure('public.bcr_media_public_v1(uuid,text)') is null or to_regclass('bcr_app.media_files') is null
  then raise exception 'Les migrations 12 et 13 doivent être installées avant 47' using errcode='55000'; end if;
  if to_regclass('bcr_app.photo_orders') is not null then raise exception '47 est déjà installée' using errcode='55000'; end if;
end $$;

-- Réglages. La commission est en points de base (1000 = 10 %), calculée sur le prix payé par l'acheteur.
create table bcr_app.photo_sale_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  commission_bps integer not null check(commission_bps between 0 and 5000),
  min_price_cents integer not null check(min_price_cents>=100),
  max_price_cents integer not null check(max_price_cents<=100000),
  currency text not null default 'cad' check(currency='cad'),
  updated_at timestamptz not null default clock_timestamp(),
  check(min_price_cents<=max_price_cents)
);
-- Choix du propriétaire le 2026-12-21 : prix fixé par le photographe (plancher 3 $, plafond 100 $), commission BCR 10 %.
insert into bcr_app.photo_sale_settings(enabled,commission_bps,min_price_cents,max_price_cents)
  values(true,1000,300,10000);

-- Compte Stripe connecté d'un photographe. L'identifiant acct_ n'est jamais renvoyé au client.
create table bcr_app.stripe_accounts (
  user_id uuid primary key references bcr_app.users,
  account_id text not null unique check(account_id ~ '^acct_[A-Za-z0-9]{8,64}$'),
  charges_ready boolean not null default false,
  payouts_ready boolean not null default false,
  requirements text not null default 'currently_due'
    check(requirements in ('none','eventually_due','currently_due','past_due')),
  created_at timestamptz not null default clock_timestamp(),
  synced_at timestamptz
);

create table bcr_app.photo_prices (
  media_id uuid primary key references bcr_app.media,
  price_cents integer not null check(price_cents between 100 and 100000),
  updated_at timestamptz not null default clock_timestamp()
);

-- Une commande par passage à la caisse. Les montants sont figés à la création.
create table bcr_app.photo_orders (
  order_id uuid primary key default gen_random_uuid(),
  buyer_id uuid not null references bcr_app.users,
  media_id uuid not null references bcr_app.media,
  seller_id uuid not null references bcr_app.users,
  account_id text not null,
  amount_cents integer not null check(amount_cents between 100 and 100000),
  fee_cents integer not null check(fee_cents>=0),
  currency text not null check(currency='cad'),
  status text not null default 'pending'
    check(status in ('pending','paid','failed','expired','refunded','disputed')),
  checkout_session text unique check(checkout_session ~ '^cs_[A-Za-z0-9_]{8,200}$'),
  payment_intent text check(payment_intent ~ '^pi_[A-Za-z0-9_]{8,200}$'),
  created_at timestamptz not null default clock_timestamp(),
  paid_at timestamptz,
  updated_at timestamptz not null default clock_timestamp(),
  check(fee_cents<amount_cents),
  check(buyer_id<>seller_id),
  check((status='paid')<=(paid_at is not null))
);
-- Un seul achat payé par acheteur et photo, une seule caisse ouverte à la fois.
create unique index photo_orders_paid on bcr_app.photo_orders(buyer_id,media_id) where status='paid';
create unique index photo_orders_open on bcr_app.photo_orders(buyer_id,media_id) where status='pending';
create index photo_orders_by_buyer on bcr_app.photo_orders(buyer_id,created_at desc);
create index photo_orders_by_seller on bcr_app.photo_orders(seller_id,created_at desc);
create index photo_orders_by_intent on bcr_app.photo_orders(payment_intent) where payment_intent is not null;

-- Événements Stripe déjà traités : un webhook rejoué ne change rien.
create table bcr_app.stripe_events (
  event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9_]{8,200}$'),
  type text not null,
  received_at timestamptz not null default clock_timestamp()
);

alter table bcr_app.photo_sale_settings enable row level security;
alter table bcr_app.stripe_accounts enable row level security;
alter table bcr_app.photo_prices enable row level security;
alter table bcr_app.photo_orders enable row level security;
alter table bcr_app.stripe_events enable row level security;
revoke all on bcr_app.photo_sale_settings,bcr_app.stripe_accounts,bcr_app.photo_prices,
  bcr_app.photo_orders,bcr_app.stripe_events from public,anon,authenticated,service_role;

create function bcr_app.sale_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('sales_closed','La vente de photos n''est pas ouverte.','Photo sales are not open.'),
    ('photographer_required','Réservé aux photographes ayant signé le contrat en vigueur.',
      'Only for photographers who signed the current contract.'),
    ('stripe_not_ready','Termine ton inscription Stripe pour vendre tes photos.',
      'Finish your Stripe onboarding to sell your photos.'),
    ('price_out_of_range','Prix hors des limites permises.','Price outside the allowed range.'),
    ('not_for_sale','Cette photo n''est pas en vente.','This photo is not for sale.'),
    ('own_photo','Tu ne peux pas acheter ta propre photo.','You cannot buy your own photo.'),
    ('already_purchased','Tu as déjà acheté cette photo.','You already bought this photo.'),
    ('purchase_required','Achète la photo pour la télécharger sans logo.','Buy the photo to download it without the logo.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Photographe au contrat en vigueur (même règle que le dépôt).
create function bcr_app.sale_photographer(account uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
  select coalesce(bcr_app.media_allowed(account,'photographer',(select contract_version from bcr_app.user_roles
    where user_id=account and role='photographer')),false) $$;

-- Une photo est vendable si elle est visible par un invité (13), non suspendue, déposée par un photographe,
-- qu'elle a un prix et que le compte Stripe du photographe accepte les paiements.
create function bcr_app.sale_offer(p_media uuid) returns table(seller uuid,account text,price integer)
language sql stable set search_path=pg_catalog as $$
  select m.author_id,a.account_id,p.price_cents
  from bcr_app.media m
  join bcr_app.media_files f using(media_id)
  join bcr_app.photo_prices p using(media_id)
  join bcr_app.stripe_accounts a on a.user_id=m.author_id and a.charges_ready
  join bcr_app.photo_sale_settings s on s.singleton and s.enabled
  where m.media_id=p_media and m.author_role='photographer'
    and f.state='ready' and f.use_case in ('portfolio','player') and f.suspended_at is null
    and f.published_at<=statement_timestamp()
    and (f.use_case<>'player' or exists(
      select from bcr_app.media_players t join bcr_app.directory d using(id_bcr) where t.media_id=f.media_id))
    and p.price_cents between s.min_price_cents and s.max_price_cents $$;

-- 1. État de vente du photographe connecté.
create function public.bcr_stripe_account_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); a bcr_app.stripe_accounts; s bcr_app.photo_sale_settings;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.sale_photographer(account) then return bcr_app.sale_error('photographer_required'); end if;
  select * into s from bcr_app.photo_sale_settings where singleton;
  select * into a from bcr_app.stripe_accounts where user_id=account;
  return jsonb_build_object('ok',true,'user_id',account,'sales_open',s.enabled,
    'connected',a.user_id is not null,'charges_ready',coalesce(a.charges_ready,false),
    'payouts_ready',coalesce(a.payouts_ready,false),'requirements',a.requirements,
    'commission_percent',s.commission_bps/100.0,'min_price_cents',s.min_price_cents,
    'max_price_cents',s.max_price_cents,'currency',s.currency);
end $$;

-- 2. Rôle serveur : compte Stripe d'un utilisateur, création et synchronisation.
create function public.bcr_stripe_account_get_v1(p_user uuid) returns jsonb
language sql stable security definer set search_path=pg_catalog as $$
  select coalesce((select jsonb_build_object('ok',true,'account_id',account_id)
    from bcr_app.stripe_accounts where user_id=p_user),jsonb_build_object('ok',true,'account_id',null)) $$;

create function public.bcr_stripe_account_save_v1(p_user uuid,p_account text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare existing text;
begin
  if p_user is null or p_account is null or p_account !~ '^acct_[A-Za-z0-9]{8,64}$'
    or not bcr_app.sale_photographer(p_user) then return bcr_app.auth_error('invalid_input'); end if;
  insert into bcr_app.stripe_accounts(user_id,account_id) values(p_user,p_account)
    on conflict(user_id) do nothing;
  select account_id into existing from bcr_app.stripe_accounts where user_id=p_user;
  -- Deux demandes simultanées : la première gagne, la fonction Edge réutilise le compte enregistré.
  return jsonb_build_object('ok',true,'account_id',existing,'created',existing=p_account);
end $$;

create function public.bcr_stripe_account_sync_v1(p_account text,p_charges boolean,p_payouts boolean,p_requirements text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
  if p_charges is null or p_payouts is null
    or p_requirements not in ('none','eventually_due','currently_due','past_due')
    then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.stripe_accounts set charges_ready=p_charges,payouts_ready=p_payouts,
    requirements=p_requirements,synced_at=clock_timestamp() where account_id=p_account;
  if not found then return bcr_app.auth_error('invalid_input'); end if;
  return jsonb_build_object('ok',true);
end $$;

-- 3. Le photographe fixe ou retire le prix d'une de ses photos. p_price_cents null retire la photo de la vente.
create function public.bcr_photo_price_set_v1(p_media uuid,p_price_cents integer default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); s bcr_app.photo_sale_settings; purpose text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_media is null then return bcr_app.sale_error('invalid_input'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if not bcr_app.sale_photographer(account) then return bcr_app.sale_error('photographer_required'); end if;
  select f.use_case into purpose from bcr_app.media m join bcr_app.media_files f using(media_id)
    where m.media_id=p_media and m.author_id=account and m.author_role='photographer'
      and f.state in ('uploaded','ready') for update of f;
  if not found or purpose not in ('portfolio','player') then return bcr_app.auth_error('role_denied'); end if;
  if p_price_cents is null then
    delete from bcr_app.photo_prices where media_id=p_media;
    return jsonb_build_object('ok',true,'for_sale',false);
  end if;
  select * into s from bcr_app.photo_sale_settings where singleton;
  if not s.enabled then return bcr_app.sale_error('sales_closed'); end if;
  if p_price_cents not between s.min_price_cents and s.max_price_cents
    then return bcr_app.sale_error('price_out_of_range'); end if;
  insert into bcr_app.photo_prices(media_id,price_cents) values(p_media,p_price_cents)
    on conflict(media_id) do update set price_cents=excluded.price_cents,updated_at=clock_timestamp();
  return jsonb_build_object('ok',true,'for_sale',true,'price_cents',p_price_cents,'currency',s.currency,
    'charges_ready',coalesce((select charges_ready from bcr_app.stripe_accounts where user_id=account),false));
end $$;

-- 4. Offre d'une photo, lisible par un invité. Indique si le membre connecté l'a déjà achetée.
create function public.bcr_photo_offer_v1(p_media uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); o record;
begin
  if p_media is null then return bcr_app.auth_error('invalid_input'); end if;
  select * into o from bcr_app.sale_offer(p_media);
  if not found then return jsonb_build_object('ok',true,'for_sale',false,
    'purchased',account is not null and exists(select from bcr_app.photo_orders
      where buyer_id=account and media_id=p_media and status='paid')); end if;
  return jsonb_build_object('ok',true,'for_sale',true,'price_cents',o.price,
    'currency',(select currency from bcr_app.photo_sale_settings where singleton),
    'own',coalesce(account=o.seller,false),
    'purchased',account is not null and exists(select from bcr_app.photo_orders
      where buyer_id=account and media_id=p_media and status='paid'));
end $$;

-- 5. Ouvrir une commande (avant la caisse Stripe). Une caisse non terminée est remplacée par la nouvelle.
create function public.bcr_photo_checkout_v1(p_media uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); o record; s bcr_app.photo_sale_settings; id uuid; fee integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_media is null then return bcr_app.sale_error('invalid_input'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select * into s from bcr_app.photo_sale_settings where singleton;
  if not s.enabled then return bcr_app.sale_error('sales_closed'); end if;
  perform pg_advisory_xact_lock(hashtextextended('bcr-photo-order:'||account||':'||p_media,0));
  select * into o from bcr_app.sale_offer(p_media);
  if not found then return bcr_app.sale_error('not_for_sale'); end if;
  if o.seller=account then return bcr_app.sale_error('own_photo'); end if;
  if exists(select from bcr_app.photo_orders where buyer_id=account and media_id=p_media and status='paid')
    then return bcr_app.sale_error('already_purchased'); end if;
  update bcr_app.photo_orders set status='expired',updated_at=clock_timestamp()
    where buyer_id=account and media_id=p_media and status='pending';
  fee:=(o.price*s.commission_bps+5000)/10000;
  insert into bcr_app.photo_orders(buyer_id,media_id,seller_id,account_id,amount_cents,fee_cents,currency)
    values(account,p_media,o.seller,o.account,o.price,fee,s.currency) returning order_id into id;
  return jsonb_build_object('ok',true,'order_id',id,'amount_cents',o.price,'currency',s.currency);
end $$;

-- 6. Rôle serveur : données de la caisse, puis rattachement de la session Checkout.
create function public.bcr_photo_order_stripe_v1(p_order uuid) returns jsonb
language sql stable security definer set search_path=pg_catalog as $$
  select coalesce((select jsonb_build_object('ok',true,'order_id',order_id,'buyer_id',buyer_id,'media_id',media_id,
      'account_id',account_id,'amount_cents',amount_cents,'fee_cents',fee_cents,'currency',currency)
    from bcr_app.photo_orders where order_id=p_order and status='pending' and checkout_session is null),
    bcr_app.auth_error('invalid_input')) $$;

create function public.bcr_photo_order_session_v1(p_order uuid,p_session text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if p_session !~ '^cs_[A-Za-z0-9_]{8,200}$' then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.photo_orders set checkout_session=p_session,updated_at=clock_timestamp()
    where order_id=p_order and status='pending' and checkout_session is null;
  if not found then return bcr_app.auth_error('invalid_input'); end if;
  return jsonb_build_object('ok',true);
end $$;

-- 7. Rôle serveur : événement Stripe vérifié par la fonction Edge (signature). Idempotent.
--    p_status : paid, failed, expired (par session Checkout) ; refunded, disputed (par PaymentIntent).
create function public.bcr_stripe_event_v1(p_event text,p_type text,p_status text,p_account text,
  p_session text default null,p_intent text default null,p_amount integer default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare o bcr_app.photo_orders;
begin
  if p_event !~ '^evt_[A-Za-z0-9_]{8,200}$' or p_type is null or length(p_type)>100
    or p_status not in ('paid','failed','expired','refunded','disputed')
    then return bcr_app.auth_error('invalid_input'); end if;
  insert into bcr_app.stripe_events(event_id,type) values(p_event,p_type) on conflict do nothing;
  if not found then return jsonb_build_object('ok',true,'duplicate',true); end if;
  if p_status in ('paid','failed','expired') then
    select * into o from bcr_app.photo_orders where checkout_session=p_session for update;
  else
    select * into o from bcr_app.photo_orders where payment_intent=p_intent for update;
  end if;
  -- Commande inconnue (autre usage du compte) ou compte différent : ignorée et tracée.
  if not found or o.account_id is distinct from p_account then
    raise log '%',jsonb_build_object('event','bcr.stripe.ignored','type',p_type);
    return jsonb_build_object('ok',true,'ignored',true);
  end if;
  if p_status='paid' then
    if o.status not in ('pending','expired','failed') or p_amount is distinct from o.amount_cents
      or p_intent !~ '^pi_[A-Za-z0-9_]{8,200}$' then
      raise log '%',jsonb_build_object('event','bcr.stripe.mismatch','order',o.order_id);
      return jsonb_build_object('ok',true,'ignored',true);
    end if;
    -- Un autre paiement de la même photo par le même acheteur est déjà réglé : à rembourser à la main.
    if exists(select from bcr_app.photo_orders where buyer_id=o.buyer_id and media_id=o.media_id
      and status='paid' and order_id<>o.order_id) then
      update bcr_app.photo_orders set status='failed',payment_intent=p_intent,updated_at=clock_timestamp()
        where order_id=o.order_id;
      raise log '%',jsonb_build_object('event','bcr.stripe.double_payment','order',o.order_id);
      return jsonb_build_object('ok',true,'state','failed','refund_needed',true);
    end if;
    update bcr_app.photo_orders set status='paid',payment_intent=p_intent,paid_at=clock_timestamp(),
      updated_at=clock_timestamp() where order_id=o.order_id;
  elsif p_status in ('failed','expired') then
    if o.status<>'pending' then return jsonb_build_object('ok',true,'state',o.status); end if;
    update bcr_app.photo_orders set status=p_status,updated_at=clock_timestamp() where order_id=o.order_id;
  else
    if o.status<>'paid' and not (o.status='refunded' and p_status='disputed') then
      return jsonb_build_object('ok',true,'state',o.status); end if;
    update bcr_app.photo_orders set status=p_status,updated_at=clock_timestamp() where order_id=o.order_id;
  end if;
  return jsonb_build_object('ok',true,'state',p_status,'order_id',o.order_id);
end $$;

-- 8. Téléchargement sans logo : appelé par le service média avec le JWT de l'acheteur.
--    La photo doit être encore visible et non suspendue ; l'auteur peut aussi télécharger sa propre photo.
create function public.bcr_photo_download_v1(p_media uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); f bcr_app.media_files; author uuid;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_media is null then return bcr_app.auth_error('invalid_input'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select m.author_id into author from bcr_app.media m where m.media_id=p_media;
  select * into f from bcr_app.media_files where media_id=p_media;
  if not found or f.state<>'ready' or f.use_case not in ('portfolio','player') or f.suspended_at is not null
    or (author<>account and (f.published_at is null or f.published_at>statement_timestamp()
      or (f.use_case='player' and not exists(select from bcr_app.media_players t join bcr_app.directory d using(id_bcr)
        where t.media_id=p_media))))
    then return bcr_app.auth_error('role_denied'); end if;
  if author<>account and not exists(select from bcr_app.photo_orders
      where buyer_id=account and media_id=p_media and status='paid')
    then return bcr_app.sale_error('purchase_required'); end if;
  return jsonb_build_object('ok',true,'path',bcr_app.original_key(p_media),'mime',f.mime,
    'filename','bcr-'||left(p_media::text,8)||'.jpg');
end $$;

-- 9. Historiques : achats de l'acheteur, ventes du photographe.
create function public.bcr_photo_purchases_v1(p_limit int default 20,p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.auth_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('order_id',order_id,'media_id',media_id,'status',status,
      'amount_cents',amount_cents,'currency',currency,'created_at',created_at,'paid_at',paid_at)
      order by created_at desc),'[]') into result
    from (select * from bcr_app.photo_orders where buyer_id=account and status in ('paid','refunded','disputed')
      order by created_at desc limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_photo_sales_v1(p_limit int default 20,p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb; totals jsonb;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.auth_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('order_id',order_id,'media_id',media_id,'status',status,
      'amount_cents',amount_cents,'bcr_fee_cents',fee_cents,'currency',currency,'paid_at',paid_at)
      order by paid_at desc),'[]') into result
    from (select * from bcr_app.photo_orders where seller_id=account and status in ('paid','refunded','disputed')
      order by paid_at desc limit p_limit offset p_offset) x;
  select jsonb_build_object('sales',count(*),'gross_cents',coalesce(sum(amount_cents),0),
      'bcr_fee_cents',coalesce(sum(fee_cents),0))
    into totals from bcr_app.photo_orders where seller_id=account and status='paid';
  -- Les frais Stripe sont prélevés sur le compte du photographe et visibles dans son tableau de bord Stripe.
  return jsonb_build_object('ok',true,'items',result,'totals',totals);
end $$;

revoke all on function bcr_app.sale_error(text),bcr_app.sale_photographer(uuid),bcr_app.sale_offer(uuid)
  from public,anon,authenticated,service_role;
revoke all on function public.bcr_stripe_account_v1(),public.bcr_stripe_account_get_v1(uuid),
  public.bcr_stripe_account_save_v1(uuid,text),public.bcr_stripe_account_sync_v1(text,boolean,boolean,text),
  public.bcr_photo_price_set_v1(uuid,integer),public.bcr_photo_offer_v1(uuid),public.bcr_photo_checkout_v1(uuid),
  public.bcr_photo_order_stripe_v1(uuid),public.bcr_photo_order_session_v1(uuid,text),
  public.bcr_stripe_event_v1(text,text,text,text,text,text,integer),public.bcr_photo_download_v1(uuid),
  public.bcr_photo_purchases_v1(int,int),public.bcr_photo_sales_v1(int,int)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_photo_offer_v1(uuid) to anon,authenticated;
grant execute on function public.bcr_stripe_account_v1(),public.bcr_photo_price_set_v1(uuid,integer),
  public.bcr_photo_checkout_v1(uuid),public.bcr_photo_download_v1(uuid),
  public.bcr_photo_purchases_v1(int,int),public.bcr_photo_sales_v1(int,int) to authenticated;
grant execute on function public.bcr_stripe_account_get_v1(uuid),public.bcr_stripe_account_save_v1(uuid,text),
  public.bcr_stripe_account_sync_v1(text,boolean,boolean,text),public.bcr_photo_order_stripe_v1(uuid),
  public.bcr_photo_order_session_v1(uuid,text),public.bcr_stripe_event_v1(text,text,text,text,text,text,integer)
  to service_role;
