-- Suites 38 et 39, en une transaction annulée. Comptes fictifs seulement, disparus au ROLLBACK.
-- N'exige pas un staging vide : les vrais administrateurs ne sont ni lus ni modifiés.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regprocedure('public.bcr_admin_session_v1()') is null or to_regprocedure('public.bcr_admin_accounts_v1(text,integer,integer)') is null then raise exception 'Migrations 38 et 39 requises'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-38-'||i)::uuid from generate_series(1,3) i)))
 then raise exception 'Comptes de test 38 déjà présents'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,anon;
grant usage on sequence failures_n_seq to authenticated,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-38-'||i)::uuid $$;
create function pg_temp.login(i int, aal text) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal',aal,'session_id',pg_temp.u(i+100))::text,true);
end $$;

-- Comptes : 1 administrateur, 2 athlète, 3 administrateur suspendu.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr38-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band,blocked_at)
  select pg_temp.u(i),'fr','adult',case when i=3 then now() end from generate_series(1,3) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(1),'athlete'),
  (pg_temp.u(2),'athlete'),(pg_temp.u(3),'admin');

-- 1. Droits.
select pg_temp.check_ok(has_function_privilege('authenticated','public.bcr_admin_session_v1()','execute'),'droit authenticated');
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_admin_session_v1()','execute'),'refus anon');
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_admin_accounts_v1(text,integer,integer)','execute'),'39 refus anon');

-- Appels faits avec le rôle propriétaire : bcr_app est fermé aux clients, les RPC sont SECURITY DEFINER
-- et ne lisent que le JWT simulé. Les droits d'exécution sont vérifiés en 1.
-- 2. Administrateur sans 2FA (cas de l'app) : rôle reconnu, fonctions fermées.
select pg_temp.login(1,'aal1');
select pg_temp.check_ok(not bcr_app.usage_admin(),'aal1 : usage_admin faux');
select pg_temp.check_ok(public.bcr_admin_session_v1()=jsonb_build_object('ok',true,'admin',true,'mfa',false,'active',false),'aal1 : état');
select pg_temp.check_ok(public.bcr_admin_announcements_v1(null,1,0)->>'ok'='false','aal1 : annonces refusées');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('all',1,0)->>'ok'='false','aal1 : moments forts refusés');
select pg_temp.check_ok(public.bcr_admin_accounts_v1(null,1,0)->>'ok'='false','aal1 : comptes refusés');
select pg_temp.check_ok(public.bcr_me_v1()->>'ok'='true','aal1 : compte utilisable comme athlète');
-- Claim absent : traité comme aal1.
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(1),'role','authenticated',
  'session_id',pg_temp.u(101))::text,true);
select pg_temp.check_ok(not bcr_app.usage_admin(),'sans aal : usage_admin faux');

-- 3. Administrateur avec 2FA (site admin) : ouvert.
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(bcr_app.usage_admin(),'aal2 : usage_admin vrai');
select pg_temp.check_ok(public.bcr_admin_session_v1()=jsonb_build_object('ok',true,'admin',true,'mfa',true,'active',true),'aal2 : état');
select pg_temp.check_ok(public.bcr_admin_announcements_v1(null,1,0)->>'ok'='true','aal2 : annonces ouvertes');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('all',1,0)->>'ok'='true','aal2 : moments forts ouverts');
-- 39 : comptes, journal, santé.
select pg_temp.check_ok(public.bcr_admin_accounts_v1('bcr38-2',5,0)->'items'->0->>'email'='bcr38-2@example.invalid','aal2 : recherche compte');
select pg_temp.check_ok(public.bcr_admin_accounts_v1(pg_temp.u(3)::text,5,0)->'items'->0->>'suspended_at' is not null,'aal2 : compte par id, suspendu');
select pg_temp.check_ok(public.bcr_admin_accounts_v1(E'a\x01',5,0)->>'code'='invalid_input','aal2 : contrôle refusé');
select pg_temp.check_ok(public.bcr_admin_activity_v1(3,null)->>'ok'='true','aal2 : journal');
select pg_temp.check_ok(public.bcr_admin_activity_v1(0,null)->>'code'='invalid_input','aal2 : journal borne');
select pg_temp.check_ok(jsonb_typeof(public.bcr_admin_collection_health_v1()->'sources')='array','aal2 : santé');

-- 4. Athlète avec 2FA : toujours refusé, rien révélé.
select pg_temp.login(2,'aal2');
select pg_temp.check_ok(not bcr_app.usage_admin(),'athlète aal2 refusé');
select pg_temp.check_ok(public.bcr_admin_session_v1()=jsonb_build_object('ok',true,'admin',false,'mfa',false,'active',false),'athlète : état');
select pg_temp.check_ok(public.bcr_admin_announcements_v1(null,1,0)->>'ok'='false','athlète : annonces refusées');
select pg_temp.check_ok(public.bcr_admin_collection_health_v1()->>'ok'='false','athlète : santé refusée');

-- 5. Administrateur suspendu avec 2FA : session refusée.
select pg_temp.login(3,'aal2');
select pg_temp.check_ok(not bcr_app.usage_admin(),'admin suspendu refusé');
select pg_temp.check_ok(public.bcr_admin_session_v1()->>'ok'='false','admin suspendu : session_required');

-- 6. Invité.
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(not bcr_app.usage_admin(),'invité refusé');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'bcr_admin_mfa_38 ÉCHEC : %',f; end if;
  raise notice 'bcr_admin_mfa_38 = OK';
end $$;
select 'bcr_admin_mfa_38 = OK' as result, (select count(*) from pg_temp.failures) as failures;
rollback;
