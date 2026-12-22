-- 56 • TPS, TVH et TVQ en plus des tarifs de BCR (commission et Photographe Pro). Désactivé à l'installation.
--  1. photo_sale_settings.tax_enabled : interrupteur, refusé sans les numéros de TPS et de TVQ de BCR.
--  2. Le taux suit la province du photographe, client de BCR. Aucune taxe n'est ajoutée au prix payé par l'acheteur.
--  3. Commission : taxes calculées par BCR, figées dans la commande. TPS et TVQ sont arrondies séparément.
--  4. Photographe Pro : taux Stripe manuels (gratuits), jamais Stripe Tax (0,5 % par transaction).
--  Tant que tax_enabled est faux : mêmes montants et mêmes refus qu'avant.
do $$ begin
  if to_regclass('bcr_photo_web.plans') is null or to_regprocedure('public.bcr_account_delete_v1()') is null
    or to_regprocedure('public.bcr_photo_guest_checkout_v1(uuid,text)') is null
  then raise exception '56 exige 50, 52 et la formule Pro' using errcode='55000'; end if;
  if to_regclass('bcr_app.tax_rates') is not null then raise exception '56 est déjà installée' using errcode='55000'; end if;
end $$;

alter table bcr_app.photo_sale_settings
  add column tax_enabled boolean not null default false,
  add column gst_number text check(gst_number ~ '^[0-9]{9} RT[0-9]{4}$'),
  add column qst_number text check(qst_number ~ '^[0-9]{10} TQ[0-9]{4}$'),
  add constraint photo_sale_settings_tax check(not tax_enabled or (gst_number is not null and qst_number is not null));

-- Taux en cent-millièmes (9975 = 9,975 %), en vigueur depuis le 2025-04-01 (canada.ca, Revenu Québec).
-- gst : TPS, ou TVH dans les provinces harmonisées. Les taxes provinciales de C.-B., Sask. et Man. ne sont pas couvertes.
-- stripe_gst, stripe_qst : taux manuels créés dans le compte Stripe de BCR à l'activation, pour Photographe Pro.
create table bcr_app.tax_rates (
  province text primary key check(province in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')),
  gst integer not null check(gst between 0 and 20000),
  qst integer not null default 0 check(qst between 0 and 20000),
  stripe_gst text check(stripe_gst ~ '^txr_[A-Za-z0-9]{8,64}$'),
  stripe_qst text check(stripe_qst ~ '^txr_[A-Za-z0-9]{8,64}$')
);
insert into bcr_app.tax_rates(province,gst,qst) values
  ('AB',5000,0),('BC',5000,0),('MB',5000,0),('NT',5000,0),('NU',5000,0),('SK',5000,0),('YT',5000,0),
  ('QC',5000,9975),('ON',13000,0),('NS',14000,0),('NB',15000,0),('NL',15000,0),('PE',15000,0);

-- Province déclarée par le photographe. Effacée avec le compte.
create table bcr_app.photographer_tax (
  user_id uuid primary key references bcr_app.users on delete cascade,
  province text not null references bcr_app.tax_rates,
  updated_at timestamptz not null default clock_timestamp()
);
alter table bcr_app.tax_rates enable row level security;
alter table bcr_app.photographer_tax enable row level security;
revoke all on bcr_app.tax_rates,bcr_app.photographer_tax from public,anon,authenticated,service_role;

-- Taxes de la commission, figées à la création de la commande. fee_cents reste la commission avant taxes.
alter table bcr_app.photo_orders
  add column fee_gst_cents integer not null default 0 check(fee_gst_cents>=0),
  add column fee_qst_cents integer not null default 0 check(fee_qst_cents>=0),
  add constraint photo_orders_fee_tax check(fee_cents+fee_gst_cents+fee_qst_cents<amount_cents);

-- La province manquante est déjà refusée par sale_offer ; ce contrôle couvre toute autre insertion.
create or replace function bcr_photo_web.order_fee() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare r bcr_app.tax_rates;
begin
  if exists(select from bcr_photo_web.plans where photographer=new.seller_id and paid_until>clock_timestamp()) then
    new.fee_cents:=(new.amount_cents*600+5000)/10000;
  end if;
  if (select tax_enabled from bcr_app.photo_sale_settings where singleton) then
    select t.* into r from bcr_app.photographer_tax p join bcr_app.tax_rates t using(province) where p.user_id=new.seller_id;
    if not found then raise exception 'Province du photographe manquante' using errcode='23514'; end if;
    new.fee_gst_cents:=(new.fee_cents*r.gst+50000)/100000;
    new.fee_qst_cents:=(new.fee_cents*r.qst+50000)/100000;
  end if;
  return new;
end $$;

-- Photographe : déclarer sa province. Elle ne change pas pendant un abonnement payé et taxé.
create function public.bcr_photo_tax_province_v1(p_province text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if not bcr_app.sale_photographer(account) then return bcr_app.sale_error('photographer_required'); end if;
  if p_province is null or not exists(select from bcr_app.tax_rates where province=p_province)
    then return bcr_app.auth_error('invalid_input'); end if;
  if (select tax_enabled from bcr_app.photo_sale_settings where singleton)
    and exists(select from bcr_photo_web.plans where photographer=account and paid_until>clock_timestamp())
    and exists(select from bcr_app.photographer_tax where user_id=account and province<>p_province)
    then return bcr_app.sale_error('plan_active'); end if;
  insert into bcr_app.photographer_tax(user_id,province) values(account,p_province)
    on conflict(user_id) do update set province=excluded.province,updated_at=clock_timestamp();
  return jsonb_build_object('ok',true,'province',p_province);
end $$;

-- Serveur : taux Stripe à appliquer à un nouvel abonnement Photographe Pro.
create function public.bcr_web_tax_v1(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare r bcr_app.tax_rates;
begin
  if not (select tax_enabled from bcr_app.photo_sale_settings where singleton)
    then return jsonb_build_object('ok',true,'rates','[]'::jsonb); end if;
  select t.* into r from bcr_app.photographer_tax p join bcr_app.tax_rates t using(province) where p.user_id=p_user;
  if not found then return bcr_app.sale_error('tax_province_required'); end if;
  if r.stripe_gst is null or (r.qst>0 and r.stripe_qst is null)
    then raise exception 'Taux Stripe manquant pour %',r.province using errcode='55000'; end if;
  return jsonb_build_object('ok',true,'rates',case when r.qst>0
    then jsonb_build_array(r.stripe_gst,r.stripe_qst) else jsonb_build_array(r.stripe_gst) end);
end $$;

-- Ajouts exacts dans les fonctions existantes : l'installation s'arrête si leur texte a changé.
do $$ declare item record; body text; begin
  for item in select * from (values
    ('bcr_app.sale_error(text)',
     '(''own_photo'',',
     '(''tax_province_required'',''Indique ta province pour calculer les taxes.'',''Enter your province to calculate taxes.''),
    (''plan_active'',''Ta province ne peut pas changer pendant un abonnement payé.'',
      ''Your province cannot change during a paid subscription.''),
    (''own_photo'','),
    ('bcr_app.sale_offer(uuid)',
     'join bcr_app.photo_sale_settings s on s.singleton and s.enabled',
     'join bcr_app.photo_sale_settings s on s.singleton and s.enabled
    and (not s.tax_enabled or exists(select from bcr_app.photographer_tax x where x.user_id=m.author_id))'),
    ('public.bcr_photo_order_stripe_v1(uuid)',
     '''fee_cents'',fee_cents,','''fee_cents'',fee_cents,''fee_tax_cents'',fee_gst_cents+fee_qst_cents,'),
    ('public.bcr_photo_sales_v1(integer,integer)',
     '''bcr_fee_cents'',fee_cents,',
     '''bcr_fee_cents'',fee_cents,''bcr_fee_gst_cents'',fee_gst_cents,''bcr_fee_qst_cents'',fee_qst_cents,'),
    ('public.bcr_photo_sales_v1(integer,integer)',
     '''bcr_fee_cents'',coalesce(sum(fee_cents),0)',
     '''bcr_fee_cents'',coalesce(sum(fee_cents),0),''bcr_fee_gst_cents'',coalesce(sum(fee_gst_cents),0),
      ''bcr_fee_qst_cents'',coalesce(sum(fee_qst_cents),0)'),
    ('public.bcr_stripe_account_v1()',
     '''currency'',s.currency)',
     '''currency'',s.currency,''taxes'',case when s.tax_enabled then jsonb_build_object(
      ''gst_number'',s.gst_number,''qst_number'',s.qst_number,''province'',(select t.province
        from bcr_app.photographer_tax t where t.user_id=account)) end)'),
    ('public.bcr_account_delete_v1()',
     'delete from bcr_app.stripe_accounts where user_id=account;',
     'delete from bcr_app.stripe_accounts where user_id=account;
  delete from bcr_app.photographer_tax where user_id=account;')
  ) x(fn,old,new) loop
    body:=pg_get_functiondef(item.fn::regprocedure);
    if (length(body)-length(replace(body,item.old,'')))/length(item.old)<>1
      then raise exception 'Texte inattendu dans %',item.fn using errcode='55000'; end if;
    execute replace(body,item.old,item.new);
  end loop;
end $$;

revoke all on function public.bcr_photo_tax_province_v1(text),public.bcr_web_tax_v1(uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_photo_tax_province_v1(text) to authenticated;
grant execute on function public.bcr_web_tax_v1(uuid) to service_role;
