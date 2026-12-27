-- En entier, en une transaction annulée. Comptes, contrat et photos fictifs, disparus au ROLLBACK.
-- Simule les appels de la fonction Edge (rôle service_role) ; aucun appel à Stripe.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('bcr_app.photo_orders') is null then raise exception 'Migration 47 requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-47-'||i)::uuid from generate_series(1,5) i)))
 then raise exception 'Comptes de test 47 déjà présents'; end if;
end $$;
-- Le taux en vigueur est un réglage : fixé ici à 10 % pour vérifier le calcul, quel que soit le taux du moment.
update bcr_app.photo_sale_settings set commission_bps=1000 where singleton;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures to authenticated,service_role,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,service_role,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-47-'||i)::uuid $$;
create function pg_temp.m(i int) returns uuid language sql immutable as $$ select md5('bcr-47-media-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;

-- Comptes : 1 et 2 photographes, 3 et 4 acheteurs, 5 suspendu.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr47-'||i||'@example.invalid',now(),false from generate_series(1,5) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,5) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,5) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,5) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from generate_series(3,5) i;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(5);
insert into bcr_app.photographer_contracts(version,body) values('t47','Texte de test 47');
set local role authenticated;
select pg_temp.login(1); select pg_temp.check_ok(public.bcr_accept_contract_v1('t47',true)->>'ok'='true','contrat 1');
select pg_temp.login(2); select pg_temp.check_ok(public.bcr_accept_contract_v1('t47',true)->>'ok'='true','contrat 2');
reset role;

-- Photos du photographe 1 : 1 publiée, 2 non publiée, 3 suspendue. Photo 4 du photographe 2.
insert into bcr_app.media(media_id,author_id,author_role,kind)
  values(pg_temp.m(1),pg_temp.u(1),'photographer','photo'),(pg_temp.m(2),pg_temp.u(1),'photographer','photo'),
        (pg_temp.m(3),pg_temp.u(1),'photographer','photo'),(pg_temp.m(4),pg_temp.u(2),'photographer','photo');
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at,published_at,publish_requested_at)
  values(pg_temp.m(1),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now()),
        (pg_temp.m(2),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',null,null),
        (pg_temp.m(3),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',null,null),
        (pg_temp.m(4),'portfolio','image/png',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now());
update bcr_app.media_files set suspended_at=now() where media_id=pg_temp.m(3);

-- Droits : tables fermées, RPC serveur fermées aux clients.
select pg_temp.check_ok(not has_table_privilege(r,t,'select'),t||' fermée à '||r)
  from unnest(array['anon','authenticated']) r,
       unnest(array['bcr_app.photo_orders','bcr_app.stripe_accounts','bcr_app.photo_prices','bcr_app.stripe_events',
         'bcr_app.photo_sale_settings']) t;
select pg_temp.check_ok(not has_function_privilege(r,f,'execute'),f||' fermée à '||r)
  from unnest(array['anon','authenticated']) r,
       unnest(array['public.bcr_stripe_account_save_v1(uuid,text)','public.bcr_stripe_account_get_v1(uuid)',
         'public.bcr_stripe_account_sync_v1(text,boolean,boolean,text)','public.bcr_photo_order_stripe_v1(uuid)',
         'public.bcr_photo_order_session_v1(uuid,text)','public.bcr_stripe_event_v1(text,text,text,text,text,text,integer)']) f;
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_photo_offer_v1(uuid)','execute')
  and not has_function_privilege('anon','public.bcr_photo_checkout_v1(uuid)','execute')
  and not has_function_privilege('anon','public.bcr_photo_download_v1(uuid)','execute'),'droits invité');

-- Compte Stripe : réservé aux photographes.
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_stripe_account_v1()->>'code'='photographer_required','acheteur sans compte vendeur');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_stripe_account_v1()->>'connected'='false'
  and public.bcr_stripe_account_v1()->>'user_id'=pg_temp.u(1)::text,'photographe non connecté');
-- Prix : avant Stripe accepté (pas encore en vente), limites, auteur seulement.
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(1),500)->>'charges_ready'='false','prix sans Stripe prêt');
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(1),299)->>'code'='price_out_of_range','plancher');
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(1),10001)->>'code'='price_out_of_range','plafond');
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(4),500)->>'code'='role_denied','photo d''un autre');
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(2),800)->>'ok'='true','prix photo non publiée');
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(3),800)->>'ok'='true','prix photo suspendue');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_price_set_v1(pg_temp.m(4),400)->>'ok'='true','prix photographe 2');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'for_sale'='false','pas en vente sans Stripe prêt');
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='not_for_sale','caisse refusée sans Stripe');
reset role;

-- Fonction Edge : enregistrement et synchronisation du compte.
set local role service_role;
select pg_temp.check_ok(public.bcr_stripe_account_get_v1(pg_temp.u(1))->'account_id'='null'::jsonb,'aucun compte');
select pg_temp.check_ok(public.bcr_stripe_account_save_v1(pg_temp.u(3),'acct_TEST47buyer000')->>'code'='invalid_input','acheteur refusé');
select pg_temp.check_ok(public.bcr_stripe_account_save_v1(pg_temp.u(1),'not-an-account')->>'code'='invalid_input','identifiant invalide');
select pg_temp.check_ok(public.bcr_stripe_account_save_v1(pg_temp.u(1),'acct_TEST47seller01')->>'created'='true','compte créé');
select pg_temp.check_ok(public.bcr_stripe_account_save_v1(pg_temp.u(1),'acct_TEST47seller99')->>'account_id'='acct_TEST47seller01','course : premier compte conservé');
select pg_temp.check_ok(public.bcr_stripe_account_save_v1(pg_temp.u(2),'acct_TEST47seller02')->>'ok'='true','compte 2');
select pg_temp.check_ok(public.bcr_stripe_account_sync_v1('acct_TEST47seller01',true,true,'none')->>'ok'='true','synchro 1');
select pg_temp.check_ok(public.bcr_stripe_account_sync_v1('acct_TEST47seller02',false,false,'currently_due')->>'ok'='true','synchro 2');
select pg_temp.check_ok(public.bcr_stripe_account_sync_v1('acct_TEST47unknown0',true,true,'none')->>'code'='invalid_input','compte inconnu');
reset role;

-- Offre et caisse.
set local role authenticated;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'for_sale'='true'
  and public.bcr_photo_offer_v1(pg_temp.m(1))->>'price_cents'='500'
  and public.bcr_photo_offer_v1(pg_temp.m(1))->>'purchased'='false','offre visible par un invité');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(2))->>'for_sale'='false','non publiée pas en vente');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(3))->>'for_sale'='false','suspendue pas en vente');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(4))->>'for_sale'='false','Stripe 2 non prêt');
select pg_temp.check_ok(public.bcr_photo_offer_v1(null)->>'code'='invalid_input','offre sans photo');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='own_photo','propre photo');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'own'='true','offre : la sienne');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='session_required','compte suspendu refusé');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='purchase_required','téléchargement avant achat');
select set_config('bcr.o1',public.bcr_photo_checkout_v1(pg_temp.m(1))->>'order_id',true);
select set_config('bcr.o2',public.bcr_photo_checkout_v1(pg_temp.m(1))->>'order_id',true);
reset role;
select pg_temp.check_ok(current_setting('bcr.o1')<>'' and current_setting('bcr.o2')<>'' and current_setting('bcr.o1')<>current_setting('bcr.o2'),'deux caisses');
select pg_temp.check_ok((select status from bcr_app.photo_orders where order_id=current_setting('bcr.o1')::uuid)='expired'
  and (select count(*) from bcr_app.photo_orders where buyer_id=pg_temp.u(3) and status='pending')=1,'une seule caisse ouverte');
select pg_temp.check_ok((select (amount_cents,fee_cents,seller_id,account_id) from bcr_app.photo_orders
  where order_id=current_setting('bcr.o2')::uuid)=(500,50,pg_temp.u(1),'acct_TEST47seller01'::text),'montants figés, commission 10 %');

-- Fonction Edge : session Checkout puis webhooks.
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_order_stripe_v1(current_setting('bcr.o1')::uuid)->>'code'='invalid_input','caisse expirée non relancée');
select pg_temp.check_ok(public.bcr_photo_order_stripe_v1(current_setting('bcr.o2')::uuid)->>'fee_cents'='50','données de caisse');
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.o2')::uuid,'cs_test_47aaaaaaaa')->>'ok'='true','session rattachée');
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.o2')::uuid,'cs_test_47bbbbbbbb')->>'code'='invalid_input','session unique');
select pg_temp.check_ok(public.bcr_photo_order_stripe_v1(current_setting('bcr.o2')::uuid)->>'code'='invalid_input','pas de seconde session');
-- Compte différent ou montant différent : ignoré.
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00001','checkout.session.completed','paid','acct_TEST47seller02',
  'cs_test_47aaaaaaaa','pi_test_47aaaaaaaa',500)->>'ignored'='true','autre compte ignoré');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00002','checkout.session.completed','paid','acct_TEST47seller01',
  'cs_test_47aaaaaaaa','pi_test_47aaaaaaaa',499)->>'ignored'='true','montant différent ignoré');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00003','checkout.session.completed','paid','acct_TEST47seller01',
  'cs_test_47aaaaaaaa','pi_test_47aaaaaaaa',500)->>'state'='paid','paiement confirmé');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00003','checkout.session.completed','paid','acct_TEST47seller01',
  'cs_test_47aaaaaaaa','pi_test_47aaaaaaaa',500)->>'duplicate'='true','webhook rejoué');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00004','checkout.session.expired','expired','acct_TEST47seller01',
  'cs_test_47aaaaaaaa')->>'state'='paid','expiration après paiement sans effet');
select pg_temp.check_ok(public.bcr_stripe_event_v1('bad','x','paid','acct_TEST47seller01')->>'code'='invalid_input','événement invalide');
reset role;

-- Après achat.
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'purchased'='true','offre : achetée');
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='already_purchased','pas de second achat');
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'path'=pg_temp.m(1)::text||'/source','téléchargement de l''acheteur');
select pg_temp.check_ok(public.bcr_photo_purchases_v1()->'items'->0->>'status'='paid','historique acheteur');
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='purchase_required','autre membre refusé');
select pg_temp.check_ok(public.bcr_photo_purchases_v1()->'items'='[]','historique vide');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(2))->>'ok'='true','auteur : sa photo non publiée');
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(3))->>'code'='role_denied','suspendue refusée même à l''auteur');
select pg_temp.check_ok(public.bcr_photo_sales_v1()->'totals'=jsonb_build_object('sales',1,'gross_cents',500,'bcr_fee_cents',50),'totaux vendeur');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_sales_v1()->'items'='[]','ventes d''un autre invisibles');
reset role;

-- Photo masquée après achat : plus de téléchargement.
update bcr_app.media_files set published_at=null where media_id=pg_temp.m(1);
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='role_denied','photo retirée');
reset role;
update bcr_app.media_files set published_at=now()-interval '1 minute' where media_id=pg_temp.m(1);

-- Remboursement : accès retiré, puis litige.
set local role service_role;
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00005','charge.refunded','refunded','acct_TEST47seller01',
  null,'pi_test_47aaaaaaaa')->>'state'='refunded','remboursement');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00006','charge.dispute.created','disputed','acct_TEST47seller01',
  null,'pi_test_47aaaaaaaa')->>'state'='disputed','litige après remboursement');
reset role;
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='purchase_required','accès retiré');
-- Nouvel achat possible ; paiement en échec puis double paiement.
-- Deux caisses ouvertes l'une après l'autre (deux onglets) : la première reste payable chez Stripe.
select set_config('bcr.o3',public.bcr_photo_checkout_v1(pg_temp.m(1))->>'order_id',true);
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.o3')::uuid,'cs_test_47cccccccc')->>'ok'='true','session 3');
reset role;
set local role authenticated;
select set_config('bcr.o4',public.bcr_photo_checkout_v1(pg_temp.m(1))->>'order_id',true);
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.o4')::uuid,'cs_test_47dddddddd')->>'ok'='true','session 4');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00007','checkout.session.completed','paid','acct_TEST47seller01',
  'cs_test_47dddddddd','pi_test_47dddddddd',500)->>'state'='paid','nouvel achat payé');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00008','checkout.session.completed','paid','acct_TEST47seller01',
  'cs_test_47cccccccc','pi_test_47cccccccc',500)->>'refund_needed'='true','double paiement signalé');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_47_00009','checkout.session.async_payment_failed','failed','acct_TEST47seller01',
  'cs_test_47dddddddd')->>'state'='paid','échec tardif sans effet sur un paiement réglé');
reset role;

-- Vente fermée.
update bcr_app.photo_sale_settings set enabled=false;
set local role authenticated;
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='sales_closed','vente fermée');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'for_sale'='false','offre fermée');
reset role;

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 47 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
