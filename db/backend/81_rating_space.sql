-- 81 • Le calcul des cotes prend trois fois moins de place pendant son travail. Une transaction après 80.
-- Constat en production (2026-12-31, forfait de 500 Mo) : chaque actualisation ajoutait 60 Mo pendant deux minutes, surtout à cause
-- des identifiants de 40 caractères répétés jusqu'à cinq fois par place dans la table temporaire rated_v2.
-- rated_v2 porte maintenant des rangs : player, partner, o1, o2 (rating_ids, ordre « C » des identifiants), draw (ordre tournoi puis
-- tableau) et m (ordre jour, tournoi, rencontre). Les additions se font dans le même ordre : mêmes cotes, à l'octet près.
-- Les empreintes de semaine gardent leur forme : rien à refaire. Retrait : db/rollback/81_rating_space.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.rate_weeks_v2(date,date)')) is distinct from '94760fa26c2e64eb7f735fc61942f3da'
    or (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.refresh_ratings_v2()')) is distinct from 'd87a5dd6efe3d976de5ba33ad8a0d287'
  then raise exception '79 et 80 doivent être installées avant 81, sans autre changement' using errcode='55000'; end if;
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
  with entered as materialized (select distinct player pid,pool,draw from rated_v2 where week=wk),
  prior as materialized (
   select a.pid,i.player,a.pool,h.rating r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct pid,pool from entered) a join rating_ids i on i.id=a.pid
   left join lateral (
    select * from ratings_run h where h.player=i.player and h.pool=a.pool order by h.period_start desc limit 1
   ) h on true
  ), entries as materialized (
   select e.*,coalesce(l.level,p.r) known from entered e join prior p using(pid,pool) left join rating_levels_v2 l on l.player=p.player and l.pool=p.pool
  ), draws as materialized (
   select *,coalesce(sum(known) over w,0) s,count(known) over w n from entries
   window w as (partition by pool,draw order by pid rows between unbounded preceding and unbounded following)
  ), starts as materialized (
   select pid,pool,avg((s-coalesce(known,0)+anchor)/(n-(known is not null)::int+1) order by draw) r
   from draws join anchors_run a using(pool) where a.season=y group by pid,pool
  )
  select wk,p.pid,p.player,p.pool,coalesce(p.r,s.r),p.vol,p.dev,p.n from prior p left join starts s using(pid,pool);
  -- Double et mixte : moyenne d'équipe (16). Le rival équivalent vaut ma cote plus l'écart entre les deux moyennes.
  insert into ratings_run
  with opponents as (
   select m.*,
    case when m.partner is null then o.r else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from rated_v2 m
   join rating_prior me on me.week=wk and me.pid=m.player and me.pool=m.pool
   join rating_prior o on o.week=wk and o.pid=m.o1 and o.pool=m.pool
   left join rating_prior op on op.week=wk and op.pid=m.o2 and op.pool=m.pool
   left join rating_prior part on part.week=wk and part.pid=m.partner and part.pool=m.pool
   where m.week=wk
  ), periods as (
   select player pid,pool,array_agg(opp_r order by m) rs,array_agg(opp_dev order by m) devs,array_agg(won order by m) outcomes
   from opponents group by player,pool
  )
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join rating_prior a on a.week=wk and a.pid=p.pid and a.pool=p.pool
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
end $$;

do $do$
declare d text; x record;
begin
 d:=pg_get_functiondef('bcr_stats.refresh_ratings_v2()'::regprocedure);
 for x in select * from (values
  ($q$rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,
  opponents text[],won boolean,discipline text,week date) on commit drop;$q$,
   $q$rated_v2(week date,player int,partner int,o1 int,o2 int,draw int,m int,won boolean,pool text) on commit drop;
 create temporary table if not exists rating_ids(id int primary key,player text not null) on commit drop;$q$),
  ('rating_prior(week date,player text,pool text,','rating_prior(week date,pid int,player text,pool text,'),
  ('primary key(week,player,pool)','primary key(week,pid,pool)'),
  ('truncate rated_v2,rating_weeks_run,','truncate rated_v2,rating_ids,rating_weeks_run,'),
  ($q$ insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre);
 get diagnostics expected=row_count;
 insert into rating_weeks_run select week,count(*),sum(hashtextextended(r::text,0)) from rated_v2 r group by week;$q$,
   $q$ insert into rating_ids select row_number() over(order by player collate "C"),player from (select distinct player from seats_v1) p;
 analyze rating_ids;
 with r as materialized (
  select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date week
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre)
 ), sums as (
  insert into rating_weeks_run select week,count(*),sum(hashtextextended(r::text,0)) from r group by week
 )
 insert into rated_v2 select r.week,i.id,part.id,a.id,b.id,dense_rank() over(order by r.tournoi,r.discipline collate "C"),
   dense_rank() over(order by r.jour,r.tournoi,r.rencontre collate "C"),r.won,r.pool
  from r join rating_ids i on i.player=r.player left join rating_ids part on part.player=r.partner
  left join rating_ids a on a.player=r.opponents[1] left join rating_ids b on b.player=r.opponents[2];
 get diagnostics expected=row_count;$q$)) v(o,n) loop
  if length(d)-length(replace(d,x.o,''))<>length(x.o) then raise exception 'Repère introuvable ou répété : %',x.o using errcode='55000'; end if;
  d:=replace(d,x.o,x.n);
 end loop;
 execute d;
end $do$;
revoke all on function bcr_stats.rate_weeks_v2(date,date),bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;
