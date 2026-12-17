-- Retrait de 27 à vide uniquement, sans CASCADE. Refusé dès qu'une annonce ou une ligne d'historique existe.
lock table bcr_app.announcements,bcr_app.announcement_log in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.announcements) or exists(select from bcr_app.announcement_log)
  then raise exception 'Annonces présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_home_announcements_v1(text),public.bcr_admin_announcements_v1(text,integer,integer),
  public.bcr_admin_announcement_save_v1(jsonb,uuid,integer),public.bcr_admin_announcement_state_v1(uuid,integer,text),
  public.bcr_admin_announcement_log_v1(uuid),
  bcr_app.announcement_state(uuid,uuid,integer,text),bcr_app.announcement_save(uuid,uuid,integer,jsonb),
  bcr_app.announcement_link_ok(text,text),bcr_app.announcement_json(bcr_app.announcements),
  bcr_app.announcement_text(jsonb,boolean),bcr_app.announcement_error(text,text),bcr_app.announcement_limit();
drop table bcr_app.announcement_log,bcr_app.announcements;
