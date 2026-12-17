-- Retrait de 30 : refusé s'il y a plus d'un administrateur. Retirer d'abord le rôle en trop.
do $$ begin
  if (select count(*) from bcr_app.user_roles where role='admin')>1
  then raise exception 'Plusieurs administrateurs. Retrait refusé.' using errcode='55000'; end if;
end $$;
create unique index single_launch_admin on bcr_app.user_roles(role) where role='admin';
