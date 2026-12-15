-- Exécuter A et B en parallèle, puis toujours lancer le nettoyage.
begin;
set local statement_timeout='28s';
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub','ee900010-0000-4000-8000-000000000001'::uuid,'session_id','ee900010-0000-4000-8000-000000000003'::uuid)::text,true);
select set_config('bcr.result',public.bcr_claim_profile_v1('Test Concurrence','ZZ0000000099')::text,true);
select pg_sleep(9);
select pg_backend_pid() pid,transaction_timestamp() started,clock_timestamp() finished,current_setting('bcr.result')::jsonb as result;
commit;
