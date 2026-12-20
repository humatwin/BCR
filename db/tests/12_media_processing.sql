-- En entier, sur staging vide seulement. Ni courriel, ni compte, ni photo persistants.
-- Le traitement des pixels est testé côté Node (backend/media/processing.test.mjs).
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts) or exists(select from bcr_app.media)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-12-'||i)::uuid $$;
create function pg_temp.sha(i int) returns text language sql immutable as $$ select encode(sha256(('photo12-'||i)::bytea),'hex') $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
-- Comptes : 1 photographe avec crédit, 2 athlète, 3 photographe sans crédit.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr12-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band) select id,'fr','adult' from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('v1','Texte de test');
-- Simuler uniquement les réponses positives de Storage. Le ROLLBACK restaure la lecture réelle.
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role;
create function pg_temp.original(media text,owner int,mime text,bytes int) returns void language sql as $$
 insert into pg_temp.facts values('bcr-originals',media||'/source',jsonb_build_object('owner_id',pg_temp.u(owner),'mime',mime,'bytes',bytes))
$$;

set local role authenticated;
-- Nom de crédit.
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_photographer_credit_v1('Athlète')->>'code'='role_denied','athlète sans rôle photographe');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','contrat 1');
select pg_temp.check_ok(public.bcr_photographer_credit_v1() ? 'credit_name' and public.bcr_photographer_credit_v1()->'credit_name'='null'::jsonb,'aucun crédit');
select pg_temp.check_ok(public.bcr_photographer_credit_v1(n)->>'code'='invalid_input','crédit refusé '||n)
  from unnest(array['A','<b>Moi</b>','moi@exemple.ca','https://x','   ',repeat('x',41),'Nom'||chr(7)||'Autre']) n;
select pg_temp.check_ok(public.bcr_photographer_credit_v1('  Studio   Lumière & Fils ')->>'credit_name'='Studio Lumière & Fils','crédit normalisé');
select pg_temp.check_ok(public.bcr_photographer_credit_v1()->>'credit_name'='Studio Lumière & Fils','crédit relu');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','contrat 3');
-- Après 13, le nom de crédit n'est plus exigé : ce cas est couvert par db/tests/13_media_public.sql.
select pg_temp.check_ok(to_regprocedure('public.bcr_media_public_v1(uuid,text)') is not null
  or public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(9))->>'code'='credit_required','dépôt sans crédit');
select pg_temp.check_ok(to_regprocedure('public.bcr_media_public_v1(uuid,text)') is not null
  or public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(9))#>>'{message,fr}' like 'Choisis%','message crédit');

-- Dépôts : 1 photo acceptée, 2 photo refusée, 3 photo abandonnée, avatar de l'athlète.
select pg_temp.login(1);
select set_config('bcr.ok',public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'media_id',true);
select set_config('bcr.bad',public.bcr_media_upload_v1('portfolio','image/png',200,null,pg_temp.sha(2))->>'media_id',true);
select set_config('bcr.stuck',public.bcr_media_upload_v1('portfolio','image/webp',300,null,pg_temp.sha(3))->>'media_id',true);
select pg_temp.login(2);
select set_config('bcr.avatar',public.bcr_media_upload_v1('avatar','image/png',50)->>'media_id',true);
reset role;
select pg_temp.original(current_setting('bcr.ok'),1,'image/jpeg',100),pg_temp.original(current_setting('bcr.bad'),1,'image/png',200),
  pg_temp.original(current_setting('bcr.stuck'),1,'image/webp',300),pg_temp.original(current_setting('bcr.avatar'),2,'image/png',50);
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.avatar')::uuid)->>'state'='uploaded','avatar confirmé');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting(k)::uuid)->>'state'='uploaded','confirmation '||k)
  from unnest(array['bcr.ok','bcr.bad','bcr.stuck']) k;
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.ok')::uuid,true) @> '{"requested":true,"visible":false}','publication demandée');
do $$ begin
  begin perform public.bcr_media_claim_v1(); raise exception 'File lue par un client';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_media_ready_v1(current_setting('bcr.ok')::uuid,'watermarked'); raise exception 'Attestation par un client';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_media_reject_v1(current_setting('bcr.ok')::uuid,'not_an_image'); raise exception 'Refus par un client';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- File de traitement.
set local role service_role;
select pg_temp.check_ok(public.bcr_media_claim_v1(0)->>'code'='invalid_input','lot invalide');
select set_config('bcr.claim',public.bcr_media_claim_v1(20)::text,true);
reset role;
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.claim')::jsonb->'items')=4,'quatre photos prises en charge');
select pg_temp.check_ok(current_setting('bcr.claim')::jsonb->'items' @> jsonb_build_array(jsonb_build_object(
  'id',current_setting('bcr.ok'),'use','portfolio','mime','image/jpeg','bytes',100,'attempt',1,
  'credit','Studio Lumière & Fils','sha256',pg_temp.sha(1),'original',current_setting('bcr.ok')||'/source',
  'preview',current_setting('bcr.ok')||'/watermarked','thumb',current_setting('bcr.ok')||'/thumb')),'tâche photographe');
select pg_temp.check_ok(current_setting('bcr.claim')::jsonb->'items' @> jsonb_build_array(jsonb_build_object(
  'id',current_setting('bcr.avatar'),'use','avatar','credit',null,'sha256',null,'thumb',null,
  'preview',current_setting('bcr.avatar')||'/avatar')),'tâche avatar sans badge');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_claim_v1(20)->'items'='[]'::jsonb,'bail en cours');
reset role;
-- Le nom en vigueur au traitement est conservé, même s'il change ensuite.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_photographer_credit_v1('Nouveau Nom')->>'credit_name'='Nouveau Nom','crédit modifié');
reset role;
select pg_temp.check_ok((select credit_name from bcr_app.media_files where media_id=current_setting('bcr.ok')::uuid)='Studio Lumière & Fils','crédit tracé');

-- Échec passager puis reprise.
set local role service_role;
select pg_temp.check_ok(public.bcr_media_fail_v1(current_setting('bcr.ok')::uuid,'disk_full')->>'code'='invalid_input','code inconnu');
select pg_temp.check_ok(public.bcr_media_fail_v1(current_setting('bcr.ok')::uuid,'storage_unavailable') @> '{"attempts":1,"gave_up":false}','échec passager');
reset role;
select pg_temp.check_ok((select process_after>clock_timestamp()+interval '1 minute' and process_error='storage_unavailable'
  from bcr_app.media_files where media_id=current_setting('bcr.ok')::uuid),'attente avant reprise');
update bcr_app.media_files set process_after=clock_timestamp()-interval '1 second' where media_id=current_setting('bcr.ok')::uuid;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_claim_v1(20)#>>'{items,0,attempt}'='2','deuxième tentative');
select pg_temp.check_ok(public.bcr_media_claim_v1(20)->'items'='[]'::jsonb,'une seule prise');

-- Attestation : les deux versions filigranées sont exigées.
reset role;
insert into facts values('bcr-previews',current_setting('bcr.ok')||'/watermarked','{"mime":"image/webp","bytes":4000}');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.ok')::uuid,'watermarked')->>'code'='invalid_input','vignette manquante');
reset role;
insert into facts values('bcr-previews',current_setting('bcr.ok')||'/thumb','{"mime":"image/webp","bytes":6000000}');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.ok')::uuid,'watermarked')->>'code'='invalid_input','vignette trop lourde');
reset role;
update facts set info='{"mime":"image/webp","bytes":900}' where name=current_setting('bcr.ok')||'/thumb';
insert into facts values('bcr-previews',current_setting('bcr.avatar')||'/avatar','{"mime":"image/webp","bytes":800}');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.ok')::uuid,'watermarked')->>'state'='ready','versions attestées');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.avatar')::uuid,'avatar')->>'state'='ready','avatar attesté');
reset role;
select pg_temp.check_ok((select published_at is not null and process_after is null and process_error is null
  from bcr_app.media_files where media_id=current_setting('bcr.ok')::uuid),'diffusée et sortie de la file');
-- Recul d'une seconde : le connecteur fige statement_timestamp() sur tout le script.
update bcr_app.media_files set published_at=statement_timestamp()-interval '1 second'
  where media_id=current_setting('bcr.ok')::uuid;

-- Accès : vignette affichable, grande version téléchargeable, jamais l'original.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.ok')::uuid,false,'thumb')->>'path'=current_setting('bcr.ok')||'/thumb','vignette');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.ok')::uuid,true,'thumb')->>'code'='role_denied','vignette non téléchargeable');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.ok')::uuid,true)->>'path'=current_setting('bcr.ok')||'/watermarked','téléchargement filigrané');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.ok')::uuid,false,'source')->>'code'='invalid_input','taille inconnue');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.avatar')::uuid,false,'thumb')->>'code'='role_denied','pas de vignette d''avatar');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.avatar')::uuid)->>'path'=current_setting('bcr.avatar')||'/avatar','avatar');

-- Refus : la base exige le retrait préalable des fichiers.
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_reject_v1(current_setting('bcr.bad')::uuid,'virus')->>'code'='invalid_input','raison inconnue');
select pg_temp.check_ok(public.bcr_media_reject_v1(current_setting('bcr.bad')::uuid,'not_an_image')->>'code'='cleanup_pending','original encore présent');
reset role;
delete from facts where name like current_setting('bcr.bad')||'%';
set local role service_role;
select pg_temp.check_ok(public.bcr_media_reject_v1(current_setting('bcr.bad')::uuid,'not_an_image')->>'state'='rejected','refus');
select pg_temp.check_ok(public.bcr_media_reject_v1(current_setting('bcr.bad')::uuid,'too_small')->>'state'='rejected','refus rejouable');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.bad')::uuid,'watermarked')->>'code'='invalid_input','refusée non attestable');
select pg_temp.check_ok(public.bcr_media_fail_v1(current_setting('bcr.bad')::uuid,'processing_error')->>'code'='role_denied','refusée hors file');
reset role;
select pg_temp.check_ok((select reject_code from bcr_app.media_files where media_id=current_setting('bcr.bad')::uuid)='not_an_image','première raison conservée');

-- Abandon après cinq tentatives.
update bcr_app.media_files set process_attempts=5,process_after=clock_timestamp()-interval '1 second' where media_id=current_setting('bcr.stuck')::uuid;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_claim_v1(20)->'items'='[]'::jsonb,'abandon');
reset role;

-- Vue de l'auteur.
set local role authenticated;
select pg_temp.login(1);
select set_config('bcr.mine',public.bcr_my_media_v1(20,0)::text,true);
select pg_temp.check_ok(current_setting('bcr.mine')::jsonb->'items' @> jsonb_build_array(
  jsonb_build_object('media_id',current_setting('bcr.bad'),'state','rejected','rejected',jsonb_build_object('code','not_an_image')),
  jsonb_build_object('media_id',current_setting('bcr.stuck'),'state','uploaded','processing_failed',true,'rejected',null),
  jsonb_build_object('media_id',current_setting('bcr.ok'),'state','ready','visible',true,'processing_failed',false)),'mes photos');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.bad')::uuid)->>'code'='role_denied','refusée invisible');
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.bad')::uuid,true)->>'visible'='false','refusée jamais diffusée');
-- Suppression d'une photo refusée par son auteur : libère sa place et son empreinte.
select pg_temp.check_ok(public.bcr_media_delete_v1(current_setting('bcr.bad')::uuid,true)->>'state'='deleting','suppression refusée');
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_cleanup_v1(current_setting('bcr.bad')::uuid) @> jsonb_build_array(jsonb_build_object(
  'id',current_setting('bcr.bad'),'thumb',current_setting('bcr.bad')||'/thumb','preview',current_setting('bcr.bad')||'/watermarked')),'nettoyage avec vignette');
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.bad')::uuid)->>'state'='deleted','purge refusée');
-- La vignette restante bloque la purge d'une photo prête.
reset role;
update bcr_app.media_files set state='deleting',published_at=null,publish_requested_at=null where media_id=current_setting('bcr.ok')::uuid;
delete from facts where name in (current_setting('bcr.ok')||'/source',current_setting('bcr.ok')||'/watermarked');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.ok')::uuid)->>'code'='cleanup_pending','vignette restante');
reset role;
delete from facts where name=current_setting('bcr.ok')||'/thumb';
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.ok')::uuid)->>'state'='deleted','purge complète');
reset role;

-- Privilèges et contexte SQL.
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname in ('bcr_photographer_credit_v1','bcr_media_claim_v1',
   'bcr_media_fail_v1','bcr_media_reject_v1','bcr_media_access_v1','bcr_media_ready_v1','bcr_my_media_v1','bcr_media_upload_v1')
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)) or has_function_privilege('anon',oid,'execute'))
),'fonctions protégées');
select pg_temp.check_ok(not has_function_privilege('authenticated','public.bcr_media_claim_v1(integer)','execute')
  and not has_function_privilege('authenticated','public.bcr_media_reject_v1(uuid,text)','execute')
  and not has_function_privilege('authenticated','public.bcr_media_fail_v1(uuid,text)','execute')
  and has_function_privilege('service_role','public.bcr_media_claim_v1(integer)','execute')
  and has_function_privilege('authenticated','public.bcr_photographer_credit_v1(text)','execute')
  and to_regprocedure('public.bcr_media_access_v1(uuid,boolean)') is null,'droits d''exécution');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_app.photographer_credits','select')
  and not has_table_privilege('anon','bcr_app.photographer_credits','select')
  and (select relrowsecurity from pg_class where oid='bcr_app.photographer_credits'::regclass),'table privée');
select 'OK' as bcr_media_12;
rollback;
