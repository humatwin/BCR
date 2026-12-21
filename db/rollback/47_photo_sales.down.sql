-- Retrait de 47 : refusé dès qu'un compte Stripe, un prix, une commande ou un événement Stripe existe.
-- Les comptes Stripe des photographes ne sont pas supprimés chez Stripe par ce script.
do $$ begin
  if exists(select from bcr_app.stripe_accounts) or exists(select from bcr_app.photo_prices)
    or exists(select from bcr_app.photo_orders) or exists(select from bcr_app.stripe_events) then
    raise exception 'Des ventes ou comptes Stripe existent : retrait refusé' using errcode='55000'; end if;
end $$;
drop function public.bcr_stripe_account_v1(),public.bcr_stripe_account_get_v1(uuid),
  public.bcr_stripe_account_save_v1(uuid,text),public.bcr_stripe_account_sync_v1(text,boolean,boolean,text),
  public.bcr_photo_price_set_v1(uuid,integer),public.bcr_photo_offer_v1(uuid),public.bcr_photo_checkout_v1(uuid),
  public.bcr_photo_order_stripe_v1(uuid),public.bcr_photo_order_session_v1(uuid,text),
  public.bcr_stripe_event_v1(text,text,text,text,text,text,integer),public.bcr_photo_download_v1(uuid),
  public.bcr_photo_purchases_v1(int,int),public.bcr_photo_sales_v1(int,int),
  bcr_app.sale_offer(uuid),bcr_app.sale_photographer(uuid),bcr_app.sale_error(text);
drop table bcr_app.stripe_events,bcr_app.photo_orders,bcr_app.photo_prices,bcr_app.stripe_accounts,bcr_app.photo_sale_settings;
