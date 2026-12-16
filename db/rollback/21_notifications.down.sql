-- Retrait de 21 à vide uniquement, sans CASCADE. Refusé dès qu'une notification, un appareil,
-- une préférence ou un repère de cote existe. Les photos, moments forts et décisions ne sont pas touchés.
lock table bcr_app.notifications,bcr_app.notification_deliveries,bcr_app.notification_devices,
  bcr_app.notification_prefs,bcr_app.notification_settings,bcr_app.notification_keys,
  bcr_app.notification_rating_marks,bcr_app.notification_requests,bcr_app.notification_limits in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.notifications) or exists(select from bcr_app.notification_devices)
    or exists(select from bcr_app.notification_prefs) or exists(select from bcr_app.notification_settings)
    or exists(select from bcr_app.notification_keys) or exists(select from bcr_app.notification_rating_marks)
    then raise exception 'Notifications présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop trigger notify_media_publish on bcr_app.media_files;
drop trigger notify_media_tag on bcr_app.media_players;
drop trigger notify_highlight_state on bcr_app.highlights;
drop trigger notify_highlight_player on bcr_app.highlight_players;
drop trigger notify_highlight_clip on bcr_app.video_clips;
drop trigger notify_match_report on bcr_app.match_reports;
drop trigger notify_profile_review on bcr_app.profile_reviews;
drop function public.bcr_notification_device_v1(text,text,boolean),
  public.bcr_notification_settings_v1(),
  public.bcr_notification_settings_set_v1(text,boolean,boolean),
  public.bcr_notifications_v1(integer,timestamptz,uuid),
  public.bcr_notifications_read_v1(uuid[]),
  public.bcr_notification_unsubscribe_v1(uuid,text),
  public.bcr_notify_claim_v1(text[],integer),
  public.bcr_notify_result_v1(bigint,text,text,text[]),
  public.bcr_notify_ratings_v1(),
  public.bcr_notifications_cleanup_v1(),
  public.bcr_admin_notifications_v1(integer),
  bcr_app.notify_on_media_publish(),bcr_app.notify_on_media_tag(),bcr_app.notify_on_highlight(),
  bcr_app.notify_on_match_report(),bcr_app.notify_on_profile_review(),
  bcr_app.notify_highlight(uuid),bcr_app.notify_photo(uuid,text),bcr_app.notification_owners(text),
  bcr_app.notify(uuid,text,jsonb,text),bcr_app.notification_queue(bcr_app.notifications),
  bcr_app.notification_item(bcr_app.notifications),bcr_app.notification_photo_count(jsonb),
  bcr_app.notification_text(text,jsonb),bcr_app.notification_recipient(uuid),bcr_app.notification_email(uuid),
  bcr_app.notification_pref(uuid,text,text),bcr_app.notify_quiet_after(timestamptz),
  bcr_app.notification_error(text),bcr_app.notify_rate(uuid);
drop table bcr_app.notification_deliveries;
drop table bcr_app.notifications;
drop table bcr_app.notification_keys;
drop table bcr_app.notification_rating_marks;
drop table bcr_app.notification_devices;
drop table bcr_app.notification_settings;
drop table bcr_app.notification_prefs;
drop table bcr_app.notification_requests;
drop table bcr_app.notification_limits;
drop function bcr_app.notification_category(text);
