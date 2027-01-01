-- Retrait de 79 : fonctions de cote de 74, états de départ effacés (recalculables par db/replay/etat_de_depart.sql).
-- Une transaction. Ensuite, dans une transaction distincte : select bcr_stats.refresh_v1();
set local search_path=pg_catalog;
do $do$
declare d text; x record;
begin
 d:=pg_get_functiondef('bcr_stats.rate_weeks_v2(date,date)'::regprocedure);
 d:=regexp_replace(d,E'\n  y:=rating_season_v2.*?\n  end if;\n',E'\n');
 d:=replace(replace(replace(d,'declare wk date; y int;','declare wk date;'),'coalesce(known,0)+anchor)','coalesce(known,0)+1500)'),
  'r from draws join anchors_run a using(pool) where a.season=y group by','r from draws group by');
 execute d;
 d:=pg_get_functiondef('bcr_stats.refresh_ratings_v2()'::regprocedure);
 for x in select * from (values
  (' create temporary table if not exists anchors_run(season int,pool text,anchor float8,primary key(season,pool)) on commit drop;'||chr(10),''),
  ('ratings_run,anchors_run;','ratings_run;'),($q$since:=date '2025-09-01';$q$,$q$since:=date '1900-01-01';$q$),
  (' perform seed_ratings_v2();'||chr(10)||' insert into anchors_run select * from rating_anchors_v2 where since>date ''2025-09-01'' and season<=rating_season_v2(since);',''),
  (' perform seed_ratings_v2();',''),(chr(10)||$q$ perform sync_rows_v1('rating_anchors_v2','anchors_run');$q$,'')) v(o,n) loop
  d:=replace(d,x.o,x.n);
 end loop;
 if d ~ 'anchors|seed' then raise exception 'Retrait incomplet.' using errcode='55000'; end if;
 execute d;
end $do$;
drop function bcr_stats.seed_ratings_v2();
drop function bcr_stats.rating_season_v2(date);
drop table bcr_stats.rating_seeds_v2,bcr_stats.rating_anchors_v2;
update bcr_stats.rating_calibration_v2 set before_week='1900-01-01' where singleton;
-- Seuils de saison (69) : refaits avec les cotes de cette version.
delete from bcr_stats.division_seasons;
