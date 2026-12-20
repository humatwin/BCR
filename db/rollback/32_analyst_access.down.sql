-- Retrait de 32 à vide uniquement. Refusé dès qu'un compte analyste existe (essai consommé ou exemption).
lock table bcr_app.analyst_accounts in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.analyst_accounts) then raise exception 'Comptes analystes présents. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_analyst_access_v1(uuid,uuid),bcr_app.analyst_unlimited(uuid);
drop table bcr_app.analyst_accounts;
