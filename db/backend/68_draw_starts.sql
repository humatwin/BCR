-- 68 • Cote BCR : un nouveau joueur part du niveau du tableau joué, plus de 1500 pour tous. Requiert 16.
-- Demande de JN (2026-12-31) : une cote juste partout. Les joueurs du circuit québécois étaient surévalués face aux autres
-- provinces : un débutant de classe C et un joueur d'un championnat national partaient au même niveau, et l'écart entre
-- les deux circuits ne se corrigeait presque jamais. Mesures et variantes écartées : docs/etape-10-cotes.md.
--
-- Départ d'un joueur dans une discipline = moyenne, sur ses tableaux de la première semaine, de
--   (somme des niveaux connus des autres inscrits du tableau + 1500) / (nombre de ces inscrits + 1).
-- Niveau connu : cote obtenue à la dernière calibration, sinon cote courante. Son incertitude de départ reste 350.
-- Calibration : quatre passes complètes sur les semaines terminées, refaites une fois par semaine (première actualisation
-- après le lundi, heure de Montréal). Entre deux calibrations, une actualisation coûte une seule passe, comme avant.
-- La province n'est jamais lue. Formule Glicko-2, incertitude, volatilité, moyenne des paires et seuil de 15 inchangés.
-- Cette migration ne recalcule rien. Ensuite, dans une transaction distincte : select bcr_stats.refresh_v1();
-- Retrait : db/rollback/68_draw_starts.down.sql, puis la même actualisation.
set local search_path=pg_catalog;
do $$ begin
  if (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.refresh_ratings_v2()')) is distinct from '483827f0ad29574da5a0862b026c1744'
  then raise exception 'refresh_ratings_v2 absente ou modifiée. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

create table bcr_stats.rating_levels_v2 (
 player text not null, pool text not null check(pool in ('singles','doubles','mixed')),
 level double precision not null check(level > '-Infinity'::float8 and level < 'Infinity'::float8),
 primary key(player,pool)
);
create table bcr_stats.rating_calibration_v2 (
 singleton boolean primary key default true check(singleton),
 before_week date not null, seats bigint not null, computed_at timestamptz not null default clock_timestamp()
);
alter table bcr_stats.rating_levels_v2 enable row level security;
alter table bcr_stats.rating_calibration_v2 enable row level security;
revoke all on bcr_stats.rating_levels_v2,bcr_stats.rating_calibration_v2 from public,anon,authenticated,service_role;

-- Une passe : cotes de toutes les semaines avant p_before, dans la table temporaire ratings_run.
-- Lit rated_v2 (places retenues), préparée par refresh_ratings_v2, et les niveaux de la dernière calibration.
create function bcr_stats.rate_weeks_v2(p_before date) returns void language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date;
begin
 truncate ratings_run;
 for wk in select distinct week from rated_v2 where week<p_before order by 1 loop
  truncate rating_prior;
  insert into rating_prior
  select a.player,a.pool,h.rating,coalesce(h.sigma,0.06),
   coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350),coalesce(h.total,0)
  from (select distinct player,pool from rated_v2 where week=wk) a
  left join lateral (
   select * from ratings_run h where (h.player,h.pool)=(a.player,a.pool) order by h.period_start desc limit 1
  ) h on true;
  analyze rating_prior;
  with entries as materialized (
   select e.*,coalesce(l.level,p.r) known
   from (select distinct player,pool,tournoi,discipline from rated_v2 where week=wk) e
   join rating_prior p using(player,pool) left join rating_levels_v2 l using(player,pool)
  ), draws as materialized (
   select pool,tournoi,discipline,coalesce(sum(known order by player collate "C"),0) s,count(known) n from entries group by pool,tournoi,discipline
  ), starts as materialized (
   select e.player,e.pool,avg((d.s-coalesce(e.known,0)+1500)/(d.n-(e.known is not null)::int+1) order by e.tournoi,e.discipline collate "C") r
   from entries e join draws d using(pool,tournoi,discipline) group by e.player,e.pool
  )
  update rating_prior p set r=s.r from starts s where p.r is null and (s.player,s.pool)=(p.player,p.pool);
  -- Double et mixte : moyenne d'équipe (16). Le rival équivalent vaut ma cote plus l'écart entre les deux moyennes.
  insert into ratings_run
  with opponents as (
   select m.*,
    case when m.partner is null then o.r else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from rated_v2 m
   join rating_prior me on (me.player,me.pool)=(m.player,m.pool)
   join rating_prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join rating_prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join rating_prior part on (part.player,part.pool)=(m.partner,m.pool)
   where m.week=wk
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join rating_prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
end $$;

create or replace function bcr_stats.refresh_ratings_v2() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare expected bigint; monday date:=date_trunc('week',now() at time zone 'America/Toronto')::date;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,
  opponents text[],won boolean,discipline text,week date) on commit drop;
 create temporary table if not exists rating_prior(player text,pool text,r float8,vol float8,dev float8,n int,primary key(player,pool)) on commit drop;
 create temporary table if not exists ratings_run(player text,pool text,period_start date,rating float8,rd float8,sigma float8,
  played int,total int,primary key(player,pool,period_start)) on commit drop;
 truncate rated_v2;
 insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre);
 get diagnostics expected=row_count;
 create index if not exists rated_v2_week on rated_v2(week);
 analyze rated_v2;
 if not exists(select from rating_calibration_v2 where before_week=monday) then
  delete from rating_levels_v2;
  for pass in 1..4 loop
   perform rate_weeks_v2(monday);
   delete from rating_levels_v2;
   insert into rating_levels_v2
    select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
   analyze rating_levels_v2;
  end loop;
  insert into rating_calibration_v2(before_week,seats)
   values(monday,(select count(*) from rated_v2 where week<monday))
   on conflict(singleton) do update set before_week=excluded.before_week,seats=excluded.seats,computed_at=clock_timestamp();
 end if;
 perform rate_weeks_v2('infinity');
 delete from ratings_v2;
 insert into ratings_v2 select * from ratings_run;
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $$;
revoke all on function bcr_stats.rate_weeks_v2(date),bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
