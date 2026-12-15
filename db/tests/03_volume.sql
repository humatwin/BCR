-- Disposable staging only. All fixture changes roll back.
begin;
set local statement_timeout='8s';
set local search_path=pg_catalog,bcr_actif;
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from registre)
    or exists(select from scores_lot1) or exists(select from resultats)
    or exists(select from reception) or exists(select from observations)
    or exists(select from bcr_sync.runs where src<>'bc') then
   raise exception 'Requires an empty, unscheduled staging database';
 end if;
end $$;
-- Synthetic keys, dates and scores, never imported or published.
insert into registre(id_bcr,nom,cle_interne)
select 'BCR-'||md5(i::text)::uuid,'Fixture '||i,'member|QC'||lpad(i::text,6,'0')
from generate_series(1,3626) i;
create temp table sample on commit drop as
with draws as (
 select i, md5((i/250)::text||case when i<=8280 then 'h' else 'c' end)::uuid tournoi,
 date '2025-01-01'+i%120 jour, 'lot1-'||i rencontre,
 case when i<=8280 then i<=3862 else i<=8991 end doubles
 from generate_series(1,9909) i
)
select *,case when doubles then 'MD' else 'MS' end discipline,
 to_jsonb(array(select 'BCR-'||md5((1+(i*17+j*101)%3626)::text)::uuid
 from generate_series(1,case when doubles then 4 else 2 end) j order by j)) ids,
 case when i%2=0 then 'A' else 'B' end w,
 case when i%2=0 then '[[21,18],[21,15]]' else '[[17,21],[21,19],[15,21]]' end::jsonb g
from draws;
insert into scores_lot1 select tournoi,jour,rencontre,
 jsonb_build_object('state','ok','event',discipline,'ids',ids,'w',w,'g',g)
 from sample;
insert into bcr_stats.reviewed_rosters
 select tournoi,jour,rencontre,ids,'synthetic regression fixture' from sample;
analyze bcr_stats.reviewed_rosters;
insert into participations
select tournoi,jour,rencontre,case when pos<=n then 'A' else 'B' end,
 (pos-1)%n+1,id,'Fixture',id,null,'fixture','résultat'
from sample cross join lateral jsonb_array_elements_text(ids) with ordinality j(id,pos)
cross join lateral (select jsonb_array_length(ids)/2 n) z;
analyze scores_lot1;
analyze resultats;
analyze participations;
do $$
declare started timestamptz:=clock_timestamp(); n int;
begin
 n:=bcr_stats.refresh_v1();
 if n<>9909 or (select sum(played) from bcr_stats.ratings_v1)<>28964
 then raise exception 'coverage %',n; end if;
 perform set_config('bcr.ms',(extract(epoch from clock_timestamp()-started)*1000)::text,true);
end $$;
select current_setting('bcr.ms') ms,count(*) periods,sum(played) seats from bcr_stats.ratings_v1;
rollback;
