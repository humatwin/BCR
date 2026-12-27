-- Suite 65, en une transaction annulée. Pannes fictives seulement.
begin;
set local statement_timeout='60s';
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.app(k text,sev text,variadic ts timestamptz[]) returns jsonb language sql as $$
  select bcr_app.finding(k,sev,'Titre '||k,'Conséquence','Action','[]')||jsonb_build_object('events',to_jsonb(ts),
    'first_event_at',(select min(x) from unnest(ts) x),'last_event_at',(select max(x) from unnest(ts) x)) $$;
create function pg_temp.mails(k text) returns bigint language sql volatile as $$
  select count(*) from bcr_app.incident_mails m join bcr_app.incidents i using(incident_id) where i.key=k and m.phase='open' $$;
create function pg_temp.report(a jsonb,p jsonb default '[]') returns jsonb language plpgsql as $$
-- Deux passages : un courriel créé pendant un passage part au suivant, et la même erreur relue ne compte pas deux fois.
begin
  perform public.bcr_monitor_report_v1(p,a,'ready',now(),'ready');
  return public.bcr_monitor_report_v1(p,a,'ready',now(),'ready');
end $$;
delete from bcr_app.incidents;
update bcr_app.monitor_settings set mail_to='essai@example.invalid',mail_daily_cap=20;

-- 1. Erreur isolée : enregistrée, aucun courriel, ni au début ni à la fin.
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.app('app:/a','warning',now()-interval '9 minutes')))->'mails'='[]','isolée : aucun courriel');
select pg_temp.check_ok((select count(*)=1 from bcr_app.incidents where key='app:/a' and closed_at is null),'isolée : visible dans le site admin');
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.app('app:/a','warning',now()-interval '9 minutes')))->'mails'='[]','même erreur relue : aucun courriel');
update bcr_app.incidents set last_seen_at=now()-interval '61 minutes';
select pg_temp.report('[]');
update bcr_app.incident_mails set next_at=now()-interval '1 minute';
select pg_temp.check_ok(pg_temp.report('[]')->'mails'='[]' and (select bool_and(closed_at is not null) from bcr_app.incidents),'fermée sans courriel');

-- 2. Elle se répète : courriel, une seule fois.
delete from bcr_app.incidents;
select pg_temp.report(jsonb_build_array(pg_temp.app('app:/b','warning',now()-interval '9 minutes')));
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.app('app:/b','warning',now()-interval '2 minutes')))->'mails'->0->>'key'='app:/b','répétée : courriel');
select pg_temp.report(jsonb_build_array(pg_temp.app('app:/b','warning',now()-interval '1 minute')));
select pg_temp.check_ok(pg_temp.mails('app:/b')=1,'répétée : un seul courriel');
delete from bcr_app.incidents;
select pg_temp.check_ok(jsonb_array_length(pg_temp.report(jsonb_build_array(pg_temp.app('app:/c','warning',now()-interval '3 minutes',now()-interval '2 minutes')))->'mails')=1,'deux erreurs d''un coup : courriel');

-- 3. Deux fonctions touchées en même temps : courriels, même lues l'une après l'autre.
delete from bcr_app.incidents;
select pg_temp.report(jsonb_build_array(pg_temp.app('app:/d','warning',now()-interval '9 minutes')));
select pg_temp.check_ok(jsonb_array_length(pg_temp.report(jsonb_build_array(pg_temp.app('app:/e','warning',now()-interval '2 minutes')))->'mails')=2,'deux fonctions : deux courriels');

delete from bcr_app.incidents;
select pg_temp.report(jsonb_build_array(pg_temp.app('app:/d','warning',now()-interval '9 minutes')));
update bcr_app.incidents set last_seen_at=now()-interval '61 minutes';
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.app('app:/e','warning',now()-interval '2 minutes')))->'mails'='[]','plus d''une heure entre les deux : isolées');

-- 4. Une seule erreur importante, un contrôle ou un essai : courriel comme avant.
delete from bcr_app.incidents;
select pg_temp.check_ok(jsonb_array_length(pg_temp.report(jsonb_build_array(pg_temp.app('app:/auth/v1/signup','critical',now()-interval '2 minutes')))->'mails')=1,'importante : courriel');
delete from bcr_app.incidents;
select pg_temp.check_ok(jsonb_array_length(pg_temp.report('[]',jsonb_build_array(bcr_app.finding('probe:x','warning','X','C','A','[]')))->'mails')=1,'essai public : courriel');
select bcr_app.incident_apply('base',jsonb_build_array(bcr_app.finding('job:x','warning','X','C','A','[]')));
select pg_temp.check_ok(pg_temp.mails('job:x')=1,'contrôle en base : courriel');

-- 5. Droits inchangés.
select pg_temp.check_ok(not has_function_privilege(r,'bcr_app.incident_apply(text,jsonb)','execute'),'fermée à '||r)
  from unnest(array['anon','authenticated','service_role']) r;
do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'bcr_isolated_errors_65 ÉCHEC : %',f; end if;
end $$;
select 'bcr_isolated_errors_65 = OK' as result;
rollback;
