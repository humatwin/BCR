-- Migration 50 • BCR Photos : achat par un invité, sans compte (staging).
-- Demande du propriétaire, 2026-12-21 : « il faut que les utilisateurs puissent aller sur le site acheter des photos,
-- même les invités ». Le parcours des membres (47) ne change pas.
--
-- Principe : la fonction Edge bcr-stripe tire une clé aléatoire de 256 bits pour chaque caisse d'invité. La base n'en
-- garde que l'empreinte SHA-256. La clé revient à l'acheteur dans l'adresse de retour de Stripe
-- (/photos/<id>?achat=ok&cle=<clé>) : c'est son droit de téléchargement, valable 30 jours et 20 téléchargements.
-- Aucun courriel ni nom de l'invité n'est stocké par BCR (Stripe envoie le reçu).

do $$ begin
  if to_regclass('bcr_app.photo_orders') is null then raise exception 'Migration 47 requise' using errcode='55000'; end if;
  if exists(select from information_schema.columns where table_schema='bcr_app' and table_name='photo_orders'
    and column_name='guest_key') then raise exception 'Migration 50 déjà installée' using errcode='55000'; end if;
end $$;

-- Une commande appartient soit à un membre, soit à un invité (empreinte de sa clé), jamais aux deux.
alter table bcr_app.photo_orders alter column buyer_id drop not null;
alter table bcr_app.photo_orders
  add column guest_key bytea unique check(octet_length(guest_key)=32),
  add column guest_downloads integer not null default 0 check(guest_downloads between 0 and 1000),
  add constraint photo_orders_buyer check((buyer_id is null)<>(guest_key is null));
create index photo_orders_guest_recent on bcr_app.photo_orders(created_at) where buyer_id is null;

-- Réglages invités (ligne unique de 47) : ouverture, durée et nombre de téléchargements, plafond global de caisses.
alter table bcr_app.photo_sale_settings
  add column guest_enabled boolean not null default true,
  add column guest_days integer not null default 30 check(guest_days between 1 and 365),
  add column guest_downloads integer not null default 20 check(guest_downloads between 1 and 100),
  add column guest_checkouts_per_minute integer not null default 30 check(guest_checkouts_per_minute between 1 and 1000);

-- Clé d'invité : 64 caractères hexadécimaux, comparée par empreinte.
create function bcr_app.guest_key(p_key text) returns bytea
language sql immutable set search_path=pg_catalog as $$
  select case when p_key ~ '^[0-9a-f]{64}$' then sha256(convert_to(p_key,'UTF8')) end $$;

-- 1. Rôle serveur (fonction Edge) : ouvrir la commande d'un invité. Pas de session.
create function public.bcr_photo_guest_checkout_v1(p_media uuid,p_key_hash text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare o record; s bcr_app.photo_sale_settings; id uuid; fee integer; h bytea;
begin
  if p_media is null or p_key_hash is null or p_key_hash !~ '^[0-9a-f]{64}$'
    then return bcr_app.sale_error('invalid_input'); end if;
  h:=decode(p_key_hash,'hex');
  select * into s from bcr_app.photo_sale_settings where singleton;
  if not s.enabled or not s.guest_enabled then return bcr_app.sale_error('sales_closed'); end if;
  -- Plafond global : un robot ne peut pas ouvrir des caisses sans fin.
  perform pg_advisory_xact_lock(hashtextextended('bcr-photo-guest-checkout',0));
  if (select count(*) from bcr_app.photo_orders where buyer_id is null
      and created_at>clock_timestamp()-interval '1 minute')>=s.guest_checkouts_per_minute
    then return bcr_app.auth_error('rate_limited'); end if;
  select * into o from bcr_app.sale_offer(p_media);
  if not found then return bcr_app.sale_error('not_for_sale'); end if;
  fee:=(o.price*s.commission_bps+5000)/10000;
  insert into bcr_app.photo_orders(buyer_id,guest_key,media_id,seller_id,account_id,amount_cents,fee_cents,currency)
    values(null,h,p_media,o.seller,o.account,o.price,fee,s.currency) returning order_id into id;
  return jsonb_build_object('ok',true,'order_id',id,'amount_cents',o.price,'currency',s.currency);
end $$;

-- Photo encore visible au public (mêmes règles que le téléchargement de 47, branche non-auteur).
create function bcr_app.sale_visible(p_media uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select from bcr_app.media_files f where f.media_id=p_media and f.state='ready'
    and f.use_case in ('portfolio','player') and f.suspended_at is null
    and f.published_at is not null and f.published_at<=statement_timestamp()
    and (f.use_case<>'player' or exists(select from bcr_app.media_players t join bcr_app.directory d using(id_bcr)
      where t.media_id=p_media))) $$;

-- 2. Invité de retour de Stripe : état de sa commande (la page relit jusqu'à paid).
create function public.bcr_photo_guest_status_v1(p_media uuid,p_key text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare o bcr_app.photo_orders; s bcr_app.photo_sale_settings; h bytea:=bcr_app.guest_key(p_key);
begin
  if p_media is null or h is null then return bcr_app.sale_error('invalid_input'); end if;
  select * into s from bcr_app.photo_sale_settings where singleton;
  select * into o from bcr_app.photo_orders where guest_key=h and media_id=p_media;
  if not found then return bcr_app.sale_error('purchase_required'); end if;
  return jsonb_build_object('ok',true,'status',o.status,
    'expires_at',case when o.status='paid' then o.paid_at+make_interval(days=>s.guest_days) end,
    'downloads_left',case when o.status='paid' then greatest(s.guest_downloads-o.guest_downloads,0) end);
end $$;

-- 3. Téléchargement d'un invité : appelé par le service média sans session. Compte le téléchargement.
create function public.bcr_photo_guest_download_v1(p_media uuid,p_key text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare o bcr_app.photo_orders; s bcr_app.photo_sale_settings; f bcr_app.media_files; h bytea:=bcr_app.guest_key(p_key);
begin
  if p_media is null or h is null then return bcr_app.sale_error('invalid_input'); end if;
  select * into s from bcr_app.photo_sale_settings where singleton;
  select * into o from bcr_app.photo_orders where guest_key=h and media_id=p_media and status='paid' for update;
  if not found or o.paid_at+make_interval(days=>s.guest_days)<clock_timestamp()
    then return bcr_app.sale_error('purchase_required'); end if;
  if o.guest_downloads>=s.guest_downloads then return bcr_app.auth_error('rate_limited'); end if;
  if not bcr_app.sale_visible(p_media) then return bcr_app.auth_error('role_denied'); end if;
  select * into f from bcr_app.media_files where media_id=p_media;
  update bcr_app.photo_orders set guest_downloads=guest_downloads+1,updated_at=clock_timestamp()
    where order_id=o.order_id;
  return jsonb_build_object('ok',true,'path',bcr_app.original_key(p_media),'mime',f.mime,
    'filename','bcr-'||left(p_media::text,8)||'.jpg');
end $$;

revoke all on function bcr_app.guest_key(text),bcr_app.sale_visible(uuid) from public,anon,authenticated,service_role;
revoke all on function public.bcr_photo_guest_checkout_v1(uuid,text),public.bcr_photo_guest_status_v1(uuid,text),
  public.bcr_photo_guest_download_v1(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_photo_guest_checkout_v1(uuid,text) to service_role;
grant execute on function public.bcr_photo_guest_status_v1(uuid,text),public.bcr_photo_guest_download_v1(uuid,text)
  to anon,authenticated;
