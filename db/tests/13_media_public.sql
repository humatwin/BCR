-- En entier, sur staging vide seulement, après 13. Ni courriel, ni compte, ni photo persistants.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts) or exists(select from bcr_app.media)
    or to_regprocedure('public.bcr_media_public_v1(uuid,text)') is null
 then raise exception 'Staging vide et isolé, avec 13, requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-13-'||i)::uuid $$;
create function pg_temp.sha(i int) returns text language sql immutable as $$ select encode(sha256(('photo13-'||i)::bytea),'hex') $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
-- Comptes : 1 photographe sans nom de crédit, 2 athlète, 3 membre sans rôle.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr13-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band) select id,'fr','adult' from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('v1','Texte de test');
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role,anon;
create function pg_temp.original(media text,owner int,mime text,bytes int) returns void language sql as $$
 insert into pg_temp.facts values('bcr-originals',media||'/source',jsonb_build_object('owner_id',pg_temp.u(owner),'mime',mime,'bytes',bytes))
$$;

-- Dépôt sans nom de crédit : accepté depuis 13.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','contrat');
select pg_temp.check_ok(public.bcr_photographer_credit_v1()->'credit_name'='null'::jsonb,'aucun crédit');
select set_config('bcr.pub',public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'media_id',true);
select set_config('bcr.hidden',public.bcr_media_upload_v1('portfolio','image/png',200,null,pg_temp.sha(2))->>'media_id',true);
select set_config('bcr.wait',public.bcr_media_upload_v1('portfolio','image/webp',300,null,pg_temp.sha(3))->>'media_id',true);
select pg_temp.check_ok(current_setting('bcr.pub')<>'' and current_setting('bcr.hidden')<>'' and current_setting('bcr.wait')<>'','dépôts sans crédit');
-- Les autres règles du dépôt sont inchangées.
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'code'='duplicate_photo','doublon');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(4))->>'code'='role_denied','sans rôle photographe');
select pg_temp.login(2);
select set_config('bcr.avatar',public.bcr_media_upload_v1('avatar','image/png',50)->>'media_id',true);
reset role;
select pg_temp.original(current_setting('bcr.pub'),1,'image/jpeg',100),pg_temp.original(current_setting('bcr.hidden'),1,'image/png',200),
  pg_temp.original(current_setting('bcr.wait'),1,'image/webp',300),pg_temp.original(current_setting('bcr.avatar'),2,'image/png',50);
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.avatar')::uuid)->>'state'='uploaded','avatar confirmé');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting(k)::uuid)->>'state'='uploaded','confirmation '||k)
  from unnest(array['bcr.pub','bcr.hidden','bcr.wait']) k;
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.pub')::uuid,true)->>'requested'='true','publication demandée');
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.wait')::uuid,true)->>'requested'='true','publication en attente');
reset role;

-- Traitement : la tâche n'a pas de nom de crédit, la photo devient prête quand même.
set local role service_role;
select set_config('bcr.claim',public.bcr_media_claim_v1(20)::text,true);
reset role;
select pg_temp.check_ok(current_setting('bcr.claim')::jsonb->'items' @> jsonb_build_array(jsonb_build_object(
  'id',current_setting('bcr.pub'),'credit',null,'thumb',current_setting('bcr.pub')||'/thumb')),'tâche sans crédit');
insert into facts select 'bcr-previews',m||v,'{"mime":"image/webp","bytes":900}'
  from unnest(array[current_setting('bcr.pub'),current_setting('bcr.hidden')]) m,unnest(array['/watermarked','/thumb']) v;
insert into facts values('bcr-previews',current_setting('bcr.avatar')||'/avatar','{"mime":"image/webp","bytes":800}');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.pub')::uuid,'watermarked')->>'state'='ready','publiée prête');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.hidden')::uuid,'watermarked')->>'state'='ready','privée prête');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.avatar')::uuid,'avatar')->>'state'='ready','avatar prêt');
reset role;
-- Recul d'une seconde : le connecteur fige statement_timestamp() sur tout le script.
update bcr_app.media_files set published_at=statement_timestamp()-interval '1 second'
  where published_at is not null;

-- Visiteur sans compte : rôle anon, aucune session.
select set_config('request.jwt.claims','{"role":"anon"}',true);
set local role anon;
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.pub')::uuid) @> jsonb_build_object(
  'ok',true,'path',current_setting('bcr.pub')||'/watermarked','download',false),'invité grande version');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.pub')::uuid,'thumb')->>'path'=current_setting('bcr.pub')||'/thumb','invité vignette');
select pg_temp.check_ok((public.bcr_media_public_v1(current_setting('bcr.pub')::uuid)->>'ttl')::int>0,'durée de signature');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.hidden')::uuid)->>'code'='role_denied','non publiée invisible');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.wait')::uuid)->>'code'='role_denied','pas encore prête invisible');
select pg_temp.check_ok(public.bcr_media_public_v1(gen_random_uuid())->>'code'='role_denied','inconnue');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.pub')::uuid,s)->>'code'='invalid_input','taille refusée '||coalesce(s,'null'))
  from unnest(array['source','original','avatar',null]) s;
select pg_temp.check_ok(public.bcr_media_public_v1(null)->>'code'='invalid_input','identifiant manquant');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.avatar')::uuid,'thumb')->>'code'='role_denied','pas de vignette d''avatar');
-- Aucune autre opération n'est ouverte aux invités.
do $$ begin
  begin perform public.bcr_media_access_v1(current_setting('bcr.pub')::uuid,true); raise exception 'Accès membre ouvert aux invités';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_media_upload_v1('portfolio','image/jpeg',1); raise exception 'Dépôt ouvert aux invités';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Même verdict que pour un membre qui n'est pas l'auteur, sauf le téléchargement.
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(coalesce(public.bcr_media_public_v1(m::uuid,s)->>'path',public.bcr_media_public_v1(m::uuid,s)->>'code')
  =coalesce(public.bcr_media_access_v1(m::uuid,false,s)->>'path',public.bcr_media_access_v1(m::uuid,false,s)->>'code'),'cohérence '||m||' '||s)
  from unnest(array[current_setting('bcr.pub'),current_setting('bcr.hidden'),current_setting('bcr.wait'),current_setting('bcr.avatar')]) m,
       unnest(array['thumb','large']) s;
-- Une photo retirée de la publication disparaît aussitôt pour les invités.
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.pub')::uuid,false)->>'visible'='false','retrait');
select pg_temp.check_ok(public.bcr_media_public_v1(current_setting('bcr.pub')::uuid)->>'code'='role_denied','retirée invisible');
reset role;

-- Privilèges et contexte SQL.
select pg_temp.check_ok((select prosecdef and 'search_path=pg_catalog'=any(proconfig) and provolatile='s'
  from pg_proc where oid='public.bcr_media_public_v1(uuid,text)'::regprocedure),'fonction protégée');
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_media_public_v1(uuid,text)','execute')
  and has_function_privilege('authenticated','public.bcr_media_public_v1(uuid,text)','execute')
  and not has_function_privilege('anon','public.bcr_media_upload_v1(text,text,integer,text,text)','execute')
  and not has_function_privilege('anon','public.bcr_media_access_v1(uuid,boolean,text)','execute'),'droits d''exécution');
select 'OK' as bcr_media_13;
rollback;
