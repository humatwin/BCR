-- Retrait de 62. L'historique des pannes est effacé ; rien d'autre n'en dépend.
select cron.unschedule(jobid) from cron.job where jobname in ('bcr-monitor','bcr-staging-monitor');
drop function public.bcr_admin_incident_test_v1(),public.bcr_admin_incidents_v1(integer),
  public.bcr_monitor_mail_v1(bigint,text,boolean,text),public.bcr_monitor_report_v1(jsonb,jsonb,text,timestamptz,text),
  public.bcr_monitor_begin_v1(),bcr_app.monitor_wake(),bcr_app.incident_apply(text,jsonb),bcr_app.monitor_findings(),
  bcr_app.job_impact(text),bcr_app.finding(text,text,text,text,text,jsonb),bcr_app.cron_grace(text),
  bcr_app.monitor_time(timestamptz);
drop table bcr_app.incident_mails,bcr_app.incidents,bcr_app.monitor_settings;
