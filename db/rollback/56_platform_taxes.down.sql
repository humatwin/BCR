-- Retrait de 56 : refusé si une commande porte des taxes ou si les taxes sont actives.
lock table bcr_app.photo_orders,bcr_app.photo_sale_settings in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.photo_orders where fee_gst_cents+fee_qst_cents>0)
    or (select tax_enabled from bcr_app.photo_sale_settings where singleton)
  then raise exception 'Taxes actives ou déjà facturées. Retrait refusé.' using errcode='55000'; end if;
end $$;

-- Mêmes textes que la migration, dans l'autre sens.
do $$ declare item record; body text; begin
  for item in select * from (values
    ('bcr_app.sale_error(text)',
     '(''own_photo'',',
     '(''tax_province_required'',''Indique ta province pour calculer les taxes.'',''Enter your province to calculate taxes.''),
    (''plan_active'',''Ta province ne peut pas changer pendant un abonnement payé.'',
      ''Your province cannot change during a paid subscription.''),
    (''own_photo'','),
    ('bcr_app.sale_offer(uuid)',
     'join bcr_app.photo_sale_settings s on s.singleton and s.enabled',
     'join bcr_app.photo_sale_settings s on s.singleton and s.enabled
    and (not s.tax_enabled or exists(select from bcr_app.photographer_tax x where x.user_id=m.author_id))'),
    ('public.bcr_photo_order_stripe_v1(uuid)',
     '''fee_cents'',fee_cents,','''fee_cents'',fee_cents,''fee_tax_cents'',fee_gst_cents+fee_qst_cents,'),
    ('public.bcr_photo_sales_v1(integer,integer)',
     '''bcr_fee_cents'',fee_cents,',
     '''bcr_fee_cents'',fee_cents,''bcr_fee_gst_cents'',fee_gst_cents,''bcr_fee_qst_cents'',fee_qst_cents,'),
    ('public.bcr_photo_sales_v1(integer,integer)',
     '''bcr_fee_cents'',coalesce(sum(fee_cents),0)',
     '''bcr_fee_cents'',coalesce(sum(fee_cents),0),''bcr_fee_gst_cents'',coalesce(sum(fee_gst_cents),0),
      ''bcr_fee_qst_cents'',coalesce(sum(fee_qst_cents),0)'),
    ('public.bcr_stripe_account_v1()',
     '''currency'',s.currency)',
     '''currency'',s.currency,''taxes'',case when s.tax_enabled then jsonb_build_object(
      ''gst_number'',s.gst_number,''qst_number'',s.qst_number,''province'',(select t.province
        from bcr_app.photographer_tax t where t.user_id=account)) end)'),
    ('public.bcr_account_delete_v1()',
     'delete from bcr_app.stripe_accounts where user_id=account;',
     'delete from bcr_app.stripe_accounts where user_id=account;
  delete from bcr_app.photographer_tax where user_id=account;')
  ) x(fn,new,old) loop
    body:=pg_get_functiondef(item.fn::regprocedure);
    if (length(body)-length(replace(body,item.old,'')))/length(item.old)<>1
      then raise exception 'Texte inattendu dans %',item.fn using errcode='55000'; end if;
    execute replace(body,item.old,item.new);
  end loop;
end $$;

create or replace function bcr_photo_web.order_fee() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if exists(select from bcr_photo_web.plans where photographer=new.seller_id and paid_until>clock_timestamp()) then
    new.fee_cents:=(new.amount_cents*600+5000)/10000;
  end if;
  return new;
end $$;

drop function public.bcr_photo_tax_province_v1(text),public.bcr_web_tax_v1(uuid);
drop table bcr_app.photographer_tax,bcr_app.tax_rates;
alter table bcr_app.photo_orders drop constraint photo_orders_fee_tax,drop column fee_gst_cents,drop column fee_qst_cents;
alter table bcr_app.photo_sale_settings drop constraint photo_sale_settings_tax,
  drop column tax_enabled,drop column gst_number,drop column qst_number;
