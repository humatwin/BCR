-- Suite 50, en entier, en une transaction annulée. Photographe, photo et commandes fictifs ; aucun appel à Stripe.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regprocedure('public.bcr_photo_guest_checkout_v1(uuid,text)') is null then raise exception 'Migration 50 requise'; end if;
 if exists(select from auth.users where id=md5('bcr-49-1')::uuid) then raise exception 'Compte de test 49 présent'; end if;
end $$;
-- Le taux en vigueur est un réglage : fixé ici à 10 % pour vérifier le calcul, quel que soit le taux du moment.
update bcr_app.photo_sale_settings set commission_bps=1000 where singleton;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures to authenticated,service_role,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,service_role,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-49-'||i)::uuid $$;
create function pg_temp.m(i int) returns uuid language sql immutable as $$ select md5('bcr-49-media-'||i)::uuid $$;
-- Clés d'invité (64 hex) et leur empreinte, comme la fonction Edge.
create function pg_temp.k(i int) returns text language sql immutable as $$ select encode(sha256(convert_to('bcr-49-key-'||i,'UTF8')),'hex') $$;
create function pg_temp.h(i int) returns text language sql immutable as $$ select encode(sha256(convert_to(pg_temp.k(i),'UTF8')),'hex') $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;

-- Photographe 1, membre 2. Photo 1 publiée et en vente, photo 2 publiée sans prix.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr49-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('t49','Texte de test 49');
set local role authenticated;
select pg_temp.login(1); select pg_temp.check_ok(public.bcr_accept_contract_v1('t49',true)->>'ok'='true','contrat');
reset role;
insert into bcr_app.media(media_id,author_id,author_role,kind)
  values(pg_temp.m(1),pg_temp.u(1),'photographer','photo'),(pg_temp.m(2),pg_temp.u(1),'photographer','photo');
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at,published_at,publish_requested_at)
  values(pg_temp.m(1),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now()),
        (pg_temp.m(2),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now());
insert into bcr_app.stripe_accounts(user_id,account_id,charges_ready,payouts_ready)
  values(pg_temp.u(1),'acct_TEST49seller01',true,true);
insert into bcr_app.photo_prices(media_id,price_cents) values(pg_temp.m(1),700);

-- Droits.
select pg_temp.check_ok(has_function_privilege('service_role','public.bcr_photo_guest_checkout_v1(uuid,text)','execute')
  and not has_function_privilege('anon','public.bcr_photo_guest_checkout_v1(uuid,text)','execute')
  and not has_function_privilege('authenticated','public.bcr_photo_guest_checkout_v1(uuid,text)','execute'),'caisse invité : serveur seulement');
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_photo_guest_status_v1(uuid,text)','execute')
  and has_function_privilege('anon','public.bcr_photo_guest_download_v1(uuid,text)','execute'),'état et téléchargement ouverts aux invités');
select pg_temp.check_ok(not has_function_privilege('anon','bcr_app.guest_key(text)','execute'),'fonction privée fermée');

-- Caisse d'invité (rôle serveur).
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_guest_checkout_v1(pg_temp.m(1),'zz')->>'code'='invalid_input','empreinte invalide');
select pg_temp.check_ok(public.bcr_photo_guest_checkout_v1(pg_temp.m(2),pg_temp.h(1))->>'code'='not_for_sale','sans prix');
select set_config('bcr.g1',public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(1))->>'order_id',true);
select set_config('bcr.g2',public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(2))->>'order_id',true);
select pg_temp.check_ok(public.bcr_photo_order_stripe_v1(current_setting('bcr.g1')::uuid)->>'fee_cents'='70','commission 10 %');
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.g1')::uuid,'cs_test_49aaaaaaaa')->>'ok'='true','session 1');
select pg_temp.check_ok(public.bcr_photo_order_session_v1(current_setting('bcr.g2')::uuid,'cs_test_49bbbbbbbb')->>'ok'='true','session 2');
reset role;
select pg_temp.check_ok((select buyer_id is null and guest_key=decode(pg_temp.h(1),'hex') from bcr_app.photo_orders
  where order_id=current_setting('bcr.g1')::uuid),'seule l''empreinte est gardée');
select pg_temp.check_ok(not exists(select from bcr_app.photo_orders where guest_key=convert_to(pg_temp.k(1),'UTF8')),'clé jamais stockée');
-- Une commande a un acheteur ou une clé, jamais les deux ni aucun.
do $$ begin
  begin update bcr_app.photo_orders set buyer_id=md5('bcr-49-2')::uuid where order_id=current_setting('bcr.g1')::uuid;
    insert into pg_temp.failures(label) values('membre et invité acceptés'); exception when check_violation then null; end;
  begin update bcr_app.photo_orders set guest_key=null where order_id=current_setting('bcr.g1')::uuid;
    insert into pg_temp.failures(label) values('commande sans acheteur acceptée'); exception when check_violation then null; end;
end $$;

-- Avant paiement : aucun téléchargement.
set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_status_v1(pg_temp.m(1),pg_temp.k(1))->>'status'='pending','état en attente');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'code'='purchase_required','téléchargement avant paiement');
reset role;

-- Webhook : paiement de l'invité 1.
set local role service_role;
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_49_00001','checkout.session.completed','paid','acct_TEST49seller01',
  'cs_test_49aaaaaaaa','pi_test_49aaaaaaaa',700)->>'state'='paid','paiement invité');
reset role;

set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_status_v1(pg_temp.m(1),pg_temp.k(1))->>'status'='paid'
  and public.bcr_photo_guest_status_v1(pg_temp.m(1),pg_temp.k(1))->>'downloads_left'='20','état payé');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'path'=pg_temp.m(1)||'/source','téléchargement payé');
select pg_temp.check_ok(public.bcr_photo_guest_status_v1(pg_temp.m(1),pg_temp.k(1))->>'downloads_left'='19','compteur');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(2))->>'code'='purchase_required','autre clé non payée');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(2),pg_temp.k(1))->>'code'='purchase_required','clé d''une autre photo');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(9))->>'code'='purchase_required','clé inconnue');
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),'ABC')->>'code'='invalid_input','clé mal formée');
select pg_temp.check_ok(public.bcr_photo_guest_status_v1(pg_temp.m(1),null)->>'code'='invalid_input','état sans clé');
reset role;

-- Plafond de téléchargements, puis expiration.
update bcr_app.photo_orders set guest_downloads=20 where order_id=current_setting('bcr.g1')::uuid;
set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'code'='rate_limited','plafond atteint');
reset role;
update bcr_app.photo_orders set guest_downloads=0,paid_at=now()-interval '31 days' where order_id=current_setting('bcr.g1')::uuid;
set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'code'='purchase_required','lien expiré');
reset role;
update bcr_app.photo_orders set paid_at=now() where order_id=current_setting('bcr.g1')::uuid;

-- Photo suspendue : plus de téléchargement même payé.
update bcr_app.media_files set suspended_at=now(),published_at=null,publish_requested_at=null where media_id=pg_temp.m(1);
set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'code'='role_denied','photo suspendue');
reset role;
update bcr_app.media_files set suspended_at=null,published_at=now()-interval '1 minute',publish_requested_at=now() where media_id=pg_temp.m(1);

-- Remboursement : accès retiré.
set local role service_role;
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_49_00002','charge.refunded','refunded','acct_TEST49seller01',
  null,'pi_test_49aaaaaaaa')->>'state'='refunded','remboursement invité');
reset role;
set local role anon;
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(1),pg_temp.k(1))->>'code'='purchase_required','remboursé : plus d''accès');
reset role;

-- Ventes du photographe : la vente d'invité compte (puis le remboursement la retire du total payé).
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(jsonb_array_length(public.bcr_photo_sales_v1()->'items')=1,'vente invité dans l''historique');
reset role;

-- Plafond global de caisses d'invités, puis fermeture.
update bcr_app.photo_sale_settings set guest_checkouts_per_minute=2;
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(3))->>'code'='rate_limited','plafond par minute');
reset role;
update bcr_app.photo_sale_settings set guest_checkouts_per_minute=30, guest_enabled=false;
set local role service_role;
select pg_temp.check_ok(public.bcr_photo_guest_checkout_v1(pg_temp.m(1),pg_temp.h(4))->>'code'='sales_closed','achat invité fermé');
reset role;

-- Le parcours membre (47) ne change pas.
update bcr_app.photo_sale_settings set guest_enabled=true;
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'ok'='true','caisse membre inchangée');
reset role;

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 50 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
