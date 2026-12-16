-- Retrait de 19 à vide uniquement, sans CASCADE. Refusé dès qu'un enregistrement, un extrait
-- ou un fichier du conteneur bcr-clips existe.
lock table bcr_app.video_recordings,bcr_app.video_clips in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.video_recordings) or exists(select from bcr_app.video_clips)
    or exists(select from storage.objects where bucket_id='bcr-clips')
    then raise exception 'Données vidéo présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_video_recording_v1(uuid,text,integer,date,text,text),
  public.bcr_video_recording_close_v1(uuid),
  public.bcr_video_clip_v1(uuid,integer,integer),
  public.bcr_video_claim_v1(integer),
  public.bcr_video_fail_v1(uuid,text),
  public.bcr_video_reject_v1(uuid,text),
  public.bcr_video_ready_v1(uuid),
  public.bcr_video_sources_due_v1(integer),
  public.bcr_video_source_purged_v1(uuid),
  public.bcr_admin_video_recordings_v1(integer,integer),
  public.bcr_admin_video_clips_v1(uuid,integer,integer),
  public.bcr_video_clip_access_v1(uuid,text),
  public.bcr_admin_video_clip_delete_v1(uuid,boolean),
  public.bcr_video_cleanup_v1(integer),
  public.bcr_video_clip_purge_v1(uuid),
  bcr_app.video_error(text),
  bcr_app.video_actor(),
  bcr_app.recording_file(bcr_app.video_recordings),
  bcr_app.clip_key(uuid),
  bcr_app.poster_key(uuid);
drop table bcr_app.video_clips;
drop table bcr_app.video_recordings;
drop table bcr_app.video_limits;
-- Le conteneur est vide (vérifié plus haut). Storage refuse par défaut tout effacement SQL :
-- l'autorisation est limitée à cette transaction et à cette seule ligne de storage.buckets.
set local storage.allow_delete_query='true';
delete from storage.buckets where id='bcr-clips';
