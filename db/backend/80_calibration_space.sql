-- 80 • Calibration hebdomadaire plus légère sur le disque. Une transaction après 79.
-- Constat en production (2026-12-31, forfait de 500 Mo) : le recalcul complet ajoutait 87 Mo pendant le calcul. Les niveaux de
-- calibration étaient effacés puis réécrits cinq fois dans la même transaction : cinq copies restaient sur le disque.
-- « truncate » rend la place à chaque passe. rating_levels_v2 n'est lue que par ce calcul. Mêmes cotes, à l'octet près.
-- Retrait : db/rollback/80_calibration_space.down.sql.
set local search_path=pg_catalog;
do $do$
declare d text; o constant text:='delete from rating_levels_v2;';
begin
  d:=pg_get_functiondef('bcr_stats.refresh_ratings_v2()'::regprocedure);
  if strpos(d,'seed_ratings_v2')=0 then raise exception '79 doit être installée avant 80' using errcode='55000'; end if;
  if (length(d)-length(replace(d,o,'')))<>2*length(o) then raise exception '80 est déjà installée, ou la fonction a changé' using errcode='55000'; end if;
  execute replace(d,o,'truncate rating_levels_v2;');
end $do$;
revoke all on function bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
