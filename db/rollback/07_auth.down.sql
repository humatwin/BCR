-- Après 07 et avant toute inscription. Exécuter en transaction sans CASCADE.
lock table bcr_app.account_settings,bcr_app.auth_limits,bcr_app.user_roles in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.account_settings) or exists(select from bcr_app.auth_limits)
    or exists(select from bcr_app.user_roles where role='admin') then
    raise exception 'Données présentes. Préparer une migration de conservation.' using errcode='55000';
  end if;
end $$;
drop function public.bcr_accept_contract_v1(text,boolean),
  public.bcr_switch_role_v1(text),
  public.bcr_add_role_v1(text),
  public.bcr_onboard_v1(text[],text,integer,text,boolean),
  public.bcr_contract_v1(),
  public.bcr_roles_v1(),
  public.bcr_me_v1();
drop function bcr_app.assign_owner(uuid,text);
drop function bcr_app.change_account(text,text[],text,integer,text,boolean,text,boolean);
drop function bcr_app.account_state(uuid);
drop function bcr_app.enabled_roles(uuid);
drop function bcr_app.latest_contract();
drop function bcr_app.auth_error(text);
drop function bcr_app.session_user_id();
drop index bcr_app.latest_contract,bcr_app.single_launch_admin;
drop table bcr_app.account_settings,bcr_app.auth_limits;
