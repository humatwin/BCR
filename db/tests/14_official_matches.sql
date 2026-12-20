-- En entier, sur staging vide seulement, après 14. Ni compte, ni signalement, ni joueur persistants.
begin;
set local statement_timeout='15s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from bcr_app.users) or exists(select from bcr_actif.reception)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from bcr_app.match_reports) or exists(select from bcr_app.discipline_labels)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-14-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p14-'||i)::uuid $$;
create function pg_temp.ev() returns uuid language sql immutable as $$ select md5('t14')::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.rule(label text) returns text language sql immutable as $$
 select coalesce(r->>'kind','?')||'/'||coalesce(r->>'gender','?')||'/'||coalesce(r->>'age','?')
 from (select bcr_app.discipline_rule(label) r) x
$$;

-- 1. Règle de classement, sans base.
select pg_temp.check_ok(pg_temp.rule('SMA')='singles/men/?','SMA');
select pg_temp.check_ok(pg_temp.rule('SDB')='singles/women/?','SDB');
select pg_temp.check_ok(pg_temp.rule('DMC')='doubles/men/?','DM = double messieurs au Québec');
select pg_temp.check_ok(pg_temp.rule('DDA')='doubles/women/?','DDA');
select pg_temp.check_ok(pg_temp.rule('MXB')='mixed/mixed/?','MXB');
select pg_temp.check_ok(pg_temp.rule('XD U17')='mixed/mixed/U17','XD U17');
select pg_temp.check_ok(pg_temp.rule('BS U15')='singles/men/U15','BS U15');
select pg_temp.check_ok(pg_temp.rule('U13 GD')='doubles/women/U13','code après l''âge');
select pg_temp.check_ok(pg_temp.rule('ms')='singles/men/?','minuscules');
select pg_temp.check_ok(pg_temp.rule('Men''s Singles O35')='singles/men/O35','anglais complet');
select pg_temp.check_ok(pg_temp.rule('Double mixte')='mixed/mixed/?','français complet');
select pg_temp.check_ok(pg_temp.rule('Simple Hommes moins de 15 ans')='singles/men/U15','âge en toutes lettres');
select pg_temp.check_ok(pg_temp.rule('Women''s Doubles')='doubles/women/?','dames en anglais');
select pg_temp.check_ok(bcr_app.discipline_rule('Tableau principal') is null,'libellé inconnu');
select pg_temp.check_ok(bcr_app.discipline_rule('SMASH') is null,'mot non codé');
select pg_temp.check_ok(bcr_app.discipline_rule('') is null and bcr_app.discipline_rule(null) is null,'vide');
select pg_temp.check_ok(bcr_app.discipline_v1('SMA',2)->>'kind' is null,'simple avec quatre joueurs à classer');
select pg_temp.check_ok(bcr_app.discipline_v1('DMA',1)->>'kind' is null,'double avec deux joueurs à classer');
select pg_temp.check_ok(bcr_app.discipline_v1('DMA',2)->>'classified_by'='rule','origine du classement');

-- 2. Jeu de données : 6 fiches dont deux homonymes, quatre rencontres validées.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr14-'||i||'@example.invalid',now(),false from generate_series(1,7) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,7) i;
set local search_path=pg_catalog,bcr_actif;
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on) values
 (-1,pg_temp.ev(),' Tournoi Matchs ','test','2025-01-01','2025-01-06');
insert into registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),case when i<=2 then 'Same Name' else 'Joueur '||i end,'member|QC200'||i
  from generate_series(1,6) i;
create function pg_temp.send(k int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',pg_temp.ev(),d,'ts-'||k,code,
  (select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 if pg_temp.send(1,'2025-01-02','SMA',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,'2025-01-03','DMA',array[3,1,2,4],'[[18,21],[21,15],[19,21]]')<>'intégré'
 or pg_temp.send(3,'2025-01-04','MXB',array[5,6,3,4],'[[15,11],[15,13]]')<>'intégré'
 or pg_temp.send(4,'2025-01-05','Tableau principal',array[6,5],'[[21,19],[22,20]]')<>'intégré'
 then raise exception 'Fixtures refusées'; end if;
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,'gagnant',vainqueur,'special',false,
 'membres',(select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
   from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
do $$ begin if bcr_stats.refresh_v1()<>4 then raise exception 'Jeu incomplet'; end if; end $$;
reset search_path;
-- Clés des rencontres relevées avant le changement de rôle : les clients n'ont aucun accès à bcr_stats.
select set_config('bcr.m'||to_char(jour,'YYYYMMDD'),rencontre,true) from (select distinct jour,rencontre from bcr_stats.seats_v1) k;
create function pg_temp.m(d date) returns text language sql stable as $$ select current_setting('bcr.m'||to_char(d,'YYYYMMDD')) $$;
-- Comptes : 2 titulaire de la fiche 1, 5 titulaire mineur de la fiche 3, 6 athlète sans fiche, 3 administrateur.
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select id,'fr',case when id=pg_temp.u(5) then 'minor' else 'adult' end from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete'),(pg_temp.u(5),'athlete'),
  (pg_temp.u(6),'athlete'),(pg_temp.u(3),'admin');
-- Fiche 4 suspendue par l'exploitation : masquée dans la fiche de match.
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(4),false);

-- 3. Lecture invitée : fiche de match, matchs d'un joueur, tournois et rencontres.
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select set_config('bcr.d',public.bcr_match_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'))::text,true);
select pg_temp.check_ok(current_setting('bcr.d')::jsonb @> '{"ok":true,"kind":"doubles","gender":"men","discipline":"DMA","winner":"B","source":"collecte"}','fiche de double');
select pg_temp.check_ok(current_setting('bcr.d')::jsonb#>>'{event,title}'='Tournoi Matchs','titre du tournoi');
select pg_temp.check_ok(current_setting('bcr.d')::jsonb->'games'='[[18,21],[21,15],[19,21]]'::jsonb,'manches dans l''ordre');
select pg_temp.check_ok(current_setting('bcr.d')::jsonb#>>'{sides,A,0,id_bcr}'=pg_temp.pid(3)
  and current_setting('bcr.d')::jsonb#>>'{sides,A,1,id_bcr}'=pg_temp.pid(1)
  and current_setting('bcr.d')::jsonb#>>'{sides,B,0,id_bcr}'=pg_temp.pid(2),'ordre des côtés et places');
select pg_temp.check_ok(current_setting('bcr.d')::jsonb#>'{sides,B,1}'='{"id_bcr":null,"name":null,"hidden":true}'::jsonb,'fiche suspendue masquée');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-04',pg_temp.m('2025-01-04')) @> '{"kind":"mixed","winner":"A"}','mixte');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-05',pg_temp.m('2025-01-05')) @> '{"ok":true,"kind":null,"classified_by":null}','libellé à classer');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02','inexistant')->>'code'='match_unavailable','match absent');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-02'))->>'code'='match_unavailable','mauvais jour');
select pg_temp.check_ok(public.bcr_match_v1(null,'2025-01-02','x')->>'code'='invalid_input','paramètres');
select pg_temp.check_ok(jsonb_array_length(public.bcr_matches_v1(pg_temp.pid(1))->'items')=2
  and public.bcr_matches_v1(pg_temp.pid(1))#>>'{items,0,kind}'='doubles'
  and public.bcr_matches_v1(pg_temp.pid(1))#>>'{items,1,kind}'='singles'
  and public.bcr_matches_v1(pg_temp.pid(1))#>'{items,0}' ? 'roster','matchs d''un joueur pour un invité');
select pg_temp.check_ok(public.bcr_matches_v1(pg_temp.pid(1),1,0)->>'next_offset'='1','pagination');
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v1(pg_temp.ev())->'items')=4
  and public.bcr_event_matches_v1(pg_temp.ev(),'2025-01-04')#>>'{items,0,kind}'='mixed'
  and not (public.bcr_event_matches_v1(pg_temp.ev(),'2025-01-04')#>'{items,0}' ? 'per_side'),'rencontres du tournoi');
select pg_temp.check_ok(public.bcr_find_events_v1('matchs')->'items' @> jsonb_build_array(jsonb_build_object('id',md5('t14')::uuid)),'tournois pour un invité');
select pg_temp.check_ok(public.bcr_profile_timeline_v1(pg_temp.pid(1))#>>'{items,0,kind}'='doubles'
  and public.bcr_profile_timeline_v1(pg_temp.pid(1))#>>'{items,0,match}'=pg_temp.m('2025-01-03')
  and not (public.bcr_profile_timeline_v1(pg_temp.pid(1))#>'{items,0}' ? 'classified_by'),'chronologie classée');
reset role;
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_match_report_v1(uuid,date,text,text,text,text)','execute')
  and not has_function_privilege('anon','public.bcr_admin_disciplines_v1(boolean,integer,integer)','execute')
  and not has_function_privilege('anon','public.bcr_player_stats_v1(text,text,text,text,date,date)','execute'),'écritures et statistiques fermées aux invités');

-- 4. Signalements par le titulaire.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC2001')->>'status'='linked','titulaire de la fiche 1');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur 3','QC2003')->>'status'='linked','titulaire mineur de la fiche 3');
select pg_temp.login(2);
select set_config('bcr.r1',public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(1),'wrong_score','La 2e manche était 21-19.')->>'report_id',true);
select pg_temp.check_ok(current_setting('bcr.r1') ~ '^[0-9a-f-]{36}$','signalement créé');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(1),'not_me')->>'report_id'=current_setting('bcr.r1'),'répétition, même dossier');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(2),'not_me')->>'code'='not_in_match','homonyme non détenu');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-04',pg_temp.m('2025-01-04'),pg_temp.pid(1),'not_me')->>'code'='not_in_match','match sans cette fiche');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'),pg_temp.pid(1),'other')->>'code'='invalid_input','autre sans précision');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'),pg_temp.pid(1),'other',E'a\u0007b')->>'code'='invalid_input','caractère de contrôle');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'),pg_temp.pid(1),'other',repeat('x',501))->>'code'='invalid_input','note trop longue');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'),pg_temp.pid(1),'oops')->>'code'='invalid_input','motif inconnu');
select pg_temp.check_ok(jsonb_array_length(public.bcr_my_match_reports_v1()->'items')=1
  and public.bcr_my_match_reports_v1()#>>'{items,0,note}'='La 2e manche était 21-19.','mes signalements');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(1),'not_me')->>'code'='not_in_match','tiers refusé');
select pg_temp.check_ok(public.bcr_match_report_withdraw_v1(current_setting('bcr.r1')::uuid)->>'code'='invalid_input','retrait par un tiers');
select pg_temp.check_ok(public.bcr_my_match_reports_v1()->'items'='[]'::jsonb,'aucun signalement visible par un tiers');
select pg_temp.check_ok(public.bcr_admin_match_reports_v1()->>'code'='role_denied','file réservée à l''administrateur');
select pg_temp.login(5);
select set_config('bcr.r2',public.bcr_match_report_v1(pg_temp.ev(),'2025-01-04',pg_temp.m('2025-01-04'),pg_temp.pid(3),'wrong_players',' ')->>'report_id',true);
select pg_temp.check_ok(current_setting('bcr.r2') ~ '^[0-9a-f-]{36}$','signalement d''un mineur, note vide ignorée');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_match_report_withdraw_v1(current_setting('bcr.r1')::uuid)->>'status'='withdrawn','retrait');
select pg_temp.check_ok(public.bcr_match_report_withdraw_v1(current_setting('bcr.r1')::uuid)->>'status'='withdrawn','retrait répété');
select set_config('bcr.r3',public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(1),'not_me')->>'report_id',true);
select pg_temp.check_ok(current_setting('bcr.r3')<>current_setting('bcr.r1'),'nouveau dossier après retrait');
-- Plafond : dix dossiers ouverts par compte.
reset role;
insert into bcr_app.match_reports(tournoi,jour,rencontre,id_bcr,user_id,reason)
  select pg_temp.ev(),'2025-01-01','fictif-'||i,pg_temp.pid(1),pg_temp.u(2),'not_me' from generate_series(1,9) i;
set local role authenticated;
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-03',pg_temp.m('2025-01-03'),pg_temp.pid(1),'not_me')->>'code'='too_many_reports','plafond');
select pg_temp.check_ok(public.bcr_match_report_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'),pg_temp.pid(1),'not_me')->>'report_id'=current_setting('bcr.r3'),'répétition au plafond');
reset role;
delete from bcr_app.match_reports where rencontre like 'fictif-%';
set local role authenticated;

-- 5. Décision de l'administrateur. Aucune donnée sportive modifiée.
select pg_temp.login(3);
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_match_reports_v1()->'items')=2
  and public.bcr_admin_match_reports_v1()#>>'{items,0,still_published}'='true','file ouverte');
select pg_temp.check_ok(public.bcr_admin_match_reports_v1('withdrawn')#>>'{items,0,report_id}'=current_setting('bcr.r1'),'filtre par état');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r3')::uuid,'confirm','Score corrigé à la source')->>'status'='confirmed','erreur reconnue');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r3')::uuid,'confirm')->>'status'='confirmed','décision répétée');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r3')::uuid,'reject')->>'code'='report_closed','décision figée');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r2')::uuid,'delete')->>'code'='invalid_input','action inconnue');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r2')::uuid,'reject')->>'status'='rejected','rejet');
select pg_temp.check_ok(public.bcr_admin_review_match_report_v1(current_setting('bcr.r1')::uuid,'confirm')->>'code'='report_closed','dossier retiré');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_my_match_reports_v1()#>>'{items,0,decision_note}'='Score corrigé à la source'
  and public.bcr_my_match_reports_v1()#>>'{items,0,status}'='confirmed','décision visible par le titulaire');
select pg_temp.check_ok(public.bcr_match_report_withdraw_v1(current_setting('bcr.r3')::uuid)->>'code'='report_closed','retrait après décision');
reset role;
select pg_temp.check_ok((select count(*) from bcr_stats.seats_v1)=12 and (select count(*) from bcr_actif.resultats)=4,'résultats inchangés');

-- 6. Libellés à classer par l'administrateur.
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_disciplines_v1()->'items'=jsonb_build_array(jsonb_build_object(
  'label','Tableau principal','per_side',1,'matches',1,'kind',null,'gender',null,'age',null,'classified_by',null)),'un libellé à classer');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_disciplines_v1(false)->'items')=4,'tous les libellés');
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('Tableau principal','mixed','men')->>'code'='invalid_input','mixte incohérent');
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('Tableau principal',null,'men')->>'code'='invalid_input','genre sans type');
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('Tableau principal','singles','women','X1')->>'code'='invalid_input','âge invalide');
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('Tableau principal','singles','women','O35')->>'ok'='true','classement manuel');
select pg_temp.check_ok(public.bcr_admin_disciplines_v1()->'items'='[]'::jsonb,'plus rien à classer');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-05',pg_temp.m('2025-01-05')) @> '{"kind":"singles","gender":"women","age":"O35","classified_by":"admin"}','classement manuel appliqué');
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('SMA','doubles')->>'ok'='true','correction contradictoire');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'))->>'kind' is null,'nombre de joueurs prioritaire');
-- Deux instructions : une fonction STABLE ne voit pas une écriture faite dans la même instruction.
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('SMA',null)->>'ok'='true','retrait du classement manuel');
select pg_temp.check_ok(public.bcr_match_v1(pg_temp.ev(),'2025-01-02',pg_temp.m('2025-01-02'))->>'classified_by'='rule','retour à la règle');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_admin_set_discipline_v1('SMA','singles')->>'code'='role_denied','classement réservé');
reset role;

-- 7. Privilèges et contexte.
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname in ('bcr_match_v1','bcr_match_report_v1',
   'bcr_match_report_withdraw_v1','bcr_my_match_reports_v1','bcr_admin_match_reports_v1','bcr_admin_review_match_report_v1',
   'bcr_admin_disciplines_v1','bcr_admin_set_discipline_v1','bcr_matches_v1','bcr_event_matches_v1','bcr_profile_timeline_v1')
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))),'fonctions sécurisées');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_app.match_reports','select')
  and not has_table_privilege('anon','bcr_app.discipline_labels','select')
  and not has_function_privilege('authenticated','bcr_app.discipline_v1(text,integer)','execute'),'tables et fonctions internes privées');
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='bcr_app.match_reports'::regclass)
  and (select relrowsecurity from pg_class where oid='bcr_app.discipline_labels'::regclass),'RLS');
select 'OK' as bcr_matches_14;
rollback;
