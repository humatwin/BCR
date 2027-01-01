-- Retrait de 68 : calcul de 16 rétabli à l'identique (départ à 1500 pour tous), niveaux de calibration supprimés.
-- Ensuite, dans une transaction distincte : select bcr_stats.refresh_v1();
set local search_path=pg_catalog;
do $$ begin
  if to_regprocedure('bcr_stats.rate_weeks_v2(date)') is null then raise exception 'Migration 68 absente.' using errcode='55000'; end if;
end $$;
create or replace function bcr_stats.refresh_ratings_v2() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; expected bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2 on commit drop as select * from rated_seats_v2() limit 0;
 truncate rated_v2;
 insert into rated_v2 select * from rated_seats_v2();
 select count(*) into expected from rated_v2;
 delete from ratings_v2;
 for wk in select distinct date_trunc('week',jour::timestamp)::date from rated_v2 order by 1 loop
  with games as materialized (
   select * from rated_v2 where date_trunc('week',jour::timestamp)::date=wk
  ), prior as materialized (
   select a.player,a.pool,coalesce(h.rating,1500) r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct g.player,g.pool from games g) a
   left join lateral (
    select * from ratings_v2 h where (h.player,h.pool)=(a.player,a.pool)
     and h.period_start<wk order by h.period_start desc limit 1
   ) h on true
  ), opponents as (
   select m.*,
    case when m.partner is null then o.r
     else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev
     else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from games m
   join prior me on (me.player,me.pool)=(m.player,m.pool)
   join prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join prior part on (part.player,part.pool)=(m.partner,m.pool)
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  insert into ratings_v2
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $$;
drop function bcr_stats.rate_weeks_v2(date);
drop table bcr_stats.rating_levels_v2,bcr_stats.rating_calibration_v2;
revoke all on function bcr_stats.refresh_ratings_v2() from public,anon,authenticated;
do $$ begin
  if (select md5(prosrc) from pg_proc where oid='bcr_stats.refresh_ratings_v2()'::regprocedure)<>'483827f0ad29574da5a0862b026c1744'
  then raise exception 'Le retrait ne rend pas la version de 16.' using errcode='55000'; end if;
end $$;
