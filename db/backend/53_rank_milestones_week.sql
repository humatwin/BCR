-- 53 • Jalons de rang (22, 42) : provisoires pendant la semaine en cours. Une transaction après 42.
-- Constat du 2026-12-21 en production : chaque actualisation ajoutait ses jalons (N° 1, top 10, 50, 100) sans
-- jamais retirer ceux de l'actualisation précédente. Pendant la reprise de l'historique, des joueurs classés
-- premiers sur des données incomplètes ont donc gardé « N° 1 au Canada » alors qu'ils sont 2e à 6e.
--
-- Règle : tant que la semaine est ouverte, un jalon de rang ne reste que si le joueur est encore sous le seuil
-- dans la liste canadienne toutes catégories (meilleur rang, seul ou en paire). Le rang noté suit ce meilleur
-- rang. Une semaine terminée n'est plus modifiée.
do $$ begin
  if to_regprocedure('bcr_stats.refresh_partner_milestones_v1()') is null
  then raise exception 'La migration 42 doit être installée avant 53' using errcode='55000'; end if;
  if to_regprocedure('bcr_stats.settle_rank_milestones_v1()') is not null
  then raise exception '53 est déjà installée' using errcode='55000'; end if;
end $$;

-- Renvoie le nombre de jalons retirés.
create function bcr_stats.settle_rank_milestones_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 select date_trunc('week',as_of::timestamp)::date into wk from rankings_state_v1 where singleton;
 if not found then return 0; end if;
 with best as materialized (
   select x.player,r.board,min(r.rank) rank
   from rankings_v1 r cross join lateral (values (r.player),(r.partner)) x(player)
   where r.scope='canada' and r.age='' and r.board in ('MS','WS','MD','WD','XD') and x.player is not null
   group by x.player,r.board
 ), gone as (
   delete from milestones_v1 m
   where m.version='rankings-v1' and m.week=wk
     and not exists(select from best b where b.player=m.player and b.board=m.board
       and b.rank<=case m.kind when 'number_1' then 1 when 'top_10' then 10 when 'top_50' then 50 when 'top_100' then 100 end)
   returning 1
 ), moved as (
   update milestones_v1 m set rank=b.rank from best b
   where m.version='rankings-v1' and m.week=wk and b.player=m.player and b.board=m.board and m.rank<>b.rank
     and b.rank<=case m.kind when 'number_1' then 1 when 'top_10' then 10 when 'top_50' then 50 when 'top_100' then 100 end
 )
 select count(*) into n from gone;
 return n;
end $$;

create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 perform refresh_divisions_v1();
 perform refresh_partner_milestones_v1();
 perform settle_rank_milestones_v1();
 return n;
end $$;
revoke all on function bcr_stats.settle_rank_milestones_v1(),bcr_stats.refresh_v1() from public,anon,authenticated;

-- Correction immédiate de la semaine en cours, sans recalculer les cotes ni les classements.
select bcr_stats.settle_rank_milestones_v1();
