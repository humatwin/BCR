-- Dans une transaction. Conserver les agrégats existants avant tout retrait après lancement.
lock table bcr_app.activity_days,bcr_app.usage_totals in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.activity_days) or exists(select from bcr_app.usage_totals)
    then raise exception 'Historique présent. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_admin_metrics_v1(integer,integer,integer),public.bcr_admin_growth_v1(integer,date),
  public.bcr_admin_retention_v1(integer,date),public.bcr_usage_cleanup_v1(),
  public.bcr_track_event_v1(text,boolean,uuid,text,text,text,integer,boolean);
drop function bcr_app.usage_admin(),bcr_app.registration_days(date,date),bcr_app.add_usage(date,text,text,integer,boolean),
  bcr_app.trim_usage(integer),bcr_app.usage_now(),bcr_app.usage_day(timestamptz),bcr_app.usage_actor(uuid,boolean);
drop index bcr_app.analytics_registrations;
drop table bcr_app.activity_days,bcr_app.usage_totals;
