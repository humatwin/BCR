-- Retrait de 70. Refusé si l'archive contient des journées : elles viendraient d'une longue collecte.
do $$ begin
  if to_regnamespace('bcr_archive') is null then raise exception '70 n''est pas installée' using errcode='55000'; end if;
  if exists(select from bcr_archive.days) then raise exception 'Archive non vide : retrait refusé' using errcode='55000'; end if;
end $$;
drop schema bcr_archive cascade;
