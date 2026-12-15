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
 date '2025-01-01'+i%120 jour, case when i<=8280 then 'lot1-' else 'off-' end||i rencontre,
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
 from sample where i<=8280;
insert into resultats select tournoi,i::text,jour,discipline,ids,g,w,null
 from sample where i>8280;
insert into participations
select tournoi,jour,rencontre,case when pos<=n then 'A' else 'B' end,
 (pos-1)%n+1,id,'Fixture',id,null,'fixture','résultat'
from sample cross join lateral jsonb_array_elements_text(ids) with ordinality j(id,pos)
cross join lateral (select jsonb_array_length(ids)/2 n) z;
analyze scores_lot1;
analyze resultats;
analyze participations;
do $$ begin
 if (select count(*) from matchs_joueurs)<>28964
 or (select count(*) from matchs_lies where origine='historique')<>8280
 or (select count(*) from matchs_lies where origine='collecte')<>1629
 or exists(select from matchs_joueurs group by tournoi,jour,rencontre
           having count(distinct id_bcr)<>count(*) or count(*) not in(2,4)
              or count(*) filter(where victoire)*2<>count(*))
 then raise exception 'match volume or balance regression'; end if;
end $$;
explain (analyze,timing off,buffers) select origine,count(*) places,count(distinct id_bcr) profils,
 count(distinct (tournoi,jour,rencontre)) matchs,
 count(*) filter(where victoire) wins,count(*) filter(where not victoire) losses
from bcr_actif.matchs_joueurs group by 1;
explain (analyze,timing off,buffers) select count(*) from bcr_actif.matchs_joueurs where id_bcr='BCR-'||md5('1')::uuid;
rollback;
