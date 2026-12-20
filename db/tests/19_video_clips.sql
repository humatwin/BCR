-- En entier, en une transaction annulée. Exige l'absence de donnée vidéo, pas un staging vide : les données
-- sportives chargées depuis l'étape 11 et les comptes réels de staging ne sont ni lus ni modifiés.
-- Le découpage lui-même est testé côté Node (backend/media/video.test.mjs) sur de vraies vidéos de synthèse.
begin;
set local statement_timeout='20s';
do $$ begin
 if exists(select from auth.users where id=any(array[md5('bcr-19-1')::uuid,md5('bcr-19-2')::uuid]))
    or exists(select from bcr_app.video_recordings) or exists(select from bcr_app.video_clips)
    or exists(select from storage.objects where bucket_id='bcr-clips')
 then raise exception 'Aucune donnée vidéo ni compte de test 19 requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-19-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.system() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"service_role"}',true); end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;

-- Comptes : 1 administrateur, 2 athlète. Tournoi fictif propre au test.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr19-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete');
insert into bcr_app.events(event_id,title,starts_on) values(pg_temp.u(50),'Tournoi test 19','2026-12-12');
-- Storage simulé : seules les réponses déclarées existent. Le ROLLBACK restaure la lecture réelle.
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role;
create function pg_temp.put(clip text,part text,mime text,bytes int) returns void language sql as $$
 insert into pg_temp.facts values('bcr-clips',clip||'/'||part,jsonb_build_object('mime',mime,'bytes',bytes))
$$;
create function pg_temp.drop_files(clip text) returns void language sql as $$
 delete from pg_temp.facts where name like clip||'/%'
$$;
update bcr_app.video_limits set max_clips=6;

-- 1. Conteneur et réglages.
select pg_temp.check_ok(exists(select from storage.buckets where id='bcr-clips' and not public
  and file_size_limit=52428800 and allowed_mime_types=array['video/mp4','image/webp']),'conteneur privé');
select pg_temp.check_ok((select count(*) from storage.objects where bucket_id='bcr-clips')=0,'conteneur vide');

set local role authenticated;
-- 2. Déclaration : invité, athlète et entrées invalides refusés.
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_video_recording_v1(pg_temp.u(50),'mp4',120000)->>'code'='role_denied','invité');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_video_recording_v1(pg_temp.u(50),'mp4',120000)->>'code'='role_denied','athlète');
select pg_temp.check_ok(public.bcr_admin_video_clips_v1()->>'code'='role_denied','liste par un athlète');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_video_recording_v1(e,c,d,dy,m,ct)->>'code'='invalid_input','déclaration refusée '||n)
  from (values (1,pg_temp.u(50),'avi',120000,null::date,null::text,null::text),
    (2,pg_temp.u(50),'mp4',999,null,null,null),
    (3,pg_temp.u(50),'mp4',14400001,null,null,null),
    (4,pg_temp.u(50),'mp4',120000,'2026-12-12'::date,null,null),
    (5,pg_temp.u(50),'mp4',120000,null,'R12',null),
    (6,pg_temp.u(50),'mp4',120000,null,null,'<b>1</b>'),
    (7,pg_temp.u(50),'mp4',120000,null,null,repeat('x',41)),
    (8,null,'mp4',120000,null,null,null),
    (9,pg_temp.u(50),'mp4',120000,'2026-12-12',e'R1\n',null)) t(n,e,c,d,dy,m,ct);
select pg_temp.check_ok(public.bcr_video_recording_v1(pg_temp.u(51),'mp4',120000)->>'code'='event_unavailable','tournoi inconnu');
-- Enregistrement A par l'administrateur, 2 minutes.
select set_config('bcr.a',public.bcr_video_recording_v1(pg_temp.u(50),'mp4',120000,'2026-12-12','R12','  Terrain   3 ')->>'recording_id',true);
reset role;
select pg_temp.check_ok((select court='Terrain 3' and origin='admin' and registered_by=pg_temp.u(1)
  and purge_after between created_at+interval '71 hours 59 minutes' and created_at+interval '72 hours 1 minute'
  from bcr_app.video_recordings where recording_id=current_setting('bcr.a')::uuid),'enregistrement A');
set local role service_role;
-- Enregistrement B par le système (clé de service), sans match.
select pg_temp.system();
select set_config('bcr.b_file',(select public.bcr_video_recording_v1(pg_temp.u(50),'mkv',60000))->>'file',true);
select set_config('bcr.b',split_part(current_setting('bcr.b_file'),'.',1),true);
select pg_temp.check_ok(current_setting('bcr.b_file')=current_setting('bcr.b')||'.mkv','nom du fichier B');

-- 3. Demandes d'extraits.
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,0,4999)->>'code'='clip_length','extrait trop court');
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,0,60001)->>'code'='clip_length','extrait trop long');
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,55000,60001)->>'code'='clip_out_of_range','au-delà de la fin');
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,-1,6000)->>'code'='invalid_input','début négatif');
select pg_temp.check_ok(public.bcr_video_clip_v1(pg_temp.u(99),0,6000)->>'code'='recording_unavailable','enregistrement inconnu');
select set_config('bcr.c1',public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,0,10000)->>'clip_id',true);
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,0,10000)
  @> jsonb_build_object('clip_id',current_setting('bcr.c1'),'duplicate',true),'même plage rejouée');
select set_config('bcr.c2',public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,50000,60000)->>'clip_id',true);
reset role;
set local role authenticated;
select pg_temp.login(1);
select set_config('bcr.c3',public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,30000,90000)->>'clip_id',true);
select set_config('bcr.c4',public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,0,5000)->>'clip_id',true);
select set_config('bcr.c5',public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,100000,120000)->>'clip_id',true);
select set_config('bcr.c6',public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,60000,70000)->>'clip_id',true);
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,70000,80000)->>'code'='clip_quota','plafond global');
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,0,5000)->>'duplicate'='true','doublon permis au plafond');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,1000,9000)->>'code'='role_denied','demande par un athlète');
-- Le service seul lit la file.
do $$ begin
  begin perform public.bcr_video_claim_v1(); raise exception 'File lue par un client';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid); raise exception 'Attestation par un client';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_video_source_purged_v1(current_setting('bcr.b')::uuid); raise exception 'Effacement par un client';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4. File : prise en charge, bail, reprise et attente croissante.
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_video_claim_v1(0)->>'code'='invalid_input','lot nul');
select pg_temp.check_ok(public.bcr_video_claim_v1(11)->>'code'='invalid_input','lot trop grand');
create temporary table claimed as select x from jsonb_array_elements(public.bcr_video_claim_v1(10)->'items') x;
select pg_temp.check_ok((select count(*) from claimed)=6,'six tâches prises');
select pg_temp.check_ok((select x from claimed where x->>'id'=current_setting('bcr.c1'))
  @> jsonb_build_object('recording',current_setting('bcr.b'),'file',current_setting('bcr.b_file'),'duration_ms',60000,
    'start_ms',0,'end_ms',10000,'attempt',1,'clip',current_setting('bcr.c1')||'/clip.mp4',
    'poster',current_setting('bcr.c1')||'/poster.webp','max_clip_bytes',52428800,'max_poster_bytes',1048576),'tâche complète');
select pg_temp.check_ok(jsonb_array_length(public.bcr_video_claim_v1(10)->'items')=0,'bail respecté');
select pg_temp.check_ok(public.bcr_video_fail_v1(current_setting('bcr.c2')::uuid,'nope')->>'code'='invalid_input','code d''échec inconnu');
select pg_temp.check_ok(public.bcr_video_fail_v1(current_setting('bcr.c2')::uuid,'source_unavailable') @> '{"attempts":1,"gave_up":false}','échec passager');
reset role;
select pg_temp.check_ok((select process_after between clock_timestamp()+interval '1 minute 50 seconds' and clock_timestamp()+interval '2 minutes 10 seconds'
  and process_error='source_unavailable' from bcr_app.video_clips where clip_id=current_setting('bcr.c2')::uuid),'attente de 2 minutes');
-- Bail échu : la tâche revient avec la tentative suivante.
update bcr_app.video_clips set process_after=clock_timestamp()-interval '1 second' where clip_id=current_setting('bcr.c2')::uuid;
set local role service_role;
select pg_temp.check_ok(public.bcr_video_claim_v1(10)->'items'->0 @> jsonb_build_object('id',current_setting('bcr.c2'),'attempt',2),'reprise');
reset role;
-- Cinq tentatives au plus.
update bcr_app.video_clips set attempts=5,process_after=null where clip_id=current_setting('bcr.c6')::uuid;
set local role service_role;
select pg_temp.check_ok(jsonb_array_length(public.bcr_video_claim_v1(10)->'items')=0,'abandon après cinq tentatives');

-- 5. Attestation et refus.
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid)->>'code'='invalid_input','fichiers absents');
reset role;
select pg_temp.put(current_setting('bcr.c1'),'clip.mp4','video/quicktime',1000),pg_temp.put(current_setting('bcr.c1'),'poster.webp','image/webp',100);
set local role service_role;
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid)->>'code'='invalid_input','mauvais type');
reset role;
select pg_temp.drop_files(current_setting('bcr.c1'));
select pg_temp.put(current_setting('bcr.c1'),'clip.mp4','video/mp4',52428801),pg_temp.put(current_setting('bcr.c1'),'poster.webp','image/webp',100);
set local role service_role;
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid)->>'code'='invalid_input','extrait trop lourd');
reset role;
select pg_temp.drop_files(current_setting('bcr.c1'));
select pg_temp.put(current_setting('bcr.c1'),'clip.mp4','video/mp4',3000000),pg_temp.put(current_setting('bcr.c1'),'poster.webp','image/webp',40000);
set local role service_role;
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid)@>'{"state":"ready"}','extrait prêt');
select pg_temp.check_ok(public.bcr_video_ready_v1(current_setting('bcr.c1')::uuid)->>'code'='role_denied','attestation unique');
select pg_temp.check_ok(public.bcr_video_fail_v1(current_setting('bcr.c1')::uuid,'processing_error')->>'code'='role_denied','échec après succès');
reset role;
select pg_temp.put(current_setting('bcr.c4'),'poster.webp','image/webp',100);
set local role service_role;
select pg_temp.check_ok(public.bcr_video_reject_v1(current_setting('bcr.c4')::uuid,'source_unreadable')->>'code'='cleanup_pending','refus avec fichier restant');
reset role;
select pg_temp.drop_files(current_setting('bcr.c4'));
set local role service_role;
select pg_temp.check_ok(public.bcr_video_reject_v1(current_setting('bcr.c4')::uuid,'source_expired')->>'code'='invalid_input','source_expired réservé à l''effacement');
select pg_temp.check_ok(public.bcr_video_reject_v1(current_setting('bcr.c4')::uuid,'source_unreadable')@>'{"state":"rejected"}','refus');
reset role;
select pg_temp.check_ok((select state='ready' and clip_bytes=3000000 and poster_bytes=40000 and ready_at is not null
  from bcr_app.video_clips where clip_id=current_setting('bcr.c1')::uuid),'tailles conservées');

-- 6. Lecture et aperçu par l'administrateur. Rien n'est visible ailleurs.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_video_clips_v1()->'items')=6,'six extraits listés');
select pg_temp.check_ok((select bool_and((x->>'visible')::boolean is false) from jsonb_array_elements(public.bcr_admin_video_clips_v1()->'items') x),'aucun extrait visible');
select pg_temp.check_ok((select x from jsonb_array_elements(public.bcr_admin_video_clips_v1(current_setting('bcr.a')::uuid)->'items') x
  where x->>'clip_id'=current_setting('bcr.c4')) #>> '{rejected,code}'='source_unreadable','raison du refus');
select pg_temp.check_ok((select x->>'processing_failed' from jsonb_array_elements(public.bcr_admin_video_clips_v1()->'items') x
  where x->>'clip_id'=current_setting('bcr.c6'))='true','abandon signalé');
select pg_temp.check_ok((select x from jsonb_array_elements(public.bcr_admin_video_recordings_v1()->'items') x
  where x->>'recording_id'=current_setting('bcr.a')) @> '{"state":"open","match":"R12","court":"Terrain 3","clips":{"queued":2,"failed":1,"ready":0,"rejected":1}}','état de A');
select pg_temp.check_ok(public.bcr_video_clip_access_v1(current_setting('bcr.c1')::uuid,'poster')
  @> jsonb_build_object('bucket','bcr-clips','path',current_setting('bcr.c1')||'/poster.webp','ttl',60),'aperçu signé');
select pg_temp.check_ok(public.bcr_video_clip_access_v1(current_setting('bcr.c3')::uuid)->>'code'='role_denied','extrait non prêt');
select pg_temp.check_ok(public.bcr_video_clip_access_v1(current_setting('bcr.c1')::uuid,'source')->>'code'='invalid_input','partie inconnue');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_video_clip_access_v1(current_setting('bcr.c1')::uuid)->>'code'='role_denied','aperçu par un athlète');
select pg_temp.check_ok(public.bcr_admin_video_recordings_v1()->>'code'='role_denied','enregistrements par un athlète');
reset role;

-- 7. Effacement des sources.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_video_recording_close_v1(current_setting('bcr.b')::uuid) ? 'closed_at','fermeture de B');
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.b')::uuid,20000,30000)->>'code'='recording_unavailable','B fermé');
reset role;
set local role service_role;
select pg_temp.system();
-- B fermé garde une tâche en file (c2) : pas encore à effacer. A ouvert non échu : pas à effacer.
select pg_temp.check_ok(jsonb_array_length(public.bcr_video_sources_due_v1()->'items')=0,'rien à effacer');
reset role;
update bcr_app.video_clips set attempts=5 where clip_id=current_setting('bcr.c2')::uuid;
set local role service_role;
select pg_temp.check_ok(public.bcr_video_sources_due_v1()->'items'=jsonb_build_array(jsonb_build_object('id',current_setting('bcr.b'),
  'file',current_setting('bcr.b_file'))),'B à effacer');
reset role;
update bcr_app.video_recordings set purge_after=created_at+interval '1 millisecond' where recording_id=current_setting('bcr.a')::uuid;
update bcr_app.video_clips set process_after=null where recording_id=current_setting('bcr.a')::uuid;
set local role service_role;
select pg_temp.check_ok(jsonb_array_length(public.bcr_video_sources_due_v1()->'items')=2,'A échu à effacer');
select pg_temp.check_ok(jsonb_array_length(public.bcr_video_claim_v1(10)->'items')=0,'source échue jamais découpée');
select pg_temp.check_ok(public.bcr_video_source_purged_v1(current_setting('bcr.a')::uuid)@>'{"expired_clips":3}','A effacé');
select pg_temp.check_ok(public.bcr_video_source_purged_v1(current_setting('bcr.a')::uuid)->>'code'='recording_unavailable','effacement unique');
select pg_temp.check_ok(public.bcr_video_source_purged_v1(current_setting('bcr.b')::uuid)@>'{"expired_clips":1}','B effacé');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.video_clips where reject_code='source_expired')=4
  and (select state from bcr_app.video_clips where clip_id=current_setting('bcr.c1')::uuid)='ready','extraits prêts conservés');
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_video_clip_v1(current_setting('bcr.a')::uuid,0,6000)->>'code'='recording_unavailable','A effacé : plus de demande');
select pg_temp.check_ok((select x->>'state' from jsonb_array_elements(public.bcr_admin_video_recordings_v1()->'items') x
  where x->>'recording_id'=current_setting('bcr.a'))='purged','état effacé');

-- 8. Suppression définitive d'un extrait.
select pg_temp.check_ok(public.bcr_admin_video_clip_delete_v1(current_setting('bcr.c1')::uuid)->>'code'='confirm_deletion','confirmation exigée');
select pg_temp.check_ok(public.bcr_admin_video_clip_delete_v1(current_setting('bcr.c1')::uuid,true)@>'{"state":"deleting"}','suppression demandée');
select pg_temp.check_ok(public.bcr_video_clip_access_v1(current_setting('bcr.c1')::uuid)->>'code'='role_denied','plus d''aperçu');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_video_clips_v1()->'items')=5,'masqué de la liste');
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_video_cleanup_v1()->'items'=jsonb_build_array(jsonb_build_object('id',current_setting('bcr.c1'),
  'clip',current_setting('bcr.c1')||'/clip.mp4','poster',current_setting('bcr.c1')||'/poster.webp')),'tâche de nettoyage');
select pg_temp.check_ok(public.bcr_video_clip_purge_v1(current_setting('bcr.c1')::uuid)->>'code'='cleanup_pending','fichiers encore là');
reset role;
select pg_temp.drop_files(current_setting('bcr.c1'));
set local role service_role;
select pg_temp.check_ok(public.bcr_video_clip_purge_v1(current_setting('bcr.c1')::uuid)@>'{"state":"deleted"}','extrait effacé');
select pg_temp.check_ok(public.bcr_video_clip_purge_v1(current_setting('bcr.c1')::uuid)->>'code'='role_denied','effacement unique');
reset role;

-- 9. Droits.
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname like any(array['bcr_video%','bcr_admin_video%'])
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)) or has_function_privilege('anon',oid,'execute'))
),'fonctions protégées');
select pg_temp.check_ok((select count(*) from pg_proc where pronamespace='public'::regnamespace
  and proname like any(array['bcr_video%','bcr_admin_video%']))=15,'quinze fonctions');
select pg_temp.check_ok(not has_function_privilege('authenticated',f,'execute') and has_function_privilege('service_role',f,'execute'),'service seul '||f)
  from unnest(array['public.bcr_video_claim_v1(integer)','public.bcr_video_fail_v1(uuid,text)','public.bcr_video_reject_v1(uuid,text)',
    'public.bcr_video_ready_v1(uuid)','public.bcr_video_sources_due_v1(integer)','public.bcr_video_source_purged_v1(uuid)',
    'public.bcr_video_cleanup_v1(integer)','public.bcr_video_clip_purge_v1(uuid)']) f;
select pg_temp.check_ok(not has_table_privilege(r,t,'select') and (select relrowsecurity from pg_class where oid=t::regclass),'table privée '||t||' '||r)
  from unnest(array['bcr_app.video_recordings','bcr_app.video_clips','bcr_app.video_limits']) t,
       unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok(not exists(select from pg_policies where schemaname='storage' and
  (qual like '%bcr-clips%' or with_check like '%bcr-clips%')),'aucune politique client sur bcr-clips');
select 'OK' as bcr_video_19;
rollback;
