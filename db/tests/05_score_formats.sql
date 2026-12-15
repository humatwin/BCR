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
-- Avoid advancing the persistent identity sequences during a rollback test.
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
values(-1,md5('fixture')::uuid,'Fixture','test','2024-01-01','2025-12-31');
insert into registre(id_bcr,nom,cle_interne)
select 'BCR-'||md5(i::text)::uuid,case when i<=2 then 'Same Name' else 'Test '||i end,
       'member|QC000'||i from generate_series(1,5) i;
create function pg_temp.pid(i int) returns text language sql immutable as $$
 select 'BCR-'||md5(i::text)::uuid
$$;
create function pg_temp.send(k int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',md5('fixture')::uuid,d,
 'ts-'||k,code,(select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 perform pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[15,13],[16,14]]');
 perform pg_temp.send(2,'2025-01-02','MS',array[1,2],'[[17,19],[20,21]]');
 perform pg_temp.send(3,'2025-01-03','MS',array[1,2],'[[15,12],[21,15]]');
 perform pg_temp.send(4,'2025-01-04','MS',array[1,2],'[[15,14],[15,12]]');
 perform pg_temp.send(5,'2025-01-05','MS',array[1,2],'[[22,20],[15,12]]');
 perform pg_temp.send(6,'2025-01-06','MS',array[1,2],'[[21,19],[30,29]]');
 perform pg_temp.send(7,'2025-01-07','MS',array[1,2],'[[17,13],[15,12]]');
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,
 'gagnant',vainqueur,'special',false,'membres',
 (select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
 from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
do $$ begin
 if (select count(*) from matchs_lies)<>7 then raise exception 'fixture coverage'; end if;
 if bcr_stats.refresh_v1()<>3 then raise exception 'match count'; end if;
 if
 (select array_agg(rencontre order by jour) from bcr_stats.seats_v1 where player=pg_temp.pid(1))
 is distinct from array['off-ts-1','off-ts-2','off-ts-6']
 or (select sum(played) from bcr_stats.ratings_v1)<>6
 or public.bcr_player_stats_v1(pg_temp.pid(1))#>>'{stats,wins}'<>'2'
 then raise exception 'format eligibility'; end if;
end $$;
select 'format checks passed' result;
rollback;
