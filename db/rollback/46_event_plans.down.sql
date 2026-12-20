-- Retrait de 46 : refusé dès qu'un tournoi est enregistré par un compte.
do $$ begin
  if exists(select from bcr_app.event_plans) then
    raise exception 'Des comptes ont enregistré des tournois : retrait refusé' using errcode='55000'; end if;
end $$;
drop function public.bcr_home_events_v1(),public.bcr_event_plan_v1(uuid),public.bcr_event_plan_set_v1(uuid,boolean),
  bcr_app.event_reminder_label(date,date,date),bcr_app.event_plan_error(text);
drop table bcr_app.event_plans;
