-- Migration 50 : en entier, en une transaction annulée. Comptes fictifs, disparus au ROLLBACK.
begin;
set local statement_timeout='30s';
do $$ begin
 if to_regclass('bcr_app.web_handoffs') is null then raise exception 'Migration 50 requise'; end if;
end $$;
create temporary table failures(n serial,label text);
grant all on pg_temp.failures to authenticated,service_role,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-50-'||i)::uuid $$;
create function pg_temp.login(i int,anon boolean default false) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
  'is_anonymous',anon)::text,true); end $$;
create temporary table codes(i int,code text);
grant all on pg_temp.codes to authenticated,service_role;

-- 1 normal, 2 bloqué, 3 anonyme.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  values (pg_temp.u(1),'bcr50-1@example.invalid',now(),false),(pg_temp.u(2),'bcr50-2@example.invalid',now(),false),
         (pg_temp.u(3),null,null,true);
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,3) i;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(2);

set local role authenticated;
select pg_temp.login(1);
insert into pg_temp.codes select 1, public.bcr_web_handoff_v1()->>'code';
select pg_temp.check_ok((select code ~ '^[0-9a-f]{64}$' from pg_temp.codes where i=1),'code de 64 hex');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='role_denied','compte bloqué refusé');
select pg_temp.login(3,true);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='session_required','anonyme refusé');
-- La table et l'échange restent fermés aux utilisateurs.
do $$ begin
  begin perform 1 from bcr_app.web_handoffs; insert into pg_temp.failures(label) values('table lisible');
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_web_handoff_redeem_v1(repeat('a',64)); insert into pg_temp.failures(label) values('échange ouvert');
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_ok((select count(*)=1 and bool_and(code_hash<>convert_to((select code from pg_temp.codes where i=1),'UTF8'))
  from bcr_app.web_handoffs where user_id=pg_temp.u(1)),'empreinte seulement');

set local role service_role;
select pg_temp.check_ok((select r->>'ok'='true' and r->>'email'='bcr50-1@example.invalid' and r->>'user_id'=pg_temp.u(1)::text
  from (select public.bcr_web_handoff_redeem_v1(code) r from pg_temp.codes where i=1) x),'échange valide');
select pg_temp.check_ok((select public.bcr_web_handoff_redeem_v1(code)->>'code'='handoff_invalid' from pg_temp.codes where i=1),'usage unique');
select pg_temp.check_ok(public.bcr_web_handoff_redeem_v1(repeat('b',64))->>'code'='handoff_invalid','code inconnu');
select pg_temp.check_ok(public.bcr_web_handoff_redeem_v1('x')->>'code'='handoff_invalid','format');
reset role;

-- Code expiré : refusé et supprimé.
set local role authenticated;
select pg_temp.login(1);
insert into pg_temp.codes select 2, public.bcr_web_handoff_v1()->>'code';
reset role;
update bcr_app.web_handoffs set expires_at=now()-interval '1 second' where user_id=pg_temp.u(1);
set local role service_role;
select pg_temp.check_ok((select public.bcr_web_handoff_redeem_v1(code)->>'code'='handoff_invalid' from pg_temp.codes where i=2),'code expiré');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.web_handoffs where user_id=pg_temp.u(1)),'code expiré supprimé');

-- Au plus 10 codes en 10 minutes.
set local role authenticated;
select pg_temp.login(1);
select public.bcr_web_handoff_v1() from generate_series(1,10);
select pg_temp.check_ok(public.bcr_web_handoff_v1()->>'code'='rate_limited','limite de fréquence');
reset role;

-- Compte bloqué après la création du code : l'échange est refusé.
delete from bcr_app.web_handoffs where user_id=pg_temp.u(1);
set local role authenticated;
select pg_temp.login(1);
insert into pg_temp.codes select 3, public.bcr_web_handoff_v1()->>'code';
reset role;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(1);
set local role service_role;
select pg_temp.check_ok((select public.bcr_web_handoff_redeem_v1(code)->>'code'='role_denied' from pg_temp.codes where i=3),'bloqué entre-temps');
reset role;

select coalesce(string_agg(label,', '),'OK : 13 vérifications') as resultat from pg_temp.failures;
rollback;
