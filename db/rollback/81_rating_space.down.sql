-- Retrait de 81 : fonctions d'après 80. Une transaction. Rien à recalculer.
set local search_path=pg_catalog;
do $$ begin
  if (select strpos(prosrc,'rating_ids') from pg_proc where oid='bcr_stats.refresh_ratings_v2()'::regprocedure)=0
  then raise exception '81 n''est pas installée' using errcode='55000'; end if;
end $$;
create or replace function bcr_stats.rate_weeks_v2(p_from date, p_before date) returns void language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; y int;
begin
 truncate rating_prior;
 for wk in select distinct week from rated_v2 where week>=p_from and week<p_before order by 1 loop
  y:=rating_season_v2(wk);
  if not exists(select from anchors_run where season=y) then
   insert into anchors_run
   select y,p.pool,coalesce((select avg(h.rating) from (select distinct on(player) rating from ratings_run r where r.pool=p.pool
      and rating_season_v2(r.period_start)=y-1 order by player,period_start desc) h),
     (select a.anchor from anchors_run a where a.pool=p.pool and a.season<y order by a.season desc limit 1),1500)
   from (values('singles'),('doubles'),('mixed')) p(pool);
  end if;
  -- Départs calculés avec des fenêtres : des jointures entre listes non estimées prenaient l'essentiel du temps.
  insert into rating_prior
  with entered as materialized (select distinct player,pool,tournoi,discipline from rated_v2 where week=wk),
  prior as materialized (
   select a.player,a.pool,h.rating r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct player,pool from entered) a
   left join lateral (
    select * from ratings_run h where h.player=a.player and h.pool=a.pool order by h.period_start desc limit 1
   ) h on true
  ), entries as materialized (
   select e.*,coalesce(l.level,p.r) known from entered e join prior p using(player,pool) left join rating_levels_v2 l using(player,pool)
  ), draws as materialized (
   select *,coalesce(sum(known) over w,0) s,count(known) over w n from entries
   window w as (partition by pool,tournoi,discipline order by player collate "C" rows between unbounded preceding and unbounded following)
  ), starts as materialized (
   select player,pool,avg((s-coalesce(known,0)+anchor)/(n-(known is not null)::int+1) order by tournoi,discipline collate "C") r from draws join anchors_run a using(pool) where a.season=y group by player,pool
  )
  select wk,p.player,p.pool,coalesce(p.r,s.r),p.vol,p.dev,p.n from prior p left join starts s using(player,pool);
  -- Double et mixte : moyenne d'équipe (16). Le rival équivalent vaut ma cote plus l'écart entre les deux moyennes.
  insert into ratings_run
  with opponents as (
   select m.*,
    case when m.partner is null then o.r else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from rated_v2 m
   join rating_prior me on me.week=wk and me.player=m.player and me.pool=m.pool
   join rating_prior o on o.week=wk and o.player=m.opponents[1] and o.pool=m.pool
   left join rating_prior op on op.week=wk and op.player=m.opponents[2] and op.pool=m.pool
   left join rating_prior part on part.week=wk and part.player=m.partner and part.pool=m.pool
   where m.week=wk
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join rating_prior a on a.week=wk and a.player=p.player and a.pool=p.pool
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
end $$;

create or replace function bcr_stats.refresh_ratings_v2() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare expected bigint; since date; monday date:=date_trunc('week',now() at time zone 'America/Toronto')::date;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,
  opponents text[],won boolean,discipline text,week date) on commit drop;
 create temporary table if not exists rating_prior(week date,player text,pool text,r float8,vol float8,dev float8,n int,
  primary key(week,player,pool)) on commit drop;
 create temporary table if not exists ratings_run(like ratings_v2,primary key(player,pool,period_start)) on commit drop;
 create temporary table if not exists rating_weeks_run(like rating_weeks_v2) on commit drop;
 create temporary table if not exists anchors_run(season int,pool text,anchor float8,primary key(season,pool)) on commit drop;
 truncate rated_v2,rating_weeks_run,ratings_run,anchors_run;
 insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre);
 get diagnostics expected=row_count;
 insert into rating_weeks_run select week,count(*),sum(hashtextextended(r::text,0)) from rated_v2 r group by week;
 -- Première semaine différente. Cotes effacées ou incomplètes : tout refaire.
 select min(week) into since from rating_weeks_run a full join rating_weeks_v2 b using(week)
  where a.seats is distinct from b.seats or a.sig is distinct from b.sig;
 if (select coalesce(sum(played),0) from ratings_v2)<>(select coalesce(sum(seats),0) from rating_weeks_v2)
  or not exists(select from rating_calibration_v2 where before_week=monday) then since:=date '2025-09-01'; end if;
 if since is null then return expected; end if;
 create index if not exists rated_v2_week on rated_v2(week);
 analyze rated_v2;
 if not exists(select from rating_calibration_v2 where before_week=monday) then
  truncate rating_levels_v2;
  for pass in 1..4 loop
   truncate ratings_run,anchors_run; perform seed_ratings_v2();
   perform rate_weeks_v2(since,monday);
   truncate rating_levels_v2;
   insert into rating_levels_v2
    select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
   analyze rating_levels_v2;
  end loop;
  insert into rating_calibration_v2(before_week,seats)
   values(monday,(select count(*) from rated_v2 where week<monday))
   on conflict(singleton) do update set before_week=excluded.before_week,seats=excluded.seats,computed_at=clock_timestamp();
  truncate ratings_run,anchors_run;
 end if;
 perform seed_ratings_v2();
 insert into anchors_run select * from rating_anchors_v2 where since>date '2025-09-01' and season<=rating_season_v2(since);
 insert into ratings_run select distinct on(player,pool) * from ratings_v2 where period_start<since order by player,pool,period_start desc;
 perform rate_weeks_v2(since,'infinity');
 perform sync_rows_v1('ratings_v2','ratings_run',format('period_start>=%L',since));
 perform sync_rows_v1('rating_weeks_v2','rating_weeks_run');
 perform sync_rows_v1('rating_anchors_v2','anchors_run');
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $$;
revoke all on function bcr_stats.rate_weeks_v2(date,date),bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
