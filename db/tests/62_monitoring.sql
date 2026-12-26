-- Suite 62, en une transaction annulée. Pannes, tâches et comptes fictifs seulement, disparus au ROLLBACK.
-- La fonction Edge n'est pas appelée : monitor_wake est essayé avec une adresse invalide.
begin;
set local statement_timeout='100s';
do $$ begin
 if to_regclass('bcr_app.incidents') is null then raise exception 'Migration 62 requise'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-62-'||i)::uuid $$;
create function pg_temp.login(i int, aal text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal',aal,'session_id',pg_temp.u(i+100))::text,true); end $$;
create function pg_temp.f(k text, sev text default 'warning') returns jsonb language sql as $$
  select bcr_app.finding(k,sev,'Titre '||k,'Conséquence','Action','[["A","1"]]') $$;
create function pg_temp.app(k text, variadic ts timestamptz[]) returns jsonb language sql as $$
  select jsonb_build_array(pg_temp.f(k)||jsonb_build_object('events',to_jsonb(ts),
    'first_event_at',(select min(x) from unnest(ts) x),'last_event_at',(select max(x) from unnest(ts) x))) $$;
create function pg_temp.has(k text) returns jsonb language sql volatile as $$
  select x from jsonb_array_elements(bcr_app.monitor_findings()) x where x->>'key'=k $$;
delete from bcr_app.incidents;
update bcr_app.monitor_settings set enabled=true,begun_at=null,mail_to=null,mail_daily_cap=20,sources='{}',database_limit_mb=100000,signup_mail_limit=100000;

insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr62-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at) select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete');

-- 1. Droits.
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.'||t,'select'),'table fermée '||t||' '||r)
  from unnest(array['anon','authenticated','service_role']) r, unnest(array['incidents','incident_mails','monitor_settings']) t;
select pg_temp.check_ok(has_function_privilege(r,p,'execute')=want,p||' '||r) from (values
  ('anon','public.bcr_monitor_begin_v1()',false),('authenticated','public.bcr_monitor_begin_v1()',false),('service_role','public.bcr_monitor_begin_v1()',true),
  ('authenticated','public.bcr_monitor_report_v1(jsonb,jsonb,text,timestamptz,text)',false),('service_role','public.bcr_monitor_report_v1(jsonb,jsonb,text,timestamptz,text)',true),
  ('authenticated','public.bcr_monitor_mail_v1(bigint,text,boolean,text)',false),('anon','public.bcr_admin_incidents_v1(integer)',false),
  ('authenticated','public.bcr_admin_incidents_v1(integer)',true),('anon','public.bcr_admin_incident_test_v1()',false),
  ('service_role','bcr_app.monitor_wake()',false),('authenticated','bcr_app.monitor_findings()',false)) x(r,p,want);
select pg_temp.login(1,'aal1');
select pg_temp.check_ok(public.bcr_admin_incidents_v1()->>'code'='role_denied' and public.bcr_admin_incident_test_v1()->>'code'='role_denied','admin sans 2FA refusé');
select pg_temp.login(2,'aal2');
select pg_temp.check_ok(public.bcr_admin_incidents_v1()->>'code'='role_denied','athlète refusé');

-- 2. Retards tolérés.
select pg_temp.check_ok(bcr_app.cron_grace(s)=g,'délai '||s) from (values('* * * * *',interval '15 minutes'),('*/5 * * * *','20 minutes'),
  ('*/15 * * * *','60 minutes'),('10 4,10,16,22 * * *','26 hours'),('0 10 * * 3','8 days'),('0 10 1 * *','32 days')) x(s,g);

-- 3. Contrôles : état sain, puis chaque panne.
select pg_temp.check_ok(bcr_app.monitor_findings()='[]','base saine : aucune panne : '||bcr_app.monitor_findings()::text);
select cron.schedule('bcr-essai-62','*/5 * * * *','select 1;');
create function pg_temp.run(s text, ago interval, m text default null) returns void language sql as $$
  insert into cron.job_run_details(jobid,runid,job_pid,database,username,command,status,return_message,start_time,end_time)
  select jobid,(select coalesce(max(runid),0)+1 from cron.job_run_details),1,'postgres','postgres','select 1;',s,m,clock_timestamp()-ago,clock_timestamp()-ago
  from cron.job where jobname='bcr-essai-62' $$;
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62') is null,'tâche jamais lancée : silence');
select pg_temp.run('succeeded','2 hours');
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62')->>'title' like '%ne s''exécute plus','tâche arrêtée');
select pg_temp.run('succeeded','10 minutes');
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62') is null,'tâche à l''heure');
select pg_temp.run('failed','5 minutes','ERROR: division by zero');
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62')->>'severity'='critical' and pg_temp.has('job:bcr-essai-62')->'details'->0->>1='ERROR: division by zero','échec : message exact');
select pg_temp.run('succeeded','1 minute');
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62')->>'severity'='warning','échec récent rattrapé : avertissement');
select cron.alter_job((select jobid from cron.job where jobname='bcr-essai-62'),active:=false);
select pg_temp.check_ok(pg_temp.has('job:bcr-essai-62') is null,'tâche désactivée : silence');
update bcr_app.monitor_settings set sources='{"zz":26}';
select pg_temp.check_ok(pg_temp.has('source:zz') is not null,'source jamais lue');
update bcr_app.monitor_settings set sources='{}',database_limit_mb=1;
select pg_temp.check_ok(pg_temp.has('limit:database')->>'severity'='critical','base pleine');
update bcr_app.monitor_settings set database_limit_mb=100000,signup_mail_limit=1;
update auth.users set confirmation_sent_at=clock_timestamp() where id=pg_temp.u(1);
select pg_temp.check_ok(pg_temp.has('limit:mail')->>'severity'='critical','limite de courriels');
update bcr_app.monitor_settings set signup_mail_limit=100000;
insert into bcr_app.cleanup_tasks(kind,target,attempts) values('subscription','cs_test_essai62',5);
select pg_temp.check_ok(pg_temp.has('cleanup:stuck') is not null,'suppression bloquée');
delete from bcr_app.cleanup_tasks where target='cs_test_essai62';
-- Un contrôle cassé devient une panne et garde les autres.
update bcr_app.monitor_settings set sources='{"zz":"abc"}';
select pg_temp.check_ok(pg_temp.has('monitor:check')->>'severity'='critical','contrôle cassé signalé');
update bcr_app.monitor_settings set sources='{}';

-- 4. Vie d'une panne : ouverte une fois, suivie, fermée, rouverte sans deuxième courriel.
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:x')));
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:x','critical')));
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:x')));
select pg_temp.check_ok((select count(*)=1 and min(occurrences)=3 and min(severity)='critical' from bcr_app.incidents where key='probe:x'),'une seule ligne, gravité gardée');
select bcr_app.incident_apply('base','[]');
select pg_temp.check_ok((select closed_at is null from bcr_app.incidents where key='probe:x'),'une autre famille ne ferme pas');
select bcr_app.incident_apply('probe','[]');
select pg_temp.check_ok((select closed_at is not null from bcr_app.incidents where key='probe:x')
  and (select next_at>clock_timestamp()+interval '29 minutes' from bcr_app.incident_mails where phase='close'),'fermée, courriel différé');
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:x')));
select pg_temp.check_ok((select count(*)=1 and bool_and(closed_at is null) from bcr_app.incidents where key='probe:x')
  and (select count(*)=1 from bcr_app.incident_mails),'rouverte : ni ligne ni courriel de plus');
update bcr_app.incidents set closed_at=clock_timestamp()-interval '2 hours' where key='probe:x';
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:x')));
select pg_temp.check_ok((select count(*)=2 from bcr_app.incidents where key='probe:x'),'retour après deux heures : nouvelle panne');

-- 5. Erreurs de l'app : fenêtres qui se chevauchent, fermeture après une heure calme.
select bcr_app.incident_apply('app',pg_temp.app('app:/x',now()-interval '9 minutes',now()-interval '8 minutes'));
select bcr_app.incident_apply('app',pg_temp.app('app:/x',now()-interval '9 minutes',now()-interval '8 minutes'));
select pg_temp.check_ok((select occurrences=2 from bcr_app.incidents where key='app:/x'),'même erreur lue deux fois, comptée une fois');
select bcr_app.incident_apply('app',pg_temp.app('app:/x',now()-interval '8 minutes',now()-interval '2 minutes'));
select pg_temp.check_ok((select occurrences=3 from bcr_app.incidents where key='app:/x'),'nouvelle erreur ajoutée');
select bcr_app.incident_apply('app','[]');
select pg_temp.check_ok((select closed_at is null from bcr_app.incidents where key='app:/x'),'ouverte pendant une heure');
update bcr_app.incidents set last_seen_at=now()-interval '61 minutes' where key='app:/x';
select bcr_app.incident_apply('app','[]');
select pg_temp.check_ok((select closed_at is not null from bcr_app.incidents where key='app:/x'),'fermée après une heure');
update bcr_app.incidents set closed_at=now()-interval '40 minutes' where key='app:/x';
select bcr_app.incident_apply('app',pg_temp.app('app:/x',now()-interval '2 minutes'));
select pg_temp.check_ok((select count(*)=1 from bcr_app.incidents where key='app:/x'),'vieille erreur relue : pas de nouvelle panne');

-- 6. Passage et courriels.
delete from bcr_app.incidents;
update bcr_app.monitor_settings set begun_at=null,logs_until=null;
create temporary table t(k text,v jsonb);
insert into t values('a',public.bcr_monitor_begin_v1()),('b',public.bcr_monitor_begin_v1());
select pg_temp.check_ok((select v->>'go' from t where k='a')='true' and (select v->>'go' from t where k='b')='false','un passage toutes les 4 minutes');
create function pg_temp.report(p jsonb, mail text default 'ready', a jsonb default '[]') returns jsonb language sql volatile as $$
  select public.bcr_monitor_report_v1(p,a,'ready',now(),mail) $$;
select pg_temp.check_ok(pg_temp.report('{}')->>'code'='invalid_input','rapport invalide refusé');
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.f('probe:y')))->'mails'='[]','sans adresse : aucun courriel');
update bcr_app.monitor_settings set mail_to='essai@example.invalid';
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.f('probe:y')),'missing')->'mails'='[]','sans clé : aucun courriel');
insert into t values('m',pg_temp.report(jsonb_build_array(pg_temp.f('probe:y'))));
select pg_temp.check_ok((select v->>'to'='essai@example.invalid' and jsonb_array_length(v->'mails')=1 and v->'mails'->0->>'phase'='open'
  and v->'mails'->0->>'title'='Titre probe:y' from t where k='m'),'courriel réservé, complet');
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.f('probe:y')))->'mails'='[]','réservé : pas repris tout de suite');
select public.bcr_monitor_mail_v1((select incident_id from bcr_app.incidents),'open',false,'resend_500');
select pg_temp.check_ok((select sent_at is null and code='resend_500' from bcr_app.incident_mails),'échec noté, à reprendre');
select pg_temp.report('[]');
update bcr_app.incident_mails set next_at=now()-interval '1 minute' where phase='close';
select pg_temp.check_ok(pg_temp.report('[]')->'mails'='[]','fin non annoncée si le début ne l''a pas été');
select public.bcr_monitor_mail_v1((select incident_id from bcr_app.incidents),'open',true,'sent');
select pg_temp.check_ok(pg_temp.report('[]')->'mails'->0->>'phase'='close','fin annoncée ensuite');
update bcr_app.monitor_settings set mail_daily_cap=1;
select pg_temp.check_ok(pg_temp.report(jsonb_build_array(pg_temp.f('probe:z')))->'mails'='[]','plafond quotidien');
insert into t values('n',public.bcr_monitor_report_v1('[]',null,'http_500',null,'ready'));
select pg_temp.check_ok((select logs_until=now() and logs_state='http_500' from bcr_app.monitor_settings),'journaux non lus : reprise au même endroit');

-- 7. Site admin et courriel d'essai.
delete from bcr_app.incidents;
update bcr_app.monitor_settings set mail_daily_cap=20;
select pg_temp.login(1,'aal2');
select bcr_app.incident_apply('probe',jsonb_build_array(pg_temp.f('probe:w')));
select pg_temp.check_ok(public.bcr_admin_incident_test_v1()->>'ok'='true','essai créé');
select pg_temp.check_ok(public.bcr_admin_incident_test_v1()->>'code'='rate_limited','essai limité');
select pg_temp.check_ok((select x->>'open'='1' and jsonb_array_length(x->'items')=2 and x->'monitor'->>'late'='false'
  and x->'monitor'->>'mail_to'='essai@example.invalid' from public.bcr_admin_incidents_v1() x),'lecture : essai non compté comme panne');
select pg_temp.check_ok(public.bcr_admin_incidents_v1(0)->>'code'='invalid_input','borne');
update bcr_app.monitor_settings set reported_at=now()-interval '20 minutes';
select pg_temp.check_ok(public.bcr_admin_incidents_v1()->'monitor'->>'late'='true','surveillance muette visible');

-- 8. Fonction Edge injoignable : la base prend le relais.
update bcr_app.monitor_settings set service_url='https://bcr-essai-62.invalid';
select pg_temp.check_ok(bcr_app.monitor_wake()='network_error','réveil sans réponse');
select pg_temp.check_ok((select closed_at is null from bcr_app.incidents where key='monitor:edge'),'panne ouverte par la base');
update bcr_app.monitor_settings set enabled=false;
select pg_temp.check_ok(bcr_app.monitor_wake()='disabled','interrupteur');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'bcr_monitoring_62 ÉCHEC : %',f; end if;
end $$;
select 'bcr_monitoring_62 = OK' as result;
rollback;
