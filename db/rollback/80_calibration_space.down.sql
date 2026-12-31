-- Retrait de 80. Une transaction. Rien à recalculer.
set local search_path=pg_catalog;
do $do$
declare d text; o constant text:='truncate rating_levels_v2;';
begin
  d:=pg_get_functiondef('bcr_stats.refresh_ratings_v2()'::regprocedure);
  if (length(d)-length(replace(d,o,'')))<>2*length(o) then raise exception '80 n''est pas installée' using errcode='55000'; end if;
  execute replace(d,o,'delete from rating_levels_v2;');
end $do$;
revoke all on function bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
