-- Transaction dédiée après arrêt des transferts. Ne jamais supprimer un fichier par SQL.
lock table bcr_app.media_files,bcr_app.media_requests,bcr_app.storage_limits in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.media_files)
    or exists(select from storage.objects where bucket_id in ('bcr-originals','bcr-previews')) then
    raise exception 'Médias présents. Retrait refusé.' using errcode='55000';
  end if;
end $$;
drop policy bcr_insert_original on storage.objects;
drop function public.bcr_media_upload_v1(text,text,integer,text),public.bcr_media_confirm_v1(uuid),
  public.bcr_media_access_v1(uuid,boolean),public.bcr_media_delete_v1(uuid,boolean),
  public.bcr_media_ready_v1(uuid,text),public.bcr_media_cleanup_v1(uuid),public.bcr_media_purge_v1(uuid);
drop function bcr_app.may_insert_original(text),bcr_app.original_key(uuid),bcr_app.preview_key(uuid,text),
  bcr_app.media_allowed(uuid,text,text),bcr_app.object_info(text,text);
drop function bcr_app.media_rate(uuid);
drop table bcr_app.media_requests,bcr_app.media_files,bcr_app.storage_limits;
-- Les deux conteneurs restent privés et vides. Leur retrait éventuel passe par Storage.
