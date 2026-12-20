-- En entier, sur staging vide seulement, après 15. Ni compte, ni joueur, ni échec, ni suspension persistants.
begin;
set local statement_timeout='20s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from bcr_app.users) or exists(select from bcr_actif.reception)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from bcr_actif.observations) or exists(select from bcr_actif.journees)
    or exists(select from bcr_app.claim_failures) or exists(select from bcr_app.account_suspensions)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-15-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p15-'||i)::uuid $$;
create function pg_temp.ev() returns uuid language sql immutable as $$ select md5('t15')::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;

-- 1. Jeu de données. Tournoi du 2 au 6 janvier 2025, huit fiches dont deux homonymes.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr15-'||i||'@example.invalid',now(),false from generate_series(1,9) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,9) i;
set local search_path=pg_catalog,bcr_actif;
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on) values
 (-1,pg_temp.ev(),' Tournoi Fiabilité ','test','2025-01-02','2025-01-06');
insert into registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),case when i<=2 then 'Same Name' else 'Joueur '||i end,'member|QC300'||i
  from generate_series(1,8) i;
create function pg_temp.send(k text, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',pg_temp.ev(),d,k,code,
  (select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 if pg_temp.send('ts-a','2025-01-02','SMA',array[1,3],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send('ts-b','2025-01-02','DMA',array[3,1,4,5],'[[18,21],[21,15],[19,21]]')<>'intégré'
 or pg_temp.send('ts-c','2025-01-03','MXB',array[6,7,4,5],'[[15,11],[15,13]]')<>'intégré'
 then raise exception 'Fixtures refusées'; end if;
end $$;
set constraints all immediate;
-- Version 1 de chaque match intégré, conforme à la réception (bcr_stats.eligible_v1), puis les autres états.
insert into observations(tid,j,ref,version,detail,etat,recu)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'tour','R16','bloc','9:00','score',manches,
  'gagnant',vainqueur,'special',false,
  'membres',(select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
   from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),
  'intégré',now()-interval '1 hour' from resultats;
insert into observations(tid,j,ref,version,detail,etat,recu) values
 (pg_temp.ev(),'2025-01-02','ts-d','1','{"tableau":"SDA","tour":"QF","bloc":"10:00","membres":["QC3001","QC3002"],"noms":["Same Name","Same Name"]}','sans gagnant',now()),
 (pg_temp.ev(),'2025-01-02','ts-e','1','{"tableau":"SMA","tour":"QF","bloc":"10:30","membres":["QC3006","QC3007"]}','statut spécial',now()),
 (pg_temp.ev(),'2025-01-02','ts-f','1','{"tableau":"Tableau X","tour":"QF","membres":["QC3006","QC9999"]}','identités à rapprocher',now());
do $$ begin if bcr_stats.refresh_v1()<>3 then raise exception 'Jeu incomplet'; end if; end $$;
-- Après publication, le score du simple validé change à la source : nouvelle version refusée par la réception.
insert into observations(tid,j,ref,version,detail,etat,recu) values
 (pg_temp.ev(),'2025-01-02','ts-a','2','{"tableau":"SMA","tour":"R16","bloc":"9:00","membres":["QC3001","QC3003"]}','à vérifier',now());
insert into journees(tid,j,lu,etat,n,erreurs) values
 (pg_temp.ev(),'2025-01-02',now()-interval '5 minutes','ok',6,0),
 (pg_temp.ev(),'2025-01-03',now()-interval '2 minutes','HTTP 500',3,2),
 (pg_temp.ev(),'2025-01-04',now()-interval '1 minute','page vide ou partielle',0,5),
 (pg_temp.ev(),'2025-01-05',null,null,null,0);
reset search_path;
-- Comptes : 2 titulaire de la fiche 1, 3 administrateur, 6 à 9 athlètes sans fiche.
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band) select id,'fr','adult' from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete'),(pg_temp.u(3),'admin'),
  (pg_temp.u(6),'athlete'),(pg_temp.u(7),'athlete'),(pg_temp.u(8),'athlete'),(pg_temp.u(9),'athlete');

-- 2. État des matchs et fraîcheur, pour un invité.
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select set_config('bcr.s',public.bcr_event_status_v1(pg_temp.ev())::text,true);
select pg_temp.check_ok(current_setting('bcr.s')::jsonb#>>'{event,title}'='Tournoi Fiabilité','titre');
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.s')::jsonb->'days')=4,'quatre journées');
select pg_temp.check_ok(current_setting('bcr.s')::jsonb#>'{days,0,counts}'=
  '{"validated":1,"correction_pending":1,"pending":1,"no_result":1,"special":1}'::jsonb,'compte du 2 janvier');
select pg_temp.check_ok(current_setting('bcr.s')::jsonb#>>'{days,0,collection,state}'='ok'
  and current_setting('bcr.s')::jsonb#>>'{days,1,collection,state}'='error'
  and current_setting('bcr.s')::jsonb#>>'{days,2,collection,state}'='stopped'
  and current_setting('bcr.s')::jsonb#>>'{days,3,collection,state}'='not_read'
  and current_setting('bcr.s')::jsonb#>>'{days,3,collection,checked_at}' is null,'états de collecte');
select pg_temp.check_ok(position('HTTP' in current_setting('bcr.s'))=0 and position('partielle' in current_setting('bcr.s'))=0,'message interne masqué');
select pg_temp.check_ok(current_setting('bcr.s')::jsonb#>'{days,1,counts}'=
  '{"validated":1,"correction_pending":0,"pending":0,"no_result":0,"special":0}'::jsonb,'compte du 3 janvier');
select set_config('bcr.d',public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02')::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.d')::jsonb->'items')=5
  and current_setting('bcr.d')::jsonb->'next_offset'='null'::jsonb,'cinq rencontres');
select pg_temp.check_ok(current_setting('bcr.d')::jsonb->'items' @> '[{"match":"off-ts-a","status":"correction_pending","kind":"singles"},
  {"match":"off-ts-b","status":"validated","kind":"doubles","gender":"men"},
  {"match":"off-ts-d","status":"no_result","kind":"singles","gender":"women","round":"QF","slot":"10:00"},
  {"match":"off-ts-e","status":"special"},{"match":"off-ts-f","status":"pending","kind":null}]'::jsonb,'états par rencontre');
select pg_temp.check_ok(position('QC300' in current_setting('bcr.d'))=0 and position('Same Name' in current_setting('bcr.d'))=0
  and position('QC9999' in current_setting('bcr.d'))=0,'aucun nom ni numéro de la source');
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02','pending')->'items')=1,'filtre par état');
select pg_temp.check_ok(public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02',null,2,0)->>'next_offset'='2'
  and public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02',null,2,4)#>>'{items,0,match}'='off-ts-f','pagination');
select pg_temp.check_ok(public.bcr_event_day_v1(pg_temp.ev(),'2025-01-05')->'items'='[]'::jsonb
  and public.bcr_event_day_v1(pg_temp.ev(),'2025-01-05')#>>'{collection,state}'='not_read','journée vide mais suivie');
select pg_temp.check_ok(public.bcr_event_day_v1(pg_temp.ev(),'2025-01-09')->>'code'='event_unavailable','journée inconnue');
select pg_temp.check_ok(public.bcr_event_status_v1(md5('inconnu')::uuid)->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02','live')->>'code'='invalid_input'
  and public.bcr_event_day_v1(pg_temp.ev(),null)->>'code'='invalid_input'
  and public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02',null,101)->>'code'='invalid_input','paramètres');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02','off-ts-a') @> '{"ok":true,"source_status":"correction_pending","games":[[21,10],[21,18]]}','résultat validé conservé, correction annoncée');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02','off-ts-b')->>'source_status'='validated','fiche validée');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02','off-ts-f')->>'code'='match_unavailable','non validé sans fiche');
reset role;
select pg_temp.check_ok(bcr_app.match_source(pg_temp.ev(),'2025-01-02','absent')->>'status'='unknown'
  and bcr_app.match_source(pg_temp.ev(),'2025-01-02','lot1-1')->>'status'='unknown','clé inconnue');
select pg_temp.check_ok(bcr_app.source_status(false,false,'intégré')='pending'
  and bcr_app.source_status(true,true,'doublon')='validated'
  and bcr_app.source_status(false,true,'sans gagnant')='correction_pending','règle commune');

-- 3. Suivi d'un signalement quand la source change.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3001')->>'status'='linked','titulaire de la fiche 1');
select set_config('bcr.r',public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02','off-ts-b',pg_temp.pid(1),'wrong_score')->>'report_id',true);
select pg_temp.check_ok(public.bcr_my_match_reports_v1()#>'{items,0,source}' @> '{"status":"validated","changed_since_report":false}','source inchangée');
reset role;
insert into bcr_actif.observations(tid,j,ref,version,detail,etat,recu)
  values(pg_temp.ev(),'2025-01-02','ts-b','2','{"tableau":"DMA"}','à vérifier',clock_timestamp()+interval '1 second');
set local role authenticated;
select pg_temp.check_ok(public.bcr_my_match_reports_v1()#>'{items,0,source}' @> '{"status":"correction_pending","changed_since_report":true}','nouvelle version vue par le titulaire');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_match_reports_v1()#>'{items,0,source}' @> '{"status":"correction_pending","changed_since_report":true}'
  and public.bcr_admin_match_reports_v1()#>>'{items,0,still_published}'='true','nouvelle version vue par l''administrateur');

-- 4. Association : échecs comptés, blocage, alertes.
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3999')->>'code'='unavailable','numéro inconnu');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Autre Nom','QC3001')->>'code'='unavailable','mauvais nom');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3001')->>'code'='unavailable','fiche déjà détenue');
select pg_temp.check_ok(public.bcr_claim_profile_v1('x','1')->>'code'='unavailable','format invalide, non compté');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3998')->>'code'='unavailable','4e échec');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3997')->>'code'='unavailable','5e échec');
select set_config('bcr.l',public.bcr_claim_profile_v1('Joueur 8','QC3008')::text,true);
select pg_temp.check_ok(current_setting('bcr.l')::jsonb->>'code'='claim_locked'
  and (current_setting('bcr.l')::jsonb->>'retry_after')::timestamptz between now()+interval '50 minutes' and now()+interval '61 minutes',
  'blocage horaire, même avec les bons renseignements');
select pg_temp.check_ok(public.bcr_request_profile_v1(pg_temp.pid(8))->>'status'='pending','examen manuel toujours possible');
select pg_temp.login(7);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC3001')->>'code'='unavailable','second compte sur la fiche 1');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur 8','QC3008')->>'status'='linked','un autre compte n''est pas bloqué');
reset role;
-- Plafond de 24 heures : 19 échecs anciens de plus d'une heure, puis un 20e.
insert into bcr_app.claim_failures(user_id,reason,attempted_at)
  select pg_temp.u(9),'no_match',clock_timestamp()-make_interval(hours=>2,mins=>i) from generate_series(1,19) i;
insert into bcr_app.claim_failures(user_id,reason,attempted_at) values(pg_temp.u(9),'no_match',now()-interval '40 days');
set local role authenticated;
select pg_temp.login(9);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur 4','QC3009')->>'code'='unavailable','20e échec de la journée');
select set_config('bcr.l',public.bcr_claim_profile_v1('Joueur 4','QC3004')::text,true);
select pg_temp.check_ok(current_setting('bcr.l')::jsonb->>'code'='claim_locked'
  and (current_setting('bcr.l')::jsonb->>'retry_after')::timestamptz between now()+interval '21 hours' and now()+interval '22 hours','blocage de 24 heures');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.claim_failures where user_id=pg_temp.u(9))=20,'purge au-delà de 30 jours');
select pg_temp.check_ok((select count(*) from bcr_app.claim_failures where user_id=pg_temp.u(6))=5
  and (select array_agg(reason order by failure_id) from bcr_app.claim_failures where user_id=pg_temp.u(6))
    ='{no_match,no_match,held,no_match,no_match}','causes enregistrées');
select pg_temp.check_ok(not exists(select from bcr_app.player_claims where user_id=pg_temp.u(6) and status='linked'),'aucune association pendant le blocage');
set local role authenticated;
select pg_temp.login(3);
select set_config('bcr.a',public.bcr_admin_claim_alerts_v1()::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.a')::jsonb->'profiles')=1
  and current_setting('bcr.a')::jsonb#>'{profiles,0}' @> jsonb_build_object('id_bcr',pg_temp.pid(1),'accounts',2,'failures',3,
    'held_attempts',true,'holder',pg_temp.u(2)),'fiche 1 visée par deux comptes');
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.a')::jsonb->'locked_accounts')=2
  and current_setting('bcr.a')::jsonb->'locked_accounts' @> jsonb_build_array(jsonb_build_object('user_id',pg_temp.u(9),'failures_24h',20)),'comptes bloqués');
select pg_temp.check_ok(public.bcr_admin_claim_alerts_v1(0)->>'code'='invalid_input','période invalide');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_admin_claim_alerts_v1()->>'code'='role_denied','alertes réservées');

-- 5. Suspension d'un compte.
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(2),'suspend')->>'code'='invalid_input','motif obligatoire');
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(3),'suspend','test')->>'code'='account_unavailable','pas soi-même');
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(md5('x')::uuid,'suspend','test')->>'code'='account_unavailable','compte inconnu');
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(2),'suspend','Usurpation signalée')->>'suspended'='true','suspension');
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(2),'suspend','Encore')->>'suspended'='true','répétition sans doublon');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_my_match_reports_v1()->>'code'='session_required'
  and public.bcr_match_report_withdraw_v1(current_setting('bcr.r')::uuid)->>'code'='session_required'
  and public.bcr_claim_profile_v1('Same Name','QC3002')->>'code'='role_denied','écritures et lectures du compte fermées');
select pg_temp.check_ok(public.bcr_account_suspension_v1() @> '{"ok":true,"suspended":true}'
  and position('Usurpation' in public.bcr_account_suspension_v1()::text)=0,'le compte sait qu''il est suspendu, sans la note');
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(6),'suspend','x')->>'code'='role_denied','suspendu sans droit');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(2),'restore')->>'code'='role_denied','réservé à l''administrateur');
select pg_temp.check_ok(public.bcr_account_suspension_v1() @> '{"ok":true,"suspended":false}','compte actif');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_account_suspend_v1(pg_temp.u(2),'restore')->>'suspended'='false','rétablissement');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_account_suspensions_v1(pg_temp.u(2))->'items')=2
  and public.bcr_admin_account_suspensions_v1()#>>'{items,0,action}'='restore'
  and public.bcr_admin_account_suspensions_v1()#>>'{items,1,note}'='Usurpation signalée','historique');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_my_match_reports_v1()->>'ok'='true','accès rétabli');
reset role;
select pg_temp.check_ok((select count(*) from bcr_stats.seats_v1)=10 and (select count(*) from bcr_actif.resultats)=3,'résultats inchangés');
-- Actualisation suivante des statistiques : les deux matchs modifiés à la source sortent de la publication.
do $$ begin if bcr_stats.refresh_v1()<>1 then raise exception 'Actualisation inattendue'; end if; end $$;
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02','off-ts-a')->>'code'='match_unavailable'
  and public.bcr_event_day_v1(pg_temp.ev(),'2025-01-02','correction_pending')->'items' @>
    '[{"match":"off-ts-a"},{"match":"off-ts-b"}]'::jsonb
  and public.bcr_event_status_v1(pg_temp.ev())#>'{days,0,counts,validated}'='0'::jsonb,'retirés en attente de correction');
reset role;

-- 6. Privilèges, contexte et déclencheur Supabase.
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_account_suspension_v1()','execute')
  and not has_function_privilege('anon','public.bcr_admin_claim_alerts_v1(integer,integer,integer)','execute')
  and has_function_privilege('anon','public.bcr_event_day_v1(uuid,date,text,integer,integer)','execute')
  and not has_function_privilege('authenticated','bcr_app.claim_denied(uuid,text,text)','execute')
  and not has_function_privilege('anon','bcr_app.match_source(uuid,date,text)','execute'),'droits des fonctions');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_app.claim_failures','select')
  and not has_table_privilege('anon','bcr_app.account_suspensions','select')
  and (select relrowsecurity from pg_class where oid='bcr_app.claim_failures'::regclass)
  and (select relrowsecurity from pg_class where oid='bcr_app.account_suspensions'::regclass),'tables privées sous RLS');
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname in ('bcr_event_status_v1','bcr_event_day_v1',
   'bcr_match_v1','bcr_my_match_reports_v1','bcr_admin_match_reports_v1','bcr_claim_profile_v1','bcr_admin_claim_alerts_v1',
   'bcr_admin_account_suspend_v1','bcr_admin_account_suspensions_v1','bcr_account_suspension_v1')
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))),'fonctions sécurisées');
select pg_temp.check_ok(not has_function_privilege('anon','public.rls_auto_enable()','execute')
  and not has_function_privilege('authenticated','public.rls_auto_enable()','execute'),'rls_auto_enable fermé aux clients');
-- Le déclencheur s'exécute encore sans droit EXECUTE pour le rôle qui crée la table : aucune erreur.
-- Il n'active la RLS que sur les tables qu'il peut modifier (propriétaire postgres), comme avant 15.
grant create on schema public to authenticated;
set local role authenticated;
create table public.bcr15_probe_client(x int);
reset role;
create table public.bcr15_probe(x int);
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='public.bcr15_probe'::regclass),'RLS automatique toujours actif');
select 'OK' as bcr_reliability_15;
rollback;
