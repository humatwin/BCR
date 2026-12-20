-- En entier, en une transaction annulée. N'exige pas un staging vide : les comptes réels et les données
-- sportives ne sont pas modifiés. Comptes, contrat, fiches, tournoi, matchs, photos, séances et demandes de test
-- sont fictifs et disparaissent au ROLLBACK. Storage est simulé (bcr_app.object_info remplacée dans la transaction).
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('bcr_app.photo_sessions') is null then raise exception 'Migration 28 requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-28-'||i)::uuid from generate_series(1,7) i)))
    or exists(select from bcr_actif.registre where cle_interne like 'member|ZZ9928%')
    or exists(select from bcr_app.photo_sessions) or exists(select from bcr_app.media_takedowns)
    or not exists(select from bcr_sync.runs)
 then raise exception 'Aucune séance, demande ni compte de test 28 requis'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,service_role,anon;
grant usage on sequence failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then insert into pg_temp.failures(label) values(label); end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-28-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p28-'||i)::uuid $$;
create function pg_temp.tid(i int) returns uuid language sql immutable as $$ select md5('t28-'||i)::uuid $$;
create function pg_temp.sha(i int) returns text language sql immutable as $$ select encode(sha256(('photo28-'||i)::bytea),'hex') $$;
create function pg_temp.today() returns date language sql stable as $$
  select (statement_timestamp() at time zone 'America/Toronto')::date $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.m(k text) returns uuid language sql stable as $$ select current_setting('bcr28.'||k)::uuid $$;
-- Lecture dans une instruction distincte : une fonction stable ne voit pas les écritures de la même instruction.
create function pg_temp.visible(k text) returns boolean language sql stable security definer as $$
  select published_at is not null from bcr_app.media_files where media_id=pg_temp.m(k) $$;
-- Le connecteur envoie le script en un seul message : statement_timestamp() reste figé au début. Les lectures
-- publiques exigent published_at<=statement_timestamp() ; on recule donc les publications de test d'une heure.
create function pg_temp.age() returns void language sql security definer as $$
  update bcr_app.media_files set published_at=published_at-interval '1 hour'
  where published_at is not null and media_id in (select media_id from bcr_app.media where author_id=pg_temp.u(2)) $$;

-- Comptes : 1 administrateur, 2 photographe, 3 athlète titulaire de la fiche 1, 4 athlète mineur (fiche amateur 9),
-- 5 second photographe, 6 athlète adulte sans fiche.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr28-'||i||'@example.invalid',now(),false from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,6) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,6) i;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select pg_temp.u(i),'fr',case when i=4 then 'minor' else 'adult' end from generate_series(1,6) i;
-- Un seul administrateur est permis : celui du staging est mis de côté le temps de la transaction annulée.
delete from bcr_app.user_roles where role='admin';
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(3),'athlete'),
  (pg_temp.u(4),'athlete'),(pg_temp.u(6),'athlete');
insert into bcr_app.photographer_contracts(version,body,published_at) values('test-28','Texte de test',now()+interval '1 second');
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur Vingthuit '||chr(64+i),'member|ZZ9928'||lpad(i::text,2,'0') from generate_series(1,4) i;
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values(pg_temp.pid(9),'Amélie Vingthuit','amateur|'||pg_temp.u(4));
insert into bcr_app.amateur_profiles(user_id,id_bcr) values(pg_temp.u(4),pg_temp.pid(9));
-- Tournoi T1 (il y a 3 à 2 jours) : double R1 (fiches 1 et 2 contre 3 et 4) et simple R2 (9 contre 1).
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
  values((select max(id) from bcr_sync.runs),pg_temp.tid(1),'ZZT28 Un','test',pg_temp.today()-3,pg_temp.today()-2);
insert into bcr_actif.participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,methode,nature)
  select pg_temp.tid(1),pg_temp.today()+d,r,c,pl,pg_temp.pid(p),'x','x','test','résultat'
  from (values ('R28-1',-3,'A',1,1),('R28-1',-3,'A',2,2),('R28-1',-3,'B',1,3),('R28-1',-3,'B',2,4),
    ('R28-2',-2,'A',1,9),('R28-2',-2,'B',1,1)) v(r,d,c,pl,p);
insert into bcr_stats.seats_v1(player,tournoi,jour,rencontre,discipline,origine,partner,opponents,won,pf,pa,gf,ga,
    roster,games,side,position_in_side)
  select pg_temp.pid(p),pg_temp.tid(1),pg_temp.today()+d,r,disc,'collecte',case when part is not null then pg_temp.pid(part) end,
    array(select pg_temp.pid(o) from unnest(opp) o),w,42,30,2,0,'[]','[[21,15],[21,15]]',side,pos
  from (values ('R28-1',-3,'MD',1,2,array[3,4],true,'A',1),('R28-1',-3,'MD',2,1,array[3,4],true,'A',2),
    ('R28-1',-3,'MD',3,4,array[1,2],false,'B',1),('R28-1',-3,'MD',4,3,array[1,2],false,'B',2),
    ('R28-2',-2,'XS',9,null,array[1],true,'A',1),('R28-2',-2,'XS',1,null,array[9],false,'B',1)) v(r,d,disc,p,part,opp,w,side,pos);
-- Plafonds de staging relevés pour la durée du test seulement.
update bcr_app.storage_limits set photographer_files=40,max_files=greatest(max_files,(select count(*) from bcr_app.media_files)+60);
-- Storage simulé : seules les réponses positives sont données.
create temporary table facts(bucket_id text,name text,info jsonb);
grant select on facts to authenticated,service_role;
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
-- Simule le transfert puis le traitement d'une photo (variante et vignette prêtes).
create function pg_temp.process(k text) returns void language plpgsql as $$
begin
  update bcr_app.media_files set state='uploaded' where media_id=pg_temp.m(k);
  insert into pg_temp.facts values('bcr-previews',pg_temp.m(k)||'/watermarked','{"mime":"image/webp","bytes":10}'),
    ('bcr-previews',pg_temp.m(k)||'/thumb','{"mime":"image/webp","bytes":5}');
  if public.bcr_media_ready_v1(pg_temp.m(k),'watermarked')->>'ok' is distinct from 'true' then
    insert into pg_temp.failures(label) values('traitement '||k); end if;
  delete from pg_temp.facts;
end $$;

-- 1. Droits.
select pg_temp.check_ok(not has_function_privilege('anon',f,'execute') and has_function_privilege('authenticated',f,'execute'),'droits '||f)
  from unnest(array['public.bcr_photo_session_open_v1(uuid,date)','public.bcr_photo_sessions_v1(integer,integer)',
    'public.bcr_photo_session_reserve_v1(uuid,jsonb)','public.bcr_photo_session_v1(uuid,integer,integer)',
    'public.bcr_media_attribute_many_v1(uuid[],text[],uuid,date,text)','public.bcr_media_publish_many_v1(uuid[],boolean)',
    'public.bcr_event_matches_v2(uuid,date,text,integer,integer)','public.bcr_media_takedown_v1(uuid,text,text,text)',
    'public.bcr_media_takedown_withdraw_v1(uuid)','public.bcr_my_takedowns_v1(integer,integer)',
    'public.bcr_admin_takedowns_v1(text,integer,integer)','public.bcr_admin_takedown_decide_v1(uuid,text)']) f;
select pg_temp.check_ok(not has_function_privilege('authenticated',f,'execute'),'interne '||f)
  from unnest(array['bcr_app.media_reserve(uuid,text,text,integer,text,text)','bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text)',
    'bcr_app.media_publish(uuid,uuid,boolean)','bcr_app.media_release(uuid,uuid,text)']) f;
select pg_temp.check_ok(not has_table_privilege(r,t,'select') and (select relrowsecurity from pg_class where oid=t::regclass),'table '||t||' '||r)
  from unnest(array['bcr_app.photo_sessions','bcr_app.photo_session_media','bcr_app.media_takedowns','bcr_app.photo_tool_limits']) t,
    unnest(array['anon','authenticated']) r;

set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-28',true)->>'ok'='true','contrat photographe 2');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-28',true)->>'ok'='true','contrat photographe 5');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur Vingthuit A','ZZ992801')->>'status'='linked','titulaire fiche 1');

-- 2. Séances.
select pg_temp.check_ok(public.bcr_photo_session_open_v1(pg_temp.tid(1))->>'code'='role_denied','athlète refusé');
select pg_temp.login(2);
select set_config('bcr28.s1',public.bcr_photo_session_open_v1(pg_temp.tid(1),pg_temp.today()-3)->>'session_id',true);
select pg_temp.check_ok(public.bcr_photo_session_open_v1(pg_temp.tid(1),pg_temp.today()-3) @>
  jsonb_build_object('ok',true,'created',false,'session_id',pg_temp.m('s1'),'event',jsonb_build_object('title','ZZT28 Un')),'séance rouverte');
select pg_temp.check_ok(public.bcr_photo_session_open_v1(pg_temp.tid(1))->>'created'='true'
  and public.bcr_photo_session_open_v1(pg_temp.tid(1))->>'created'='false','séance sans jour, unique');
select pg_temp.check_ok(public.bcr_photo_session_open_v1(pg_temp.tid(1),pg_temp.today()-4)->>'code'='day_outside_event','jour hors tournoi');
select pg_temp.check_ok(public.bcr_photo_session_open_v1(pg_temp.tid(9))->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_photo_session_open_v1(null)->>'code'='invalid_input','tournoi nul');
select pg_temp.check_ok(jsonb_array_length(public.bcr_photo_sessions_v1()->'items')=2,'liste des séances');

-- 3. Réservation en lot : un seul appel du quota, doublon dans le lot signalé seul.
reset role;
select set_config('bcr28.calls',coalesce((select calls from bcr_app.media_requests where user_id=pg_temp.u(2)),0)::text,true);
set local role authenticated;
select set_config('bcr28.batch',public.bcr_photo_session_reserve_v1(pg_temp.m('s1'),jsonb_build_array(
  jsonb_build_object('mime','image/jpeg','bytes',1000,'sha256',pg_temp.sha(1)),
  jsonb_build_object('mime','image/png','bytes',2000,'sha256',pg_temp.sha(2)),
  jsonb_build_object('mime','image/jpeg','bytes',1000,'sha256',pg_temp.sha(1)),
  jsonb_build_object('mime','image/webp','bytes',3000,'sha256',pg_temp.sha(3))))::text,true);
select pg_temp.check_ok(b->>'ok'='true' and jsonb_array_length(b->'items')=4
  and b->'items'->0->>'ok'='true' and b->'items'->1->>'ok'='true' and b->'items'->3->>'ok'='true'
  and b->'items'->2->>'code'='duplicate_photo' and b->'items'->2->>'media_id'=b->'items'->0->>'media_id'
  and b->'items'->2->>'index'='2' and b->'items'->0->>'path'=(b->'items'->0->>'media_id')||'/source','lot réservé')
  from (select current_setting('bcr28.batch')::jsonb b) x;
select set_config('bcr28.p'||i,current_setting('bcr28.batch')::jsonb->'items'->j->>'media_id',true)
  from (values (1,0),(2,1),(3,3)) v(i,j);
reset role;
select pg_temp.check_ok((select calls from bcr_app.media_requests where user_id=pg_temp.u(2))=current_setting('bcr28.calls')::int+1,'un appel du quota');
select pg_temp.check_ok((select count(*) from bcr_app.media where event_id=pg_temp.tid(1) and media_id in (pg_temp.m('p1'),pg_temp.m('p2'),pg_temp.m('p3')))=3
  and (select count(*) from bcr_app.photo_session_media where session_id=pg_temp.m('s1'))=3,'tournoi inscrit');
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_session_reserve_v1(pg_temp.m('s1'),i)->>'code'='invalid_input','lot invalide '||n)
  from (values (1,'[]'::jsonb),(2,'{}'),(3,'[{"mime":"image/jpeg","bytes":"10","sha256":"x"}]'),
    (6,'[1]'),(4,jsonb_build_array(jsonb_build_object('mime','image/jpeg','bytes',10,'sha256',pg_temp.sha(5),'use','avatar'))),
    (5,(select jsonb_agg(jsonb_build_object('mime','image/jpeg','bytes',10,'sha256',pg_temp.sha(100+g))) from generate_series(1,21) g))) v(n,i);
select pg_temp.check_ok(public.bcr_photo_session_reserve_v1(pg_temp.m('s1'),
  '[{"mime":"image/gif","bytes":10,"sha256":"00"}]')->'items'->0->>'code'='invalid_input','élément invalide signalé seul');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_photo_session_reserve_v1(pg_temp.m('s1'),
  jsonb_build_array(jsonb_build_object('mime','image/jpeg','bytes',10,'sha256',pg_temp.sha(6))))->>'code'='session_unavailable','séance d''un autre');
select pg_temp.check_ok(public.bcr_photo_session_v1(pg_temp.m('s1'))->>'code'='session_unavailable','détail d''un autre');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photo_session_v1(pg_temp.m('s1')) @> '{"ok":true,"counts":{"total":3,"pending":3,"unattributed":3}}'
  and jsonb_array_length(public.bcr_photo_session_v1(pg_temp.m('s1'))->'items')=3
  and public.bcr_photo_session_v1(pg_temp.m('s1'))->'items'->0->'event'->>'title'='ZZT28 Un','détail de la séance');
-- Le dépôt unitaire de 13 fonctionne toujours (hors séance).
select set_config('bcr28.p4',public.bcr_media_upload_v1('portfolio','image/jpeg',500,null,pg_temp.sha(4))->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',500,null,pg_temp.sha(4))->>'code'='duplicate_photo','dépôt unitaire inchangé');
reset role;
select pg_temp.process(k) from unnest(array['p1','p2','p3','p4']) k;
set local role authenticated;

-- 4. Recherche de rencontre par nom de joueur.
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v2(pg_temp.tid(1))->'items')=2,'toutes les rencontres');
select pg_temp.check_ok(public.bcr_event_matches_v2(pg_temp.tid(1),null,'vingthuit c')->'items'->0->>'match'='R28-1'
  and jsonb_array_length(public.bcr_event_matches_v2(pg_temp.tid(1),null,'vingthuit c')->'items')=1,'par nom');
select pg_temp.check_ok(public.bcr_event_matches_v2(pg_temp.tid(1),null,'VINGTHUIT amelie')->'items'->0->>'match'='R28-2','accents et ordre libre');
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v2(pg_temp.tid(1),null,'joueur')->'items')=2
  and jsonb_array_length(public.bcr_event_matches_v2(pg_temp.tid(1),pg_temp.today()-2,'joueur')->'items')=1,'jour et nom');
select pg_temp.check_ok(public.bcr_event_matches_v2(pg_temp.tid(1),null,'zzzz')->'items'='[]','aucun résultat');
select pg_temp.check_ok(public.bcr_event_matches_v2(pg_temp.tid(1),null,'a')->>'code'='invalid_input','recherche trop courte');
select pg_temp.check_ok(public.bcr_event_matches_v2(pg_temp.tid(1))->'items'->0->'players'->0->>'id_bcr'=pg_temp.pid(1),'ordre des places');
select pg_temp.check_ok((select bool_and(public.bcr_event_matches_v1(tournoi,null,50,o)->'items'=public.bcr_event_matches_v2(tournoi,null,null,50,o)->'items')
  from (select tournoi from bcr_stats.seats_v1 group by 1 order by count(*) desc limit 5) t,(values (0),(50)) p(o)),'sans recherche : identique à v1');

-- 5. Attribution en lot.
select pg_temp.check_ok(a->>'attributed'='2' and a->'items'->0->>'ok'='true' and a->'items'->1->>'ok'='true','lot attribué au double')
  from (select public.bcr_media_attribute_many_v1(array[pg_temp.m('p1'),pg_temp.m('p3')],array[pg_temp.pid(1),pg_temp.pid(2)],
    pg_temp.tid(1),pg_temp.today()-3,'R28-1') a) x;
select pg_temp.check_ok(public.bcr_photo_session_v1(pg_temp.m('s1'))->'items'->0->>'match'='R28-1','attribution relue');
select pg_temp.check_ok(public.bcr_media_attribute_many_v1(array[pg_temp.m('p2')],array[pg_temp.pid(9)],
  pg_temp.tid(1),pg_temp.today()-3,'R28-1')->'items'->0->>'code'='match_mismatch','joueur hors rencontre');
select pg_temp.check_ok(public.bcr_media_attribute_many_v1(array[pg_temp.m('p2'),pg_temp.m('p4')],array[pg_temp.pid(9)],pg_temp.tid(1))
  ->>'attributed'='2','attribution sans rencontre');
select pg_temp.check_ok(public.bcr_media_attribute_many_v1(array[pg_temp.m('p1'),pg_temp.m('p1')],'{}')->>'code'='invalid_input'
  and public.bcr_media_attribute_many_v1('{}','{}')->>'code'='invalid_input'
  and public.bcr_media_attribute_many_v1(array(select gen_random_uuid() from generate_series(1,51)),'{}')->>'code'='invalid_input','lot d''attribution invalide');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_media_attribute_many_v1(array[pg_temp.m('p1')],array[pg_temp.pid(1)])->'items'->0->>'code'='role_denied','photo d''un autre');
select pg_temp.login(2);
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.media_attribution_log where media_id=pg_temp.m('p1') and action='attribute')=2,'traces');
set local role authenticated;

-- 6. Publication en lot.
select pg_temp.check_ok(p->'items'->0 @> jsonb_build_object('ok',true,'visible',true,'held',false)
  and (select bool_and((x->>'visible')::boolean) from jsonb_array_elements(p->'items') x),'lot publié')
  from (select public.bcr_media_publish_many_v1(array[pg_temp.m('p1'),pg_temp.m('p2'),pg_temp.m('p3'),pg_temp.m('p4')],true) p) x;
select pg_temp.check_ok(public.bcr_media_publish_many_v1(array[pg_temp.m('p1')],null)->>'code'='invalid_input','publication invalide');
select pg_temp.check_ok(public.bcr_photo_session_v1(pg_temp.m('s1'))->'counts'->>'visible'='3','compteur visible');
select pg_temp.age();
select pg_temp.check_ok(jsonb_array_length(public.bcr_player_media_v1(pg_temp.pid(9))->'items')=2,'galerie de la fiche 9');

-- 7. Demandes de retrait.
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'privacy')->>'code'='role_denied','non titulaire');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'oops')->>'code'='invalid_input'
  and public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'other',repeat('x',501))->>'code'='invalid_input'
  and public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'other','a'||chr(10)||'b')->>'code'='invalid_input','demande invalide');
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p2'),pg_temp.pid(1),'privacy')->>'code'='photo_unavailable','fiche absente de la photo');
select set_config('bcr28.r1',public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'privacy',' Je ne veux pas ')->>'request_id',true);
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p1'),pg_temp.pid(1),'other') @>
  jsonb_build_object('ok',true,'created',false,'request_id',pg_temp.m('r1'),'held',false),'demande rejouée');
select pg_temp.check_ok(pg_temp.visible('p1'),'adulte : photo encore visible');
-- Après retrait de son nom, le titulaire peut encore demander le retrait de la photo.
select pg_temp.check_ok(public.bcr_media_untag_v1(pg_temp.m('p3'),pg_temp.pid(1))->>'removed'='true','nom retiré');
select set_config('bcr28.r3',public.bcr_media_takedown_v1(pg_temp.m('p3'),pg_temp.pid(1),'not_me')->>'request_id',true);
select pg_temp.check_ok(pg_temp.m('r3') is not null,'demande après retrait du nom');
select pg_temp.login(4);
select set_config('bcr28.r2',public.bcr_media_takedown_v1(pg_temp.m('p2'),pg_temp.pid(9),'minor')->>'request_id',true);
select pg_temp.check_ok(not pg_temp.visible('p2'),'mineur : photo masquée');
select pg_temp.check_ok(public.bcr_my_takedowns_v1()->'items'->0 @> jsonb_build_object('status','pending','held',true,'reason','minor'),'mes demandes');
select pg_temp.age();
reset role;
set local role anon;
select pg_temp.check_ok(public.bcr_media_public_v1(pg_temp.m('p2'))->>'code'='role_denied'
  and jsonb_array_length(public.bcr_player_media_v1(pg_temp.pid(9))->'items')=1,'masquée pour les invités');
reset role;
select pg_temp.check_ok(exists(select from bcr_app.notifications where user_id=pg_temp.u(2) and category='account'
  and payload @> jsonb_build_object('kind','media_takedown','role','author','status','held','media',pg_temp.m('p2'))),'photographe prévenu du masquage');
select pg_temp.check_ok(bcr_app.notification_item(n)#>>'{title,fr}'='Demande de retrait'
  and bcr_app.notification_item(n)#>>'{body,fr}' like 'Une de tes photos est masquée%' and not (n.payload::text ~ '(minor|privacy|bcr28-)'),'texte de la notification')
  from bcr_app.notifications n where n.user_id=pg_temp.u(2) and n.category='account';
set local role authenticated;
-- L'auteur ne peut pas republier une photo masquée, ni le traitement la rendre visible.
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.m('p2'),true) @> '{"ok":true,"requested":true,"visible":false,"held":true}','republication masquée');
reset role;
select pg_temp.process('p2');
select pg_temp.check_ok(not pg_temp.visible('p2'),'traitement rejoué : toujours masquée');
set local role authenticated;
select pg_temp.check_ok(public.bcr_photo_session_v1(pg_temp.m('s1'))->'counts'->>'held'='1','compteur masqué');
-- Retrait de la demande par le mineur : la photo revient, puis nouvelle demande.
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_media_takedown_withdraw_v1(pg_temp.m('r2'))->>'status'='withdrawn','demande retirée');
select pg_temp.check_ok(pg_temp.visible('p2'),'photo de nouveau visible');
select pg_temp.check_ok(public.bcr_media_takedown_withdraw_v1(pg_temp.m('r2'))->>'status'='withdrawn','retrait rejoué');
select set_config('bcr28.r2',public.bcr_media_takedown_v1(pg_temp.m('p2'),pg_temp.pid(9),'minor')->>'request_id',true);
select pg_temp.check_ok(not pg_temp.visible('p2'),'masquée de nouveau');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_takedown_withdraw_v1(pg_temp.m('r2'))->>'code'='request_unavailable','retrait par un autre');

-- 8. File de l'administrateur.
select pg_temp.check_ok(public.bcr_admin_takedowns_v1()->>'code'='role_denied','file réservée');
select pg_temp.login(1);
select pg_temp.check_ok(jsonb_array_length(q->'items')=3 and q->'items'->0->>'request_id'=pg_temp.m('r1')::text
  and q->'items'->0->>'note'='Je ne veux pas' and q->'items'->2 @> '{"requester_minor":true,"held":true,"reason":"minor"}'
  and q->'items'->2->'players'->0->>'id_bcr'=pg_temp.pid(9),'file des demandes')
  from (select public.bcr_admin_takedowns_v1() q) x;
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_takedowns_v1('withdrawn')->'items')=1,'demandes retirées');
select pg_temp.check_ok(public.bcr_admin_takedown_decide_v1(pg_temp.m('r2'),'maybe')->>'code'='invalid_input','décision invalide');
-- Refus : la photo du mineur reprend sa publication.
select pg_temp.check_ok(public.bcr_admin_takedown_decide_v1(pg_temp.m('r2'),'reject')->>'status'='rejected','refus');
select pg_temp.check_ok(pg_temp.visible('p2'),'refus : photo visible');
select pg_temp.check_ok(public.bcr_admin_takedown_decide_v1(pg_temp.m('r2'),'reject')->>'status'='rejected','refus rejoué');
select pg_temp.check_ok(public.bcr_admin_takedown_decide_v1(pg_temp.m('r2'),'accept')->>'code'='request_unavailable','décision contraire refusée');
-- Acceptation : la photo est suspendue et l'auteur ne peut plus la republier.
select pg_temp.check_ok(public.bcr_admin_takedown_decide_v1(pg_temp.m('r1'),'accept')->>'status'='accepted','acceptation');
select pg_temp.check_ok(not pg_temp.visible('p1'),'acceptation : photo retirée');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_media_publish_v1(pg_temp.m('p1'),true)->>'code'='role_denied','republication refusée');
select pg_temp.check_ok(public.bcr_media_publish_many_v1(array[pg_temp.m('p1'),pg_temp.m('p4')],true)->'items'->0->>'code'='role_denied'
  and public.bcr_media_publish_many_v1(array[pg_temp.m('p1'),pg_temp.m('p4')],true)->'items'->1->>'visible'='true','lot : refus isolé');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_my_takedowns_v1()->'items' @> jsonb_build_array(jsonb_build_object('request_id',pg_temp.m('r1'),'status','accepted')),'demande acceptée relue');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.notifications where category='account' and payload->>'kind'='media_takedown'
  and ((user_id=pg_temp.u(3) and payload->>'status'='accepted') or (user_id=pg_temp.u(4) and payload->>'status'='rejected')
    or (user_id=pg_temp.u(2) and payload->>'status' in ('accepted','rejected'))))=4,'demandeurs et photographe prévenus');
select pg_temp.check_ok((select string_agg(action,',' order by entry_id) from bcr_app.media_attribution_log
  where media_id=pg_temp.m('p2') and action in ('hold','release'))='hold,release,hold,release','traces du masquage');
select pg_temp.check_ok(not exists(select from bcr_app.media_files where held_at is not null and published_at is not null),'contrainte de masquage');
-- Plafond quotidien.
update bcr_app.photo_tool_limits set takedowns_per_day=2;
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p4'),pg_temp.pid(1),'privacy')->>'code' in ('photo_unavailable'),'fiche absente');
reset role;
-- Une suppression de photo emporte sa séance et ses demandes.
update bcr_app.media_files set state='deleting',published_at=null,publish_requested_at=null where media_id=pg_temp.m('p3');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(pg_temp.m('p3'))->>'state'='deleted','purge');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.photo_session_media where media_id=pg_temp.m('p3'))
  and not exists(select from bcr_app.media_takedowns where media_id=pg_temp.m('p3')),'cascade');
-- Plafond : la fiche 9 (mineur) est sur p4 ; deux demandes déjà faites aujourd'hui.
set local role authenticated;
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_media_takedown_v1(pg_temp.m('p4'),pg_temp.pid(9),'privacy')->>'code'='takedown_limit','plafond quotidien');
reset role;

do $$ begin
 if exists(select from pg_temp.failures) then
  raise exception 'Échecs : %',(select string_agg(label,' | ' order by n) from pg_temp.failures);
 end if;
end $$;
select 'Suite 28 réussie' as resultat;
rollback;
