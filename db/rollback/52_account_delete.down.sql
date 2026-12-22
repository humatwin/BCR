-- Retrait de 52 : refusé si un compte a déjà été supprimé ou si la file de nettoyage n'est pas vide.
do $$ begin
  if exists(select from bcr_app.users where deleted_at is not null) or exists(select from bcr_app.released_profiles)
    or exists(select from bcr_app.media_files where archived_at is not null) or exists(select from bcr_app.cleanup_tasks)
  then raise exception 'Des comptes ont été supprimés : retrait refusé' using errcode='55000'; end if;
end $$;
select cron.unschedule('bcr-staging-account-cleanup');
do $$
declare item record; body text;
begin
  for item in select * from (values
    ('public.bcr_claim_profile_v1(text,text)',
     chr(10)||'      or exists(select from bcr_app.released_profiles where id_bcr=target)',''),
    ('public.bcr_photo_download_v1(uuid)',
     '((f.archived_at is null or f.held_at is not null) and (f.published_at is null or f.published_at>statement_timestamp())',
     '(f.published_at is null or f.published_at>statement_timestamp()'),
    ('bcr_app.sale_visible(uuid)',
     'and (f.published_at<=statement_timestamp() or (f.archived_at is not null and f.held_at is null))',
     'and f.published_at is not null and f.published_at<=statement_timestamp()'),
    ('public.bcr_admin_metrics_v1(integer,integer,integer)',
     '(select count(*) from bcr_app.users where deleted_at is null)','(select count(*) from bcr_app.users)')
  ) x(fn,old,new) loop
    body:=pg_get_functiondef(item.fn::regprocedure);
    if strpos(body,item.old)=0 then raise exception 'Texte inattendu dans %',item.fn using errcode='55000'; end if;
    execute replace(body,item.old,item.new);
  end loop;
end $$;
drop function public.bcr_account_delete_v1(),public.bcr_account_cleanup_claim_v1(),
  public.bcr_account_cleanup_done_v1(bigint[]),bcr_app.cleanup_wake(),bcr_app.media_erase(uuid[]),
  bcr_app.order_kept(bcr_app.photo_orders),bcr_app.cleanup_file(text,text);
drop table bcr_app.cleanup_settings,bcr_app.cleanup_tasks,bcr_app.released_profiles;
drop index bcr_app.photo_orders_by_media,bcr_app.media_archived;
alter table bcr_app.media_files drop constraint media_archive,drop column archived_at;
alter table bcr_app.users add constraint users_user_id_fkey foreign key (user_id) references auth.users(id) on delete restrict;
alter table bcr_app.users drop column auth_id,drop column deleted_at;
