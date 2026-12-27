-- Suite 52, en entier, en une transaction annulée. Comptes, photos et commandes fictifs ; aucun appel réseau
-- (le réveil vise un hôte réservé .invalid). Lancer après installation de 52.
begin;
set local statement_timeout='90s';
do $$ begin
 if to_regprocedure('public.bcr_account_delete_v1()') is null then raise exception 'Migration 52 requise'; end if;
 if exists(select from auth.users where id=md5('bcr-52-1')::uuid) then raise exception 'Compte de test 52 présent'; end if;
end $$;
create temporary table failures(n serial,label text);
create temporary table checks(n serial);
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin insert into pg_temp.checks default values;
 if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures,pg_temp.checks to authenticated,service_role,anon;
grant usage on all sequences in schema pg_temp to authenticated,service_role,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-52-'||i)::uuid $$;
create function pg_temp.m(i int) returns uuid language sql immutable as $$ select md5('bcr-52-media-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
  'aal','aal1','session_id',pg_temp.u(i+100))::text,true); end $$;
-- Toute table qui contient encore l'identifiant ou le courriel, y compris celles ajoutées par une future migration.
create function pg_temp.traces(needle text) returns text[] language plpgsql as $$
declare t regclass; hit boolean; found_in text[]:='{}';
begin
 for t in select c.oid::regclass from pg_class c join pg_namespace n on n.oid=c.relnamespace
   where c.relkind='r' and (n.nspname in ('bcr_app','bcr_photo_web','auth') or c.oid='bcr_actif.registre'::regclass)
 loop
  execute format('select exists(select from %s x where strpos(x::text,$1)>0)',t) into hit using needle;
  if hit then found_in:=found_in||t::text; end if;
 end loop;
 return (select coalesce(array_agg(x order by x),'{}') from unnest(found_in) x);
end $$;

-- 1 : photographe et athlète associé, avec tout. 2 : acheteur et abonné. 3 : jamais inscrit. 4 : administrateur. 5 : amateur.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
 select pg_temp.u(i),'bcr52-'||i||'@example.invalid',now(),false from generate_series(1,5) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
 select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,5) i;
insert into auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
 select gen_random_uuid(),pg_temp.u(i)::text,pg_temp.u(i),jsonb_build_object('sub',pg_temp.u(i),'email','bcr52-'||i||'@example.invalid'),
  'email',now(),now() from generate_series(1,5) i;
insert into auth.refresh_tokens(token,user_id,session_id,revoked) values('bcr52token',pg_temp.u(1)::text,pg_temp.u(101),false),
 ('bcr52orphan',pg_temp.u(1)::text,null,false);
insert into bcr_app.users(user_id) select pg_temp.u(i) from unnest(array[1,2,4,5]) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from unnest(array[1,2,4,5]) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from unnest(array[1,2,5]) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(4),'admin');
insert into bcr_app.photographer_contracts(version,body) values('t52','Texte de test 52');
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values('BCR-test-52-a','Alix Essai Cinquante','member|QC990000520'),
 ('BCR-test-52-b','Billie Essai Cinquante','member|QC990000521');
insert into bcr_app.player_settings(id_bcr,is_public) values('BCR-test-52-b',true);
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_accept_contract_v1('t52',true)->>'ok'='true','contrat');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Alix Essai Cinquante','QC990000520')->>'status'='linked','association');
select pg_temp.check_ok(public.bcr_update_profile_v1('BCR-test-52-a','{"city":"Ville52","idol":"Idole52"}',0)->>'ok'='true','à propos');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_amateur_create_v1('Camille Amateur52')->>'ok'='true','amateur');
reset role;
select set_config('bcr.amateur',(select id_bcr from bcr_app.amateur_profiles where user_id=pg_temp.u(5)),true);

-- Photos du photographe : 1 vendue à un membre, 2 jamais vendue, 3 caisse ouverte, 4 vendue à un invité, 5 caisse abandonnée.
insert into bcr_app.media(media_id,author_id,author_role,kind) select pg_temp.m(i),pg_temp.u(1),'photographer','photo' from generate_series(1,5) i;
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at,published_at,publish_requested_at,credit_name)
 select pg_temp.m(i),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day',now()-interval '1 minute',now(),'Alix Credit52' from generate_series(1,5) i;
insert into bcr_app.stripe_accounts(user_id,account_id,charges_ready,payouts_ready) values(pg_temp.u(1),'acct_TEST52seller01',true,true);
insert into bcr_app.photo_prices(media_id,price_cents) select pg_temp.m(i),700 from generate_series(1,5) i;
insert into bcr_app.photographer_credits(user_id,credit_name) values(pg_temp.u(1),'Alix Credit');
insert into bcr_app.photo_orders(buyer_id,guest_key,media_id,seller_id,account_id,amount_cents,fee_cents,currency,status,checkout_session,payment_intent,paid_at,created_at) values
 (pg_temp.u(2),null,pg_temp.m(1),pg_temp.u(1),'acct_TEST52seller01',700,70,'cad','paid','cs_test_52aaaaaaaa','pi_test52aaaaaaaa',now(),now()-interval '20 days'),
 (pg_temp.u(2),null,pg_temp.m(3),pg_temp.u(1),'acct_TEST52seller01',700,70,'cad','pending','cs_test_52bbbbbbbb',null,null,now()),
 (null,sha256(convert_to(repeat('a',64),'UTF8')),pg_temp.m(4),pg_temp.u(1),'acct_TEST52seller01',700,70,'cad','paid','cs_test_52cccccccc','pi_test52cccccccc',now(),now()),
 (pg_temp.u(2),null,pg_temp.m(5),pg_temp.u(1),'acct_TEST52seller01',700,70,'cad','expired','cs_test_52dddddddd',null,null,now()-interval '20 days');
insert into storage.objects(bucket_id,name,owner_id,created_at,updated_at)
 select 'bcr-originals',pg_temp.m(i)||'/source',pg_temp.u(1)::text,now()-interval '1 day',now()-interval '1 day' from generate_series(1,5) i;
insert into storage.objects(bucket_id,name,owner_id,created_at,updated_at)
 values('bcr-avatars','BCR-test-52-a/avatar.jpg',pg_temp.u(1)::text,now()-interval '1 day',now()-interval '1 day');
insert into bcr_app.profile_avatars(id_bcr,user_id,version) values('BCR-test-52-a',pg_temp.u(1),1);
insert into bcr_photo_web.plans(photographer,checkout) values(pg_temp.u(1),'cs_test_52plan');
insert into bcr_app.favorites(user_id,id_bcr) values(pg_temp.u(1),'BCR-test-52-b'),(pg_temp.u(2),'BCR-test-52-b');
insert into bcr_app.notification_devices(token,user_id,environment) values(repeat('5a',32),pg_temp.u(1),'sandbox');
insert into bcr_app.notifications(user_id,category,payload) values(pg_temp.u(1),'account','{"kind":"test"}');
insert into bcr_app.claim_failures(user_id,reason) values(pg_temp.u(1),'no_match');
insert into bcr_app.activity_days(day,guest,actor,first_seen) values(current_date,false,bcr_app.usage_actor(pg_temp.u(1),false),now());
insert into bcr_app.web_handoffs(code_hash,user_id,expires_at) values(sha256('bcr52'),pg_temp.u(1),now()+interval '2 minutes');

-- Droits.
select pg_temp.check_ok(has_function_privilege('authenticated','public.bcr_account_delete_v1()','execute')
 and not has_function_privilege('anon','public.bcr_account_delete_v1()','execute'),'suppression : comptes connectés seulement');
select pg_temp.check_ok(has_function_privilege('service_role','public.bcr_account_cleanup_claim_v1()','execute')
 and not has_function_privilege('authenticated','public.bcr_account_cleanup_claim_v1()','execute')
 and not has_function_privilege('anon','public.bcr_account_cleanup_done_v1(bigint[])','execute'),'file : serveur seulement');
select pg_temp.check_ok(not exists(select from unnest(array['released_profiles','cleanup_tasks','cleanup_settings']) t, unnest(array['anon','authenticated','service_role']) r
 where has_table_privilege(r,'bcr_app.'||t,'select')),'tables privées');

-- La protection contre un effacement hors parcours demeure.
do $$ begin
 begin delete from auth.users where id=pg_temp.u(1);
  insert into pg_temp.failures(label) values('compte effacé sans passer par la fonction');
 exception when foreign_key_violation or restrict_violation then null; end;
end $$;

-- Refus : sans session, session d'un autre compte, compte suspendu.
set local role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated"}',true);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'code'='session_required','sans session');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(2),'role','authenticated','session_id',pg_temp.u(101))::text,true);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'code'='session_required','session d''un autre');
reset role;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(2);
set local role authenticated; select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'code'='session_required','compte suspendu');
reset role;
update bcr_app.account_settings set blocked_at=null where user_id=pg_temp.u(2);
select pg_temp.check_ok((select count(*) from auth.users where id in (select pg_temp.u(i) from generate_series(1,5) i))=5,'aucun compte touché par un refus');

-- Suppression du compte 1.
set local role authenticated; select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_account_delete_v1()='{"ok":true}'::jsonb,'suppression');
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'code'='session_required','second appel');
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','jeton encore valide mais session fermée');
reset role;
select pg_temp.check_ok(not exists(select from auth.users where id=pg_temp.u(1)) and not exists(select from auth.sessions where user_id=pg_temp.u(1))
 and not exists(select from auth.identities where user_id=pg_temp.u(1)) and not exists(select from auth.refresh_tokens where user_id=pg_temp.u(1)::text),'connexion effacée');
select pg_temp.check_ok(pg_temp.traces('bcr52-1@example.invalid')='{}','courriel restant : '||pg_temp.traces('bcr52-1@example.invalid')::text);
select pg_temp.check_ok(pg_temp.traces(encode(sha256('bcr52-1@example.invalid'),'hex'))='{}','empreinte du courriel');
select pg_temp.check_ok(pg_temp.traces('Ville52')='{}' and pg_temp.traces('Alix Credit')='{}' and pg_temp.traces(repeat('5a',32))='{}','à propos, crédit ou appareil');
-- Seules ces tables gardent l'identifiant, devenu anonyme.
select pg_temp.check_ok(pg_temp.traces(pg_temp.u(1)::text)<@array['bcr_app.users','bcr_app.media','bcr_app.photo_orders','bcr_app.photographer_acceptances'],
 'identifiant restant : '||pg_temp.traces(pg_temp.u(1)::text)::text);
select pg_temp.check_ok((select deleted_at is not null and auth_id is null from bcr_app.users where user_id=pg_temp.u(1)),'trace anonyme');
select pg_temp.check_ok(not exists(select from bcr_app.activity_days where actor=bcr_app.usage_actor(pg_temp.u(1),false)),'activité');

-- Fiche : reste publique, sans « À propos » ni photo, jamais rendue au premier venu ; examen possible.
set local role anon; select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_profile_v1('BCR-test-52-a')->>'ok'='true' and strpos(public.bcr_profile_v1('BCR-test-52-a')::text,'Idole52')=0,'fiche publique conservée');
select pg_temp.check_ok(public.bcr_avatars_v1(array['BCR-test-52-a'])->'items'='[]','photo de profil retirée');
reset role;
set local role authenticated; select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Alix Essai Cinquante','QC990000520')->>'code'='unavailable','fiche non libérée');
select pg_temp.check_ok(public.bcr_request_profile_v1('BCR-test-52-a')->>'status'='pending','examen possible');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Billie Essai Cinquante','QC990000521')->>'status'='linked','autre fiche toujours libre');

-- Photos : 1, 3 et 4 gardées pour les acheteurs, 2 et 5 effacées.
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'path'=pg_temp.m(1)||'/source','l''acheteur télécharge encore');
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(4))->>'code'='purchase_required','sans achat : refus');
select pg_temp.check_ok(public.bcr_photo_offer_v1(pg_temp.m(1))->>'for_sale'='false','plus en vente');
select pg_temp.check_ok(public.bcr_photo_checkout_v1(pg_temp.m(1))->>'code'='not_for_sale','plus d''achat possible');
reset role;
set local role anon; select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_photo_guest_download_v1(pg_temp.m(4),repeat('a',64))->>'ok'='true','l''invité télécharge encore');
reset role;
set local role service_role;
select pg_temp.check_ok(coalesce(public.bcr_media_public_v1(pg_temp.m(1),'thumb')->>'ok','false')<>'true','plus d''aperçu public');
select pg_temp.check_ok(public.bcr_stripe_event_v1('evt_test_52_00001','checkout.session.completed','paid','acct_TEST52seller01','cs_test_52bbbbbbbb','pi_test52bbbbbbbb',700)->>'state'='paid','caisse ouverte payée après coup');
reset role;
set local role authenticated; select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(3))->>'ok'='true','et photo livrée');
reset role;
update bcr_app.media_files set suspended_at=now() where media_id=pg_temp.m(1);
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='role_denied','photo suspendue : refus');
reset role;
update bcr_app.media_files set suspended_at=null,held_at=now() where media_id=pg_temp.m(1);
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_download_v1(pg_temp.m(1))->>'code'='role_denied','photo masquée : refus');
reset role;
update bcr_app.media_files set held_at=null where media_id=pg_temp.m(1);
select pg_temp.check_ok((select array_agg(media_id order by media_id) from bcr_app.media where author_id=pg_temp.u(1))
 =(select array_agg(x order by x) from unnest(array[pg_temp.m(1),pg_temp.m(3),pg_temp.m(4)]) x),'photos sans vente effacées');

-- File : avatar, originaux non vendus, aperçus, abonnement ; jamais un original vendu.
create temporary table jobs as select kind,bucket,target from bcr_app.cleanup_tasks;
grant select on jobs to service_role;
select pg_temp.check_ok(exists(select from jobs where bucket='bcr-avatars' and target='BCR-test-52-a/avatar.jpg')
 and exists(select from jobs where kind='subscription' and target='cs_test_52plan')
 and exists(select from jobs where bucket='bcr-previews' and target=pg_temp.m(1)||'/watermarked'),'tâches attendues');
select pg_temp.check_ok((select array_agg(target order by target) from jobs where bucket='bcr-originals')
 =(select array_agg(x order by x) from unnest(array[pg_temp.m(2)||'/source',pg_temp.m(5)||'/source']) x),'originaux : non vendus seulement');
set local role service_role;
select set_config('bcr.claim',public.bcr_account_cleanup_claim_v1()::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.claim')::jsonb->'items')=(select count(*) from jobs),'toutes les tâches remises');
select pg_temp.check_ok(public.bcr_account_cleanup_claim_v1()->'items'='[]','tâches réservées');
select pg_temp.check_ok((public.bcr_account_cleanup_done_v1((select array_agg((x->>'id')::bigint) from jsonb_array_elements(current_setting('bcr.claim')::jsonb->'items') x))->>'done')::int
 =(select count(*)-3 from jobs),'fichier encore présent : tâche gardée');
select pg_temp.check_ok(public.bcr_account_cleanup_done_v1(null)->>'code'='invalid_input','liste absente');
reset role;
-- Un nouvel avatar déposé au même endroit n'est pas effacé.
update bcr_app.cleanup_tasks set next_at=now()-interval '1 second',created_at=now()-interval '1 hour';
update storage.objects set updated_at=now(),metadata='{}' where bucket_id='bcr-avatars' and name='BCR-test-52-a/avatar.jpg';
set local role service_role;
select pg_temp.check_ok(jsonb_array_length(public.bcr_account_cleanup_claim_v1()->'items')=2,'avatar remplacé épargné');
reset role;

-- Compte 3 : connecté mais jamais inscrit. Compte 5 : amateur. Aucune trace dans les deux cas.
set local role authenticated; select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'ok'='true','compte jamais inscrit');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'ok'='true','compte amateur');
reset role;
select pg_temp.check_ok(pg_temp.traces(pg_temp.u(3)::text)='{}' and pg_temp.traces(pg_temp.u(5)::text)='{}' and pg_temp.traces('Camille Amateur52')='{}',
 'traces 3 et 5 : '||pg_temp.traces(pg_temp.u(3)::text)::text||pg_temp.traces(pg_temp.u(5)::text)::text);
select pg_temp.check_ok(not exists(select from bcr_app.directory where id_bcr=current_setting('bcr.amateur')),'fiche amateur masquée');

-- Demande de retrait en attente : elle survit, sans texte, et la photo reste masquée.
insert into bcr_app.media_takedowns(media_id,id_bcr,requester_id,reason,note,held) values(pg_temp.m(1),'BCR-test-52-b',pg_temp.u(2),'privacy','Texte52',true);
update bcr_app.media_files set held_at=now() where media_id=pg_temp.m(1);
set local role authenticated; select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'ok'='true','compte acheteur');
reset role;
select pg_temp.check_ok(exists(select from bcr_app.media_takedowns where requester_id=pg_temp.u(2) and status='pending' and note is null),'demande de retrait gardée');
select pg_temp.check_ok((select count(*) from bcr_app.photo_orders where buyer_id=pg_temp.u(2) and status='paid')=2,'commandes payées gardées');
select pg_temp.check_ok(pg_temp.traces(pg_temp.u(2)::text)<@array['bcr_app.users','bcr_app.photo_orders','bcr_app.media_takedowns'],
 'identifiant acheteur : '||pg_temp.traces(pg_temp.u(2)::text)::text);

-- Dernier administrateur : refusé ; avec un second, accepté.
delete from bcr_app.user_roles where role='admin' and user_id<>pg_temp.u(4);
set local role authenticated; select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'code'='last_admin','dernier administrateur');
reset role;
insert into auth.users(id,email,email_confirmed_at,is_anonymous) values(pg_temp.u(6),'bcr52-6@example.invalid',now(),false);
insert into bcr_app.users(user_id) values(pg_temp.u(6));
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(6),'admin');
set local role authenticated;
select pg_temp.check_ok(public.bcr_account_delete_v1()->>'ok'='true','administrateur remplacé');
reset role;

-- Réveil : désactivé, erreur réseau sans exception, file vide ; photo archivée sans vente aboutie effacée.
update bcr_app.cleanup_settings set service_url='https://bcr-test.invalid',enabled=false;
select pg_temp.check_ok(bcr_app.cleanup_wake()='disabled','réveil désactivé');
update bcr_app.cleanup_settings set enabled=true;
update bcr_app.cleanup_tasks set next_at=now()-interval '1 second';
select pg_temp.check_ok(bcr_app.cleanup_wake()='network_error','échec réseau absorbé');
delete from bcr_app.cleanup_tasks;
select pg_temp.check_ok(bcr_app.cleanup_wake()='idle','file vide');
update bcr_app.photo_orders set status='expired',payment_intent=null,created_at=now()-interval '8 days' where media_id=pg_temp.m(3);
select pg_temp.check_ok(bcr_app.cleanup_wake()='network_error','archive sans vente : réveil');
select pg_temp.check_ok(not exists(select from bcr_app.media where media_id=pg_temp.m(3)),'archive sans vente effacée');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 52 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat,(select count(*) from pg_temp.checks) controles;
rollback;
