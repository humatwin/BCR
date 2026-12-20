-- En entier, en une transaction annulée. N'exige pas un staging vide : les comptes réels et les données
-- sportives ne sont pas modifiés. Les comptes, fiches, photos, extraits et cotes de test sont fictifs et
-- disparaissent au ROLLBACK. Exige l'absence de notification et de repère de cote (premier passage).
begin;
set local statement_timeout='30s';
do $$ begin
 if to_regclass('bcr_app.notifications') is null then raise exception 'Migration 21 requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-21-'||i)::uuid from generate_series(1,7) i)))
    or exists(select from bcr_app.notifications) or exists(select from bcr_app.notification_rating_marks)
    or exists(select from bcr_app.notification_devices)
    or exists(select from bcr_actif.registre where cle_interne like 'member|ZZ9921%')
 then raise exception 'Aucune notification, aucun appareil ni compte de test 21 requis'; end if;
end $$;
-- Les échecs sont relevés puis signalés tous ensemble à la fin.
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,service_role,anon;
grant usage on sequence failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then insert into pg_temp.failures(label) values(label); end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-21-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p21-'||i)::uuid $$;
create function pg_temp.tok(i int) returns text language sql immutable as $$ select md5('t21-'||i)||md5('t21b-'||i) $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.system() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"service_role"}',true); end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;
-- Rend dus les envois en attente (le temps ne passe pas dans une transaction de test).
create function pg_temp.due() returns void language sql as $$
  update bcr_app.notification_deliveries set not_before=clock_timestamp()-interval '1 second' where state='queued'
$$;
create function pg_temp.inbox(i int) returns setof bcr_app.notifications language sql as $$
  select * from bcr_app.notifications where user_id=pg_temp.u(i) order by created_at,notification_id
$$;

-- Comptes : 1 administrateur, 2 titulaire de la fiche 1, 3 photographe (rôle donné par la signature du contrat), 4 athlète sans fiche,
-- 5 titulaire de la fiche 3 (dissociée plus loin), 6 titulaire suspendu de la fiche 4, 7 sans inscription BCR.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr21-'||i||'@example.invalid',now(),false from generate_series(1,7) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,7) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,7) i;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select pg_temp.u(i),case when i=4 then 'en' else 'fr' end,'adult' from generate_series(1,6) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),
  (pg_temp.u(4),'athlete'),(pg_temp.u(5),'athlete'),(pg_temp.u(6),'athlete');
insert into bcr_app.events(event_id,title,starts_on) values(pg_temp.u(50),'Tournoi test 21','2026-12-12');
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur Vingtun '||i,'member|ZZ9921'||i from generate_series(1,5) i;
-- Double D1 validé (A : 1 et 2, B : 3 et 4) le 2026-12-12.
insert into bcr_stats.seats_v1(player,tournoi,jour,rencontre,discipline,origine,partner,opponents,won,pf,pa,gf,ga,
    roster,games,side,position_in_side)
  select pg_temp.pid(p),pg_temp.u(50),'2026-12-12','D1','DM','collecte',pg_temp.pid(pt),opp,w,42,30,2,0,
    jsonb_build_array(pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3),pg_temp.pid(4)),'[[21,15],[21,15]]',s,pos
  from (values (1,2,array[pg_temp.pid(3),pg_temp.pid(4)],true,'A',1),(2,1,array[pg_temp.pid(3),pg_temp.pid(4)],true,'A',2),
    (3,4,array[pg_temp.pid(1),pg_temp.pid(2)],false,'B',1),(4,3,array[pg_temp.pid(1),pg_temp.pid(2)],false,'B',2)) t(p,pt,opp,w,s,pos);

set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur Vingtun 1','ZZ99211')->>'status'='linked','titulaire fiche 1');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur Vingtun 3','ZZ99213')->>'status'='linked','titulaire fiche 3');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur Vingtun 4','ZZ99214')->>'status'='linked','titulaire fiche 4');
reset role;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(6);

-- 1. Heures de silence (22 h à 8 h, Montréal), hiver et été.
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-12-16 03:30+00')='2026-12-16 13:00+00','22 h 30 → 8 h');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-12-16 12:00+00')='2026-12-16 13:00+00','7 h → 8 h');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-12-16 13:00+00')='2026-12-16 13:00+00','8 h pile');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-12-16 15:00+00')='2026-12-16 15:00+00','journée');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-12-16 02:59+00')='2026-12-16 02:59+00','21 h 59');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-07-01 02:30+00')='2026-07-01 12:00+00','été 22 h 30');
select pg_temp.check_ok(bcr_app.notify_quiet_after('2026-03-08 06:30+00')='2026-03-08 12:00+00','changement d''heure');

-- 2. Réglages et appareils.
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_notifications_v1(integer,timestamptz,uuid)','execute')
  and not has_function_privilege('anon','public.bcr_notification_settings_v1()','execute')
  and has_function_privilege('anon','public.bcr_notification_unsubscribe_v1(uuid,text)','execute'),'invité');
select pg_temp.guest();
set local role authenticated;
select pg_temp.check_ok(public.bcr_notifications_v1()->>'code'='session_required','sans session');
select pg_temp.login(7);
select pg_temp.check_ok(public.bcr_notification_settings_v1()->>'code'='onboarding_required','sans inscription');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_notification_settings_v1() @> '{"ok":true,"devices":0,"email_available":true,
  "categories":[{"code":"photo","push":true,"email":false},{"code":"highlight","push":true,"email":false},
  {"code":"rating","push":true,"email":false},{"code":"account","push":true,"email":false}]}','défauts');
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('inconnue',true)->>'code'='invalid_input','catégorie inconnue');
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('rating')->>'code'='invalid_input','aucun canal');
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('rating',null,true) @> '{"push":true,"email":true}','courriel cote');
select pg_temp.check_ok(public.bcr_notification_device_v1('pas-un-jeton')->>'code'='invalid_input','jeton invalide');
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(1),'moon')->>'code'='invalid_input','environnement');
select pg_temp.check_ok(public.bcr_notification_device_v1(upper(pg_temp.tok(1)),'sandbox')->>'devices'='1','appareil 1');
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(2))->>'devices'='2','appareil 2');
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(1),'sandbox')->>'devices'='2','réenregistrement');
-- Le même iPhone connecté ensuite au compte 4 lui est transféré.
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(2))->>'devices'='1','transfert');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_notification_settings_v1()->>'devices'='1','appareil transféré');
-- Déconnexion du compte 4 sur l'appareil 3 qu'il n'a jamais enregistré : sans effet.
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(3),'production',false)->>'enabled'='false','retrait sans effet');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.notification_devices)=2,'deux appareils');
-- Plafond : au-delà de 10 appareils, le plus ancien est désactivé.
set local role authenticated;
select pg_temp.login(5);
select public.bcr_notification_device_v1(pg_temp.tok(10+i)) from generate_series(1,11) i;
reset role;
select pg_temp.check_ok((select count(*) filter(where disabled_at is null)=10 and count(*) filter(where disabled_reason='limit')=1
  from bcr_app.notification_devices where user_id=pg_temp.u(5)),'plafond d''appareils');

-- 3. Photos : publication, regroupement, doublon, retrait.
insert into bcr_app.photographer_contracts(version,body) select 'v21','Texte de test 21'
  where not exists(select from bcr_app.photographer_contracts);
select set_config('bcr.contract',(bcr_app.latest_contract()).version,true);
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_accept_contract_v1(current_setting('bcr.contract'),true)->>'ok'='true','contrat');
reset role;
-- Photos déjà traitées (étape 7 simulée) : pa, pb pour la fiche 1, pc pour la fiche 2 sans titulaire.
insert into bcr_app.media(media_id,author_id,author_role,kind)
  select pg_temp.u(200+i),pg_temp.u(3),'photographer','photo' from generate_series(1,4) i;
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at)
  select pg_temp.u(200+i),'player','image/jpeg',1000,'ready',now()+interval '1 day' from generate_series(1,4) i;
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_attribute_v1(pg_temp.u(201),array[pg_temp.pid(1),pg_temp.pid(2)])->>'ok'='true','attribution a');
select pg_temp.check_ok(public.bcr_media_attribute_v1(pg_temp.u(202),array[pg_temp.pid(1)])->>'ok'='true','attribution b');
select pg_temp.check_ok(public.bcr_media_attribute_v1(pg_temp.u(203),array[pg_temp.pid(2)])->>'ok'='true','attribution c');
-- Attribuée mais non publiée : rien.
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.notifications),'aucune notification avant publication');
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(201),true)->>'visible'='true','publication a');
reset role;
select pg_temp.check_ok((select count(*)=1 and min(category)='photo' and min((payload->>'count')::int)=1
  and min(group_until)>clock_timestamp()+interval '59 minutes' from pg_temp.inbox(2)),'photo a notifiée, fenêtre d''une heure');
select pg_temp.check_ok(not exists(select from bcr_app.notifications where user_id<>pg_temp.u(2)),'fiche sans titulaire, photographe');
select pg_temp.check_ok((select count(*)=1 and min(not_before)>=min(n.group_until)
  from bcr_app.notification_deliveries d join bcr_app.notifications n using(notification_id)
  where d.user_id=pg_temp.u(2) and d.channel='push') and not exists(select from bcr_app.notification_deliveries where channel='email'),
  'push après la fenêtre, pas de courriel photo');
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(202),true)->>'visible'='true','publication b');
-- Republication de a : même fait, aucune nouvelle notification.
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(201),false)->>'visible'='false','dépublication a');
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(201),true)->>'visible'='true','republication a');
reset role;
select pg_temp.check_ok((select count(*)=1 and min((payload->>'count')::int)=2 and min(jsonb_array_length(payload->'media'))=2
  from pg_temp.inbox(2)),'photos regroupées, doublon ignoré');
-- Nom ajouté sur une photo déjà publiée : la photo d (publiée sans la fiche 1) le reçoit ensuite.
set local role authenticated;
select public.bcr_media_attribute_v1(pg_temp.u(204),array[pg_temp.pid(2)]);
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(204),true)->>'visible'='true','publication d');
select pg_temp.check_ok(public.bcr_media_attribute_v1(pg_temp.u(204),array[pg_temp.pid(2),pg_temp.pid(1)])->>'ok'='true','ajout fiche 1');
reset role;
select pg_temp.check_ok((select min((payload->>'count')::int)=3 from pg_temp.inbox(2)),'ajout après publication');
-- Une erreur de notification ne bloque jamais la publication (essai annulé ensuite).
savepoint panne;
create or replace function bcr_app.notify_photo(target uuid,player text) returns void language plpgsql as $$
begin raise exception 'panne simulée'; end $$;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.u(203),true)->>'visible'='true','publication malgré une panne');
reset role;
rollback to savepoint panne;

-- 4. Envoi push : rien n'est dû avant la fin de la fenêtre.
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notify_claim_v1()->'items'='[]','rien de dû');
reset role;
select pg_temp.check_ok(not has_function_privilege('authenticated','public.bcr_notify_claim_v1(text[],integer)','execute')
  and not has_function_privilege('anon','public.bcr_notify_result_v1(bigint,text,text,text[])','execute'),'file réservée au service');
set local role authenticated;
select pg_temp.login(2);
-- Le titulaire retire son nom de la photo b : le compte suit les photos encore visibles.
select pg_temp.check_ok(public.bcr_media_untag_v1(pg_temp.u(202),pg_temp.pid(1))->>'removed'='true','retrait du nom');
reset role;
select pg_temp.due();
set local role service_role;
select pg_temp.system();
select set_config('bcr.claim',public.bcr_notify_claim_v1(array['push'],10)::text,true);
reset role;
select pg_temp.check_ok(current_setting('bcr.claim')::jsonb @> jsonb_build_object('ok',true,'items',jsonb_build_array(
  jsonb_build_object('channel','push','category','photo','locale','fr','attempt',1,'badge',1,
    'title','Nouvelles photos','body','2 nouvelles photos de toi ont été publiées.',
    'devices',jsonb_build_array(jsonb_build_object('token',pg_temp.tok(1),'environment','sandbox'))))),'lot push '||current_setting('bcr.claim'));
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.claim')::jsonb->'items')=1
  and current_setting('bcr.claim')::jsonb::text !~ 'Joueur|Tournoi|example','un envoi, aucun nom ni courriel');
select pg_temp.check_ok((select state='sending' from bcr_app.notification_deliveries
  where delivery_id=(current_setting('bcr.claim')::jsonb->'items'->0->>'id')::bigint),'réservé');
set local role service_role;
select pg_temp.check_ok(public.bcr_notify_claim_v1()->'items'='[]','pas de double réservation');
select pg_temp.check_ok(public.bcr_notify_result_v1((current_setting('bcr.claim')::jsonb->'items'->0->>'id')::bigint,'bogus')->>'code'
  ='invalid_input','résultat inconnu');
select pg_temp.check_ok(public.bcr_notify_result_v1((current_setting('bcr.claim')::jsonb->'items'->0->>'id')::bigint,'sent')->>'state'
  ='sent','envoyé');
select pg_temp.check_ok(public.bcr_notify_result_v1((current_setting('bcr.claim')::jsonb->'items'->0->>'id')::bigint,'sent')->>'code'
  ='invalid_input','résultat rejoué refusé');
reset role;

-- 5. Décisions sur le compte : signalement de match et dossier d'association.
select set_config('bcr.claim5',(select claim_id::text from bcr_app.player_claims where user_id=pg_temp.u(5) and id_bcr=pg_temp.pid(3)),true);
set local role authenticated;
select pg_temp.login(2);
select set_config('bcr.report',public.bcr_match_report_v1(pg_temp.u(50),'2026-12-12','D1',pg_temp.pid(1),'wrong_score')->>'report_id',true);
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.report')::uuid,'confirm')->>'status'='confirmed','signalement confirmé');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.report')::uuid,'confirm')->>'status'='confirmed','décision rejouée');
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.claim5')::uuid,'detach',gen_random_uuid())->>'ok'='true','dissociation');
reset role;
select pg_temp.check_ok((select count(*)=1 from pg_temp.inbox(2) where category='account'
  and payload @> jsonb_build_object('kind','match_report','status','confirmed','report_id',current_setting('bcr.report'))),'avis de signalement, sans doublon');
select pg_temp.check_ok((select count(*)=1 from pg_temp.inbox(5) where payload @> '{"kind":"profile_review","decision":"detach"}'),'avis de dissociation');
select pg_temp.check_ok(bcr_app.notification_item((select n from pg_temp.inbox(5) n)) @> '{"title":{"fr":"Ta fiche"},
  "body":{"fr":"Ta fiche a été dissociée de ton compte après examen."},"read":false}','texte de dissociation');
-- Le titulaire 5 coupe le push de son compte : l'envoi en attente est annulé.
set local role authenticated;
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('account',false) @> '{"push":false,"email":false}','push compte coupé');
reset role;
select pg_temp.check_ok((select state='skipped' and code='preference_off' from bcr_app.notification_deliveries
  where user_id=pg_temp.u(5)),'envoi annulé');

-- 6. Cotes : premier passage mémorisé sans notification, puis une notification qui regroupe les disciplines.
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total) values
  (pg_temp.pid(1),'singles','2026-12-07',1532.4,120,0.06,2,10),(pg_temp.pid(4),'singles','2026-12-07',1500,120,0.06,1,1);
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_notify_ratings_v1()->>'code'='role_denied','cote : compte refusé');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_notify_ratings_v1() @> '{"ok":true,"seeded":true,"notifications":0}','premier passage');
reset role;
select pg_temp.check_ok((select rating=1532 from bcr_app.notification_rating_marks where id_bcr=pg_temp.pid(1) and pool='singles'),'repère');
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total) values
  (pg_temp.pid(1),'singles','2026-12-14',1550.2,110,0.06,2,12),(pg_temp.pid(1),'doubles','2026-12-14',1490.4,200,0.06,3,3),
  (pg_temp.pid(4),'singles','2026-12-14',1600,110,0.06,1,2);
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notify_ratings_v1() @> '{"ok":true,"seeded":false,"changed":3,"notifications":1}','changements');
select pg_temp.check_ok(public.bcr_notify_ratings_v1() @> '{"changed":0,"notifications":0}','rejeu sans effet');
reset role;
select pg_temp.check_ok(bcr_app.notification_item((select n from pg_temp.inbox(2) n where category='rating')) @> jsonb_build_object(
  'body',jsonb_build_object('fr','Simple 1550 (+18) · Double 1490 (nouvelle)','en','Singles 1550 (+18) · Doubles 1490 (new)'),
  'data',jsonb_build_object('changes',jsonb_build_array(jsonb_build_object('player',pg_temp.pid(1),'pool','singles','before',1532,
    'after',1550,'provisional',true)))),'texte de cote');
select pg_temp.check_ok(not exists(select from bcr_app.notifications where user_id=pg_temp.u(6)),'compte suspendu ignoré');
select pg_temp.check_ok((select count(*)=2 from bcr_app.notification_deliveries d join bcr_app.notifications n using(notification_id)
  where n.category='rating'),'cote : push et courriel');
select pg_temp.check_ok(bcr_app.notification_text('rating','{"changes":[{"pool":"mixed","before":1600,"after":1580}]}')->'body'->>'fr'
  ='Mixte 1580 (−20)','baisse');
select pg_temp.check_ok(bcr_app.notification_text('photo','{"count":1}')->'body'->>'en'='A new photo of you was published.','anglais');

-- 7. Envoi : push et courriel, nouvel essai, jeton refusé, désabonnement.
select pg_temp.due();
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notify_claim_v1(array['sms'])->>'code'='invalid_input','canal inconnu');
select set_config('bcr.claim',public.bcr_notify_claim_v1(array['push','email'],50)::text,true);
reset role;
create temporary table claimed as select (e->>'id')::bigint id,e->>'channel' channel,e->>'category' category,e
  from jsonb_array_elements(current_setting('bcr.claim')::jsonb->'items') e;
grant select on claimed to service_role,anon;
select pg_temp.check_ok((select count(*)=3 from claimed) and (select count(*)=1 from claimed where channel='email'),'lot mixte');
select pg_temp.check_ok((select e @> jsonb_build_object('email','bcr21-2@example.invalid','title','Ta cote BCR a changé','locale','fr','badge',3)
  and e->>'unsubscribe_token' is not null from claimed where channel='email'),'courriel');
set local role service_role;
select pg_temp.check_ok(public.bcr_notify_result_v1((select id from claimed where channel='push' and category='rating'),'retry','apns_unavailable')->>'state'
  ='queued','nouvel essai');
select pg_temp.check_ok(public.bcr_notify_result_v1((select id from claimed where channel='push' and category='account'),'sent',null,
  array[pg_temp.tok(1)])->>'devices_disabled'='1','jeton refusé');
select pg_temp.check_ok(public.bcr_notify_result_v1((select id from claimed where channel='email'),'skipped','log_only')->>'state'='skipped','courriel journal');
reset role;
select pg_temp.check_ok((select attempts=1 and not_before>clock_timestamp()+interval '1 minute' from bcr_app.notification_deliveries
  where delivery_id=(select id from claimed where channel='push' and category='rating')),'délai croissant');
select pg_temp.check_ok((select disabled_reason='invalid' from bcr_app.notification_devices where token=pg_temp.tok(1)),'appareil désactivé');
select pg_temp.due();
set local role service_role;
select pg_temp.check_ok(public.bcr_notify_claim_v1() @> '{"items":[],"skipped":1}','sans appareil actif');
reset role;
select pg_temp.check_ok((select code='no_device' from bcr_app.notification_deliveries where delivery_id=(select id from claimed where channel='push' and category='rating')),'clos sans appareil');
-- Réservation abandonnée (service arrêté) : reprise après 15 minutes, puis échec au plafond d'essais.
select bcr_app.notify(pg_temp.u(4),'account','{"kind":"match_report","status":"rejected"}');
select pg_temp.due();
set local role service_role;
select set_config('bcr.claim4',public.bcr_notify_claim_v1()::text,true);
reset role;
select pg_temp.check_ok(current_setting('bcr.claim4')::jsonb->'items'->0 @> '{"locale":"en","title":"Report reviewed","body":"Your report was not upheld."}','anglais push');
update bcr_app.notification_deliveries set claimed_at=clock_timestamp()-interval '16 minutes',attempts=4 where state='sending';
set local role service_role;
select pg_temp.check_ok(public.bcr_notify_claim_v1()->'items'->0->>'attempt'='5','reprise');
select pg_temp.check_ok(public.bcr_notify_result_v1((current_setting('bcr.claim4')::jsonb->'items'->0->>'id')::bigint,'retry')->>'state'='failed','plafond');
reset role;
-- Lu dans l'app avant le départ : le push n'est pas envoyé.
select bcr_app.notify(pg_temp.u(4),'account','{"kind":"profile_review","decision":"approve"}');
set local role authenticated;
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_notifications_read_v1() @> '{"ok":true,"marked":2,"unread":0}','tout lu');
reset role;
select pg_temp.due();
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notify_claim_v1() @> '{"items":[],"skipped":1}','déjà lu');
reset role;
-- Désabonnement par le lien, sans session.
set local role anon;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_notification_unsubscribe_v1(gen_random_uuid())->>'ok'='true','jeton inconnu, même réponse');
select pg_temp.check_ok(public.bcr_notification_unsubscribe_v1(gen_random_uuid(),'x')->>'code'='invalid_input','catégorie inconnue');
select pg_temp.check_ok(public.bcr_notification_unsubscribe_v1((select e->>'unsubscribe_token' from claimed where channel='email')::uuid,'rating')->>'ok'='true','désabonnement');
reset role;
select pg_temp.check_ok(not bcr_app.notification_pref(pg_temp.u(2),'rating','email') and bcr_app.notification_pref(pg_temp.u(2),'rating','push'),'courriel coupé, push gardé');

-- 8. Moments forts : muets sans consentement, puis une seule notification par joueur titulaire.
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role,anon;
set local role authenticated;
select pg_temp.login(1);
select set_config('bcr.rec',public.bcr_video_recording_v1(pg_temp.u(50),'mp4',600000,'2026-12-12','D1')->>'recording_id',true);
select set_config('bcr.clip',public.bcr_video_clip_v1(current_setting('bcr.rec')::uuid,0,10000)->>'clip_id',true);
reset role;
insert into facts values('bcr-clips',current_setting('bcr.clip')||'/clip.mp4','{"mime":"video/mp4","bytes":100000}'),
  ('bcr-clips',current_setting('bcr.clip')||'/poster.webp','{"mime":"image/webp","bytes":5000}');
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.clip')::uuid)->>'state'='ready','extrait prêt');
reset role;
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.clip')::uuid,'smash') @> '{"state":"approved","players":4}','moment approuvé');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.notifications where category='highlight'),'muet sans consentement');
create or replace function bcr_app.highlight_consented(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$ select true $$;
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.clip')::uuid,'suspend')->>'visible'='false','suspendu');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.clip')::uuid,'restore')->>'visible'='true','rétabli');
select public.bcr_admin_highlight_review_v1(current_setting('bcr.clip')::uuid,'suspend');
select public.bcr_admin_highlight_review_v1(current_setting('bcr.clip')::uuid,'restore');
reset role;
select pg_temp.check_ok((select count(*)=1 and min(payload->>'player')=pg_temp.pid(1) from bcr_app.notifications where category='highlight')
  and exists(select from pg_temp.inbox(2) where category='highlight'),'moment fort : titulaire seulement, une fois');
-- Suspendu avant l'envoi : clos sans push.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_notification_device_v1(pg_temp.tok(1),'sandbox')->>'enabled'='true','appareil réactivé');
select pg_temp.login(1);
select public.bcr_admin_highlight_review_v1(current_setting('bcr.clip')::uuid,'suspend');
reset role;
select pg_temp.due();
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notify_claim_v1() @> '{"items":[],"skipped":1}','moment retiré avant l''envoi');
reset role;

-- 9. Boîte de réception : curseur, non lus, lecture ciblée.
select set_config('bcr.other',(select notification_id::text from bcr_app.notifications where user_id=pg_temp.u(5) limit 1),true);
set local role authenticated;
select pg_temp.login(2);
select set_config('bcr.p1',public.bcr_notifications_v1(2)::text,true);
select pg_temp.check_ok((current_setting('bcr.p1')::jsonb->>'unread')::int=4 and jsonb_array_length(current_setting('bcr.p1')::jsonb->'items')=2
  and current_setting('bcr.p1')::jsonb->'next' is not null,'page 1');
select set_config('bcr.p2',public.bcr_notifications_v1(2,(current_setting('bcr.p1')::jsonb->'next'->>'before')::timestamptz,
  (current_setting('bcr.p1')::jsonb->'next'->>'before_id')::uuid)::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.p2')::jsonb->'items')=2 and current_setting('bcr.p2')::jsonb->'next'='null'::jsonb
  and not (current_setting('bcr.p2')::jsonb->'items'->0->'id' <@ (select jsonb_agg(e->'id') from jsonb_array_elements(current_setting('bcr.p1')::jsonb->'items') e)),
  'page 2 sans doublon');
select pg_temp.check_ok(public.bcr_notifications_v1(0)->>'code'='invalid_input','limite');
select pg_temp.check_ok(public.bcr_notifications_read_v1(array[(current_setting('bcr.p1')::jsonb->'items'->0->>'id')::uuid,
  current_setting('bcr.other')::uuid]) @> '{"marked":1,"unread":3}','lecture ciblée, pas celle d''autrui');
select pg_temp.check_ok(public.bcr_notifications_read_v1(array[]::uuid[])->>'code'='invalid_input','liste vide');
reset role;

-- 10. Suivi et purge.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_notifications_v1() @> '{"ok":true,"created":{"photo":1,"rating":1,"highlight":1}}','suivi administrateur');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_admin_notifications_v1()->>'code'='role_denied','suivi refusé');
reset role;
update bcr_app.notifications set created_at=clock_timestamp()-interval '91 days' where user_id=pg_temp.u(4);
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_notifications_cleanup_v1() @> '{"ok":true,"notifications":2}','purge 90 jours');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.notification_deliveries d where not exists(
  select from bcr_app.notifications n where n.notification_id=d.notification_id)),'envois purgés avec leur notification');

-- 11. Droits : aucune table lisible par les clients, RLS active partout.
select pg_temp.check_ok(not exists(select from pg_class c join pg_namespace s on s.oid=c.relnamespace
  where s.nspname='bcr_app' and c.relkind='r' and c.relname like 'notification%' and not c.relrowsecurity),'RLS');
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.notifications','select'),'table fermée '||r)
  from unnest(array['anon','authenticated','service_role']) r;
do $$ begin
 if exists(select from pg_temp.failures) then
  raise exception 'Échecs : %',(select string_agg(label,' | ' order by n) from pg_temp.failures);
 end if;
end $$;
select 'Suite 21 réussie' as resultat;
rollback;
