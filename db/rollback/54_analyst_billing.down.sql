-- Retrait de 54 : refusé dès qu'un achat existe. L'essai gratuit (32) est conservé.
lock table bcr_app.analyst_receipts in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.analyst_receipts) then raise exception 'Achats Analyste présents. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_analyst_wallet_v1(uuid,text),public.bcr_analyst_record_v1(jsonb),bcr_app.analyst_state(uuid),bcr_app.analyst_plan(uuid);
drop table bcr_app.analyst_reports,bcr_app.analyst_receipts,bcr_app.analyst_settings;
alter table bcr_app.analyst_accounts drop constraint analyst_accounts_token,drop column token;
