-- Suite 56, en entier, en une transaction annulée. Photographe, photo et commandes fictifs ; aucun appel à Stripe.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regprocedure('public.bcr_web_tax_v1(uuid)') is null then raise exception 'Migration 56 requise'; end if;
 if exists(select from auth.users where id=md5('bcr-56-1')::uuid) then raise exception 'Compte de test 56 présent'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures to authenticated,service_role,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,service_role,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-56-'||i)::uuid $$;
create function pg_temp.m(i int) returns uuid language sql immutable as $$ select md5('bcr-56-media-'||i)::uuid $$;
-- Clés d'invité (64 hex) et leur empreinte, comme la fonction Edge.
create function pg_temp.k(i int) returns text language sql immutable as $$ select encode(sha256(convert_to('bcr-56-key-'||i,'UTF8')),'hex') $$;
create function pg_temp.h(i int) returns text language sql immutable as $$ select encode(sha256(convert_to(pg_temp.k(i),'UTF8')),'hex') $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;

-- Photographe 1, membre 2. Photo 1 publiée et en vente, photo 2 publiée sans prix.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr56-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('t56','Texte de test 56');
set local role authenticated;
select pg_temp.login(1); select pg_temp.check_ok(public.bcr_accept_contract_v1('t56',true)->>'ok'='true','contrat');
reset role;
insert into bcr_app.media(media_id,author_id,author_role,kind)
  values(pg_temp.m(1),pg_temp.u(1),'photographer','photo'),(pg_temp.m(2),pg_temp.u(1),'photographer','photo');
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at,published_at,publish_requested_at)
  values(pg_temp.m(1),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now()),
        (pg_temp.m(2),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now());
insert into bcr_app.stripe_accounts(user_id,account_id,charges_ready,payouts_ready)
  values(pg_temp.u(1),'acct_TEST56seller01',true,true);
insert into bcr_app.photo_prices(media_id,price_cents) values(pg_temp.m(1),1000);

-- Réglages connus, quels que soient ceux du projet.
update bcr_app.photo_sale_settings set enabled=true,guest_enabled=true,commission_bps=1100,min_price_cents=300,
  max_price_cents=10000,guest_checkouts_per_minute=1000,tax_enabled=false,gst_number=null,qst_number=null;
-- Commande d'invité puis lecture par la fonction Edge.
create function pg_temp.buy(i int) returns jsonb language plpgsql as $$
declare id uuid;
begin
  id:=(public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(i))->>'order_id')::uuid;
  return public.bcr_photo_order_stripe_v1(id);
end $$;
grant execute on function pg_temp.buy(int) to service_role;

-- Droits.
select pg_temp.check_ok(has_function_privilege('service_role','public.bcr_web_tax_v1(uuid)','execute')
  and not has_function_privilege('anon','public.bcr_web_tax_v1(uuid)','execute')
  and not has_function_privilege('authenticated','public.bcr_web_tax_v1(uuid)','execute'),'taux Stripe : serveur seulement');
select pg_temp.check_ok(has_function_privilege('authenticated','public.bcr_photo_tax_province_v1(text)','execute')
  and not has_function_privilege('anon','public.bcr_photo_tax_province_v1(text)','execute'),'province : compte connecté');
select pg_temp.check_ok(not exists(select from unnest(array['anon','authenticated','service_role']) r,
  unnest(array['bcr_app.tax_rates','bcr_app.photographer_tax']) t where has_table_privilege(r,t,'select,insert,update,delete')),'tables fermées');
select pg_temp.check_ok((select bool_and(relrowsecurity) from pg_class
  where oid in ('bcr_app.tax_rates'::regclass,'bcr_app.photographer_tax'::regclass)),'RLS');

-- Taux officiels.
select pg_temp.check_ok((select count(*)=13 and sum(gst)=8*5000+13000+14000+3*15000 and sum(qst)=9975 from bcr_app.tax_rates),'taux');
select pg_temp.check_ok((select gst=5000 and qst=9975 from bcr_app.tax_rates where province='QC')
  and (select gst=14000 from bcr_app.tax_rates where province='NS'),'Québec et Nouvelle-Écosse');

-- Désactivé : montants d'avant, sans province ni refus.
set local role service_role;
select pg_temp.check_ok(pg_temp.buy(1) @> '{"ok":true,"amount_cents":1000,"fee_cents":110,"fee_tax_cents":0}','désactivé : commission seule');
select pg_temp.check_ok(public.bcr_web_tax_v1(pg_temp.u(1))='{"ok":true,"rates":[]}','désactivé : aucun taux Stripe');
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_stripe_account_v1()->'taxes'='null','désactivé : pas de taxes au studio');
reset role;

-- Activation impossible sans les deux numéros, ou avec un numéro mal formé.
do $$ begin
  begin update bcr_app.photo_sale_settings set tax_enabled=true;
    insert into pg_temp.failures(label) values('activé sans numéros'); exception when check_violation then null; end;
  begin update bcr_app.photo_sale_settings set tax_enabled=true,gst_number='123456789 RT0001';
    insert into pg_temp.failures(label) values('activé sans TVQ'); exception when check_violation then null; end;
  begin update bcr_app.photo_sale_settings set gst_number='12345';
    insert into pg_temp.failures(label) values('numéro mal formé'); exception when check_violation then null; end;
end $$;
-- Numéros fictifs.
update bcr_app.photo_sale_settings set tax_enabled=true,gst_number='123456789 RT0001',qst_number='1234567890 TQ0001';

-- Actif sans province : refus clair, aucune vente non taxée.
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(2))->>'code'='not_for_sale','sans province : pas en vente');
select pg_temp.check_ok(public.bcr_web_tax_v1(pg_temp.u(1))->>'code'='tax_province_required','sans province : pas d''abonnement');
reset role;
do $$ begin
  insert into bcr_app.photo_orders(guest_key,media_id,seller_id,account_id,amount_cents,fee_cents,currency)
    values(decode(pg_temp.h(3),'hex'),pg_temp.m(1),pg_temp.u(1),'acct_TEST56seller01',1000,110,'cad');
  insert into pg_temp.failures(label) values('commande sans province acceptée'); exception when check_violation then null;
end $$;

-- Déclaration de la province.
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('XX')->>'code'='invalid_input','province inconnue');
select pg_temp.check_ok(public.bcr_photo_tax_province_v1(null)->>'code'='invalid_input','province vide');
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('QC')->>'ok'='true','Québec');
select pg_temp.check_ok(public.bcr_stripe_account_v1()->'taxes'
  ='{"gst_number":"123456789 RT0001","qst_number":"1234567890 TQ0001","province":"QC"}','numéros au studio');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('QC')->>'code'='photographer_required','réservé aux photographes');
reset role;

-- Commission de 1,10 $ : TPS 0,06 $ et TVQ 0,11 $ au Québec. Le prix de l'acheteur ne change pas.
set local role service_role;
select pg_temp.check_ok(pg_temp.buy(4) @> '{"amount_cents":1000,"fee_cents":110,"fee_tax_cents":17}','commission au Québec');
reset role;
select pg_temp.check_ok((select fee_gst_cents=6 and fee_qst_cents=11 from bcr_app.photo_orders
  where guest_key=decode(pg_temp.h(4),'hex')),'TPS et TVQ séparées');
update bcr_app.photo_orders set status='paid',paid_at=now() where guest_key=decode(pg_temp.h(4),'hex');
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_photo_sales_v1()->'items'->0 @> '{"bcr_fee_cents":110,"bcr_fee_gst_cents":6,"bcr_fee_qst_cents":11}'
  and public.bcr_photo_sales_v1()->'totals' @> '{"bcr_fee_cents":110,"bcr_fee_gst_cents":6,"bcr_fee_qst_cents":11}','taxes dans les ventes');
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('ON')->>'ok'='true','changement de province');
set local role service_role;
select pg_temp.check_ok(pg_temp.buy(5) @> '{"fee_cents":110,"fee_tax_cents":14}','TVH de l''Ontario');
reset role;
select pg_temp.check_ok((select fee_gst_cents=6 and fee_qst_cents=11 from bcr_app.photo_orders
  where guest_key=decode(pg_temp.h(4),'hex')),'ancienne commande figée');

-- Abonnement Pro : la taxe suit la commission réduite, et la province est bloquée pendant la période payée.
insert into bcr_photo_web.plans(photographer,checkout,paid_until) values(pg_temp.u(1),'cs_test_56aaaaaaaa',now()+interval '20 days');
set local role service_role;
select pg_temp.check_ok(pg_temp.buy(6) @> '{"fee_cents":60,"fee_tax_cents":8}','taxe sur la commission de 6 %');
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('QC')->>'code'='plan_active','province bloquée');
select pg_temp.check_ok(public.bcr_photo_tax_province_v1('ON')->>'ok'='true','même province acceptée');
reset role;
delete from bcr_photo_web.plans where photographer=pg_temp.u(1);

-- Taux Stripe de l'abonnement : refus tant qu'ils manquent, un en Ontario, deux au Québec.
do $$ begin
  perform public.bcr_web_tax_v1(pg_temp.u(1));
  insert into pg_temp.failures(label) values('taux Stripe manquant accepté'); exception when object_not_in_prerequisite_state then null;
end $$;
update bcr_app.tax_rates set stripe_gst='txr_test56gst'||province,stripe_qst=case when qst>0 then 'txr_test56qst' end;
select pg_temp.check_ok(public.bcr_web_tax_v1(pg_temp.u(1))->'rates'='["txr_test56gstON"]','un taux en Ontario');
update bcr_app.photographer_tax set province='QC' where user_id=pg_temp.u(1);
select pg_temp.check_ok(public.bcr_web_tax_v1(pg_temp.u(1))->'rates'='["txr_test56gstQC","txr_test56qst"]','deux taux au Québec');

-- Suppression du compte : la province disparaît, la commande payée garde ses taxes.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'ok'='true','suppression du compte');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.photographer_tax where user_id=pg_temp.u(1)),'province effacée');
select pg_temp.check_ok(exists(select from bcr_app.photo_orders where guest_key=decode(pg_temp.h(4),'hex')
  and fee_gst_cents=6 and fee_qst_cents=11),'taxes facturées conservées');

select label as echec from failures order by n;
select count(*) as echecs from failures;
rollback;
