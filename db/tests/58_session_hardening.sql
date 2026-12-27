-- Migration 58 : en entier, en une transaction annulée. Comptes fictifs, disparus au ROLLBACK.
begin;
set local statement_timeout='30s';
do $$ begin
 if (select strpos(prosrc,'bcr-web-handoff:') from pg_proc where oid='public.bcr_web_handoff_v1()'::regprocedure)=0
   then raise exception 'Migration 58 requise'; end if;
end $$;
create temporary table failures(n serial,label text);
grant all on pg_temp.failures to authenticated,service_role,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-58-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
  'session_id',pg_temp.u(100+i),'aal','aal1','is_anonymous',false)::text,true); end $$;
create temporary table codes(i int,code text);
grant all on pg_temp.codes to authenticated,service_role;

-- 1 normal, 2 suspendu, 3 session fermée, 4 autre titulaire.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr58-'||i||'@example.invalid',now(),false from generate_series(1,4) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(100+i),pg_temp.u(i),now(),now() from generate_series(1,4) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,4) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,4) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from generate_series(1,4) i;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(2);

-- Passage vers le site.
set local role authenticated;
select pg_temp.login(1);
insert into pg_temp.codes select 1,public.bcr_web_handoff_v1()->>'code';
select pg_temp.check_ok((select code ~ '^[0-9a-f]{64}$' from pg_temp.codes where i=1),'session ouverte : code');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='role_denied','compte suspendu refusé');
select pg_temp.login(3);
select pg_temp.check_ok((public.bcr_web_handoff_v1()->>'ok')::boolean,'témoin : session 3 ouverte');
reset role;
delete from auth.sessions where id=pg_temp.u(103);
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='session_required','jeton d''une session fermée refusé');
reset role;
set local role service_role;
select pg_temp.check_ok((select r->>'ok'='true' and r->>'user_id'=pg_temp.u(1)::text and r->>'email'='bcr58-1@example.invalid'
  from (select public.bcr_web_handoff_redeem_v1(code) r from pg_temp.codes where i=1) x),'échange valide');
select pg_temp.check_ok((select public.bcr_web_handoff_redeem_v1(code)->>'code'='handoff_invalid' from pg_temp.codes where i=1),'usage unique');
select pg_temp.check_ok(public.bcr_web_handoff_redeem_v1(repeat('b',64))->>'code'='handoff_invalid','code inconnu');
select pg_temp.check_ok(public.bcr_web_handoff_redeem_v1('x')->>'code'='handoff_invalid','format');
reset role;
-- Le code déjà échangé compte : il en reste neuf.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok((select bool_and((public.bcr_web_handoff_v1()->>'ok')::boolean) from generate_series(1,9)),'dix codes permis');
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='rate_limited','onzième refusé malgré un échange');
reset role;
update bcr_app.web_handoffs set expires_at=clock_timestamp()-interval '1 second' where user_id=pg_temp.u(1);
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='rate_limited','codes expirés comptés');
reset role;
update bcr_app.web_handoffs set created_at=created_at-interval '11 minutes' where user_id=pg_temp.u(1);
set local role authenticated;
select pg_temp.login(1);
insert into pg_temp.codes select 2,public.bcr_web_handoff_v1()->>'code';
reset role;
select pg_temp.check_ok((select count(*)=1 from bcr_app.web_handoffs where user_id=pg_temp.u(1)),'anciens codes supprimés');
update bcr_app.web_handoffs set expires_at=clock_timestamp()-interval '1 second' where user_id=pg_temp.u(1);
set local role service_role;
select pg_temp.check_ok((select public.bcr_web_handoff_redeem_v1(code)->>'code'='handoff_invalid' from pg_temp.codes where i=2),'code expiré refusé');
reset role;

-- Photos de profil : fiches amateurs, plus simples à créer, même règle de titulaire que les fiches officielles.
set local role authenticated;
select pg_temp.login(1); select public.bcr_amateur_create_v1('Essai Cinquante-huit');
select pg_temp.login(4); select public.bcr_amateur_create_v1('Essai Autre');
reset role;
insert into bcr_app.profile_avatars(id_bcr,user_id,version) select id_bcr,user_id,1 from bcr_app.amateur_profiles
  where user_id in (pg_temp.u(1),pg_temp.u(4));
create function pg_temp.shown(i int) returns boolean language sql security definer as $$
  select jsonb_array_length(public.bcr_avatars_v1(array(select id_bcr from bcr_app.amateur_profiles where user_id=pg_temp.u(i)))->'items')=1 $$;
select pg_temp.check_ok(pg_temp.shown(1) and pg_temp.shown(4),'photo du titulaire visible');
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(1);
select pg_temp.check_ok(not pg_temp.shown(1),'photo d''un compte suspendu masquée');
update bcr_app.account_settings set blocked_at=null where user_id=pg_temp.u(1);
select pg_temp.check_ok(pg_temp.shown(1),'photo rendue à la levée');
update bcr_app.profile_avatars set user_id=pg_temp.u(1) where user_id=pg_temp.u(4);
select pg_temp.check_ok(not pg_temp.shown(4),'photo d''un ancien titulaire masquée');

-- Droits inchangés.
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_avatars_v1(text[])','execute')
  and not has_function_privilege('anon','public.bcr_web_handoff_v1()','execute')
  and has_function_privilege('authenticated','public.bcr_web_handoff_v1()','execute')
  and not has_function_privilege('authenticated','public.bcr_web_handoff_redeem_v1(text)','execute')
  and has_function_privilege('service_role','public.bcr_web_handoff_redeem_v1(text)','execute'),'droits');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 58 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
