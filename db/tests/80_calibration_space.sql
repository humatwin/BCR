-- Suite 80 et 81, sur une base déjà calculée : une calibration forcée redonne exactement les mêmes cotes. Annulée à la fin.
-- Environ 5 minutes et 90 Mo de travail : à lancer par une tâche pg_cron ou psql, jamais près de la limite de taille.
begin;
set local statement_timeout='15min';
do $$ declare a text; b text; q constant text:=
 $q$select concat_ws('|',(select count(*)||':'||sum(hashtextextended(r::text,0)::numeric) from bcr_stats.ratings_v2 r),
  (select count(*)||':'||sum(hashtextextended(r::text,0)::numeric) from bcr_stats.rating_levels_v2 r),
  (select sum(hashtextextended(r::text,0)::numeric) from bcr_stats.rating_anchors_v2 r))$q$;
begin
 if (select strpos(prosrc,'delete from rating_levels_v2')>0 or strpos(prosrc,'truncate rating_levels_v2')=0 from pg_proc
  where oid='bcr_stats.refresh_ratings_v2()'::regprocedure) then raise exception '80 n''est pas installée'; end if;
 if has_function_privilege('anon','bcr_stats.refresh_ratings_v2()','execute') then raise exception 'fonction ouverte aux clients'; end if;
 perform bcr_stats.refresh_ratings_v2(); execute q into a;
 update bcr_stats.rating_calibration_v2 set before_week='1900-01-01' where singleton;
 perform bcr_stats.refresh_ratings_v2(); execute q into b;
 if a is distinct from b then raise exception 'cotes différentes : % / %',a,b; end if;
end $$;
rollback;
