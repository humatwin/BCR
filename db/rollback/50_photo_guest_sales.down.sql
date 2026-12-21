-- Retrait de 50 : refusé dès qu'une commande d'invité existe.
do $$ begin
  if exists(select from bcr_app.photo_orders where buyer_id is null) then
    raise exception 'Des commandes d''invités existent : retrait refusé' using errcode='55000'; end if;
end $$;
drop function public.bcr_photo_guest_checkout_v1(uuid,text),public.bcr_photo_guest_status_v1(uuid,text),
  public.bcr_photo_guest_download_v1(uuid,text),bcr_app.sale_visible(uuid),bcr_app.guest_key(text);
alter table bcr_app.photo_sale_settings drop column guest_enabled,drop column guest_days,
  drop column guest_downloads,drop column guest_checkouts_per_minute;
drop index bcr_app.photo_orders_guest_recent;
alter table bcr_app.photo_orders drop constraint photo_orders_buyer,drop column guest_key,drop column guest_downloads;
alter table bcr_app.photo_orders alter column buyer_id set not null;
