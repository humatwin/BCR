-- 30 • Plusieurs administrateurs. Décision du propriétaire (2026-12-17) : un second administrateur « en plus ».
-- Retire l'index d'unicité single_launch_admin de 07, qui limitait BCR à un seul administrateur.
-- Aucune fonction ne lit l'administrateur comme une valeur unique : toutes testent exists(...) pour le compte courant.
-- Les garde-fous restent : le rôle vient de bcr_app.user_roles (jamais du JWT), et un administrateur ne peut pas
-- être suspendu par un autre (15_reliability). Aucun droit client ni coût.
do $$ begin
  if to_regclass('bcr_app.single_launch_admin') is null
  then raise exception '30 est déjà installée ou 07 absente' using errcode='55000'; end if;
end $$;
drop index bcr_app.single_launch_admin;
