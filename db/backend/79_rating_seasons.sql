-- 79 • La cote part de l'état de la saison 2024-2025, et le départ des nouveaux suit la moyenne de fin de saison.
-- JN, 2026-12-31 : la cote continue d'une saison à l'autre, comme en France, et profite des anciennes saisons.
-- • rating_seeds_v2 : cote de chacun à la fin d'août 2025, calculée une seule fois depuis l'archive (db/replay/etat_de_depart.sql).
--   Les matchs de 2024-2025 ne sont pas gardés une seconde fois. Une fiche créée plus tard retrouve son état par son numéro.
--   Le nombre de matchs affiché ne change pas : il compte depuis septembre 2025, comme aujourd'hui.
-- • rating_anchors_v2 : ajustement annuel français, vu de l'autre côté. Au lieu de déplacer tout le monde de l'écart entre la moyenne
--   et 1500, un nouveau est ramené vers la moyenne des joueurs de la saison finie. Mêmes prédictions, et aucune cote ne saute en septembre.
-- Vide, rating_seeds_v2 rend les cotes de 74, sauf l'ancrage. Une transaction, après 74. Retrait : db/rollback/79_rating_seasons.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if to_regclass('bcr_stats.rating_seeds_v2') is not null then raise exception '79 est déjà installée' using errcode='55000'; end if;
  if (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.rate_weeks_v2(date,date)')) is distinct from '17a3d88d10b8129e7c137912f2f6fc91'
    or (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.refresh_ratings_v2()')) is distinct from '3df5d2b13d04faa5780168ded36b6f97'
  then raise exception 'Une fonction de cote a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

create table bcr_stats.rating_seeds_v2 (
 num text not null, nom text not null, pool text not null check(pool in ('singles','doubles','mixed')),
 rating float8 not null, rd float8 not null check(rd>0), sigma float8 not null check(sigma>0), period_start date not null check(period_start<'2025-09-01'),
 primary key(num,pool)
);
create table bcr_stats.rating_anchors_v2 (
 season int not null, pool text not null check(pool in ('singles','doubles','mixed')), anchor float8 not null, primary key(season,pool)
);
alter table bcr_stats.rating_seeds_v2 enable row level security;
alter table bcr_stats.rating_anchors_v2 enable row level security;
revoke all on bcr_stats.rating_seeds_v2,bcr_stats.rating_anchors_v2 from public,anon,authenticated,service_role;

-- La semaine du 1er septembre ouvre la saison.
create function bcr_stats.rating_season_v2(p_week date) returns int language sql immutable parallel safe
set search_path=pg_catalog as $$ select extract(year from p_week+6-interval '8 months')::int $$;

-- Même numéro ; pour un numéro qui n'est pas provincial, même nom aussi (75).
create function bcr_stats.seed_ratings_v2() returns void language plpgsql set search_path=pg_catalog,bcr_stats as $$
begin
 insert into ratings_run(player,pool,period_start,rating,rd,sigma,played,total)
 select r.id_bcr,s.pool,s.period_start,s.rating,s.rd,s.sigma,0,0
 from rating_seeds_v2 s join bcr_actif.registre r on r.cle_interne='member|'||s.num
 where s.num ~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$' or bcr_actif.nom_cle(r.nom)=s.nom;
end $$;

do $do$
declare d text; x record;
begin
 d:=pg_get_functiondef('bcr_stats.rate_weeks_v2(date,date)'::regprocedure);
 for x in select * from (values
  ('declare wk date;','declare wk date; y int;'),
  (' loop'||chr(10),$q$ loop
  y:=rating_season_v2(wk);
  if not exists(select from anchors_run where season=y) then
   insert into anchors_run
   select y,p.pool,coalesce((select avg(h.rating) from (select distinct on(player) rating from ratings_run r where r.pool=p.pool
      and rating_season_v2(r.period_start)=y-1 order by player,period_start desc) h),
     (select a.anchor from anchors_run a where a.pool=p.pool and a.season<y order by a.season desc limit 1),1500)
   from (values('singles'),('doubles'),('mixed')) p(pool);
  end if;
$q$),
  ('avg((s-coalesce(known,0)+1500)/','avg((s-coalesce(known,0)+anchor)/'),
  ('r from draws group by player,pool','r from draws join anchors_run a using(pool) where a.season=y group by player,pool')) v(o,n) loop
  if length(d)-length(replace(d,x.o,''))<>length(x.o) then raise exception 'Repère introuvable ou répété : %',x.o using errcode='55000'; end if;
  d:=replace(d,x.o,x.n);
 end loop;
 execute d;
 d:=pg_get_functiondef('bcr_stats.refresh_ratings_v2()'::regprocedure);
 for x in select * from (values
  (' truncate rated_v2,rating_weeks_run,ratings_run;',' create temporary table if not exists anchors_run(season int,pool text,anchor float8,primary key(season,pool)) on commit drop;'||chr(10)||' truncate rated_v2,rating_weeks_run,ratings_run,anchors_run;'),
  -- L'état de départ est avant cette date : il ne doit jamais entrer dans ratings_v2.
  ($q$since:=date '1900-01-01';$q$,$q$since:=date '2025-09-01';$q$),
  ('   truncate ratings_run;'||chr(10),'   truncate ratings_run,anchors_run; perform seed_ratings_v2();'||chr(10)),
  ('  truncate ratings_run;'||chr(10)||' end if;','  truncate ratings_run,anchors_run;'||chr(10)||' end if;'||chr(10)||' perform seed_ratings_v2();'||chr(10)
    ||' insert into anchors_run select * from rating_anchors_v2 where since>date ''2025-09-01'' and season<=rating_season_v2(since);'),
  ($q$ perform sync_rows_v1('rating_weeks_v2','rating_weeks_run');$q$,$q$ perform sync_rows_v1('rating_weeks_v2','rating_weeks_run');
 perform sync_rows_v1('rating_anchors_v2','anchors_run');$q$)) v(o,n) loop
  if length(d)-length(replace(d,x.o,''))<>length(x.o) then raise exception 'Repère introuvable ou répété : %',x.o using errcode='55000'; end if;
  d:=replace(d,x.o,x.n);
 end loop;
 execute d;
end $do$;
-- Prochaine actualisation : calibration et cotes refaites en entier.
update bcr_stats.rating_calibration_v2 set before_week='1900-01-01' where singleton;
-- Seuils de saison (69) : refaits avec les cotes de cette version.
delete from bcr_stats.division_seasons;
revoke all on function bcr_stats.rating_season_v2(date),bcr_stats.seed_ratings_v2(),bcr_stats.rate_weeks_v2(date,date),bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
