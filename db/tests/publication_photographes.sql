-- Seul un photographe (contrat signé, adulte) peut déposer, attribuer ou publier des photos de galerie.
-- En entier, en une transaction annulée. Comptes et photos fictifs.
begin;
set local statement_timeout='60s';
do $$ begin
 if exists(select from auth.users where id=md5('bcr-pp-1')::uuid) then raise exception 'Compte de test présent'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures to authenticated,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-pp-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.code(r jsonb) returns text language sql immutable as $$ select r->>'code' $$;

-- 1 : joueur seulement. 2 : photographe dont le contrat signé n'est plus le dernier. 3 : photographe en règle (témoin).
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcrpp-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,3) i;
-- Même date de publication : la version « tpp » passe devant « tpo », qui devient un contrat dépassé.
insert into bcr_app.photographer_contracts(version,body) values('tpo','Ancien texte de test'),('tpp','Texte de test');
insert into bcr_app.photographer_acceptances(user_id,version,checked) values(pg_temp.u(2),'tpo',true);
insert into bcr_app.user_roles(user_id,role,contract_version) values(pg_temp.u(1),'athlete',null),(pg_temp.u(2),'photographer','tpo');
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values('BCR-'||md5('pp-1')::uuid,'Joueur Test PP','member|ZZ99PP01');

set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_accept_contract_v1('tpp',true)->>'ok'='true','contrat témoin');
select set_config('bcrpp.m',public.bcr_media_upload_v1('portfolio','image/jpeg',1000)->>'media_id',true);
select pg_temp.check_ok(current_setting('bcrpp.m')<>'','témoin : dépôt accepté');

-- Joueur : refusé partout. Photographe au contrat dépassé : dépôt refusé.
select pg_temp.login(1);
select pg_temp.check_ok(pg_temp.code(public.bcr_media_upload_v1('portfolio','image/jpeg',1000))='role_denied','joueur : galerie refusée');
select pg_temp.check_ok(pg_temp.code(public.bcr_media_upload_v1('player','image/jpeg',1000,'BCR-'||md5('pp-1')::uuid))='role_denied','joueur : photo de joueur refusée');
select pg_temp.check_ok(public.bcr_media_publish_many_v1(array[current_setting('bcrpp.m')::uuid],true)->'items'->0->>'ok'
  is distinct from 'true','joueur : publication refusée');
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcrpp.m')::uuid,true)->>'ok'
  is distinct from 'true','joueur : publication seule refusée');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(jsonb_build_object(
  'media',current_setting('bcrpp.m')::uuid,'players','[]'::jsonb)))->'items'->0->>'code'='role_denied','joueur : attribution refusée');
do $$ begin
  insert into bcr_app.media(author_id,author_role,kind) values(md5('bcr-pp-1')::uuid,'photographer','photo');
  perform pg_temp.check_ok(false,'joueur : écriture directe refusée');
exception when insufficient_privilege then null; end $$;
do $$ begin
  insert into storage.objects(bucket_id,name,owner) values('bcr-originals',current_setting('bcrpp.m')||'/source',md5('bcr-pp-1')::uuid);
  perform pg_temp.check_ok(false,'joueur : fichier original refusé');
exception when insufficient_privilege then null; end $$;

select pg_temp.login(2);
select pg_temp.check_ok(pg_temp.code(public.bcr_media_upload_v1('portfolio','image/jpeg',1000))='role_denied','contrat dépassé : galerie refusée');

reset role;
select pg_temp.check_ok((select published_at is null and publish_requested_at is null from bcr_app.media_files
  where media_id=current_setting('bcrpp.m')::uuid),'photo du témoin intacte');
select pg_temp.check_ok(not exists(select from bcr_app.media where author_id in (pg_temp.u(1),pg_temp.u(2))),'aucune photo créée');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite publication ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
