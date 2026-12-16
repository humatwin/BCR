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
 if pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,'2025-01-02','MD',array[3,1,2,4],'[[18,21],[21,15],[19,21]]')<>'intégré'
 or pg_temp.send(3,'2025-01-03','MS',array[2,1],'[[21,12],[21,13]]')<>'intégré'
 or pg_temp.send(4,'2025-01-03','MS',array[1,3],'[[21,18],[21,15]]')<>'intégré'
 then raise exception 'valid fixtures rejected'; end if;
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,
 'gagnant',vainqueur,'special',false,'membres',
 (select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
 from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
set local search_path=pg_catalog,bcr_stats,bcr_actif;
do $$
declare r record; digest jsonb; previous float8;
begin
 select * into r from period_v1(1500,200,0.06,array[1400,1550,1700],array[30,100,300],array[true,false,false]);
 if abs(r.new_r-1464.06)>0.01 or abs(r.new_rd-151.52)>0.01 or abs(r.new_vol-0.059996)>0.000001
 then raise exception 'Glickman reference %',r; end if;
 if idle_rd_v1(100,0.06,10)<=100 or idle_rd_v1(350,0.06,1)<>350
 or volatility_v1(1,0.06,1,5)<=0.06 then raise exception 'idle or upset branch'; end if;
 if refresh_v1()<>4 then raise exception 'match count'; end if;
 if (select count(*) from ratings_v1)<>7 or exists(
   select from ratings_v1 where rd>=350 or sigma<=0 or
   (pool='doubles' and (rating>1500)<>(player in (pg_temp.pid(2),pg_temp.pid(4)))))
 then raise exception 'new players / doubles'; end if;
 select * into r from period_v1(1500,350,0.06,array[1500],array[350*sqrt(3)],array[true]);
 if abs((select rating from ratings_v1 where player=pg_temp.pid(2) and pool='doubles')-r.new_r)>1e-7
 then raise exception 'team variance'; end if;
 select rating into strict previous from ratings_v1 where player=pg_temp.pid(1) and pool='singles' and total=3;
 if previous<=1500 then raise exception 'weekly win count'; end if;
 -- A later week uses the previous deviations, inflated for the idle weeks.
 set constraints all deferred;
 perform pg_temp.send(10,'2025-02-01','MS',array[1,5],'[[21,11],[21,16]]');
 perform pg_temp.send(11,'2025-02-01','MD',array[1,2,4,5],'[[21,10],[21,14]]');
 insert into observations(tid,j,ref,version,detail,etat)
 select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,
  'gagnant',vainqueur,'special',false,'membres',
  (select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
   from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
 from resultats where jour='2025-02-01';
 perform refresh_v1();
 if not exists(select from ratings_v1 where player=pg_temp.pid(1) and pool='singles'
   and total=4 and rating>previous and period_start='2025-01-27') then raise exception 'chronology'; end if;
 select jsonb_agg(t order by player,pool,period_start) into digest from ratings_v1 t;
 perform refresh_v1();
 if digest is distinct from (select jsonb_agg(t order by player,pool,period_start) from ratings_v1 t)
 then raise exception 'unstable replay'; end if;
 update observations set etat='à vérifier' where ref='ts-1';
 perform refresh_v1();
 if not exists(select from ratings_v1 where player=pg_temp.pid(1) and pool='singles' and total=3
  and period_start='2025-01-27' and rating<>(select (x->>'rating')::float8 from jsonb_array_elements(digest) x
    where x->>'player'=pg_temp.pid(1) and x->>'pool'='singles' and x->>'period_start'='2025-01-27'))
 then raise exception 'historical correction'; end if;
 update observations set etat='à vérifier';
 perform refresh_v1();
 if exists(select from ratings_v1) or exists(select from seats_v1) then raise exception 'stale rows'; end if;
end $$;
select * from period_v1(1500,200,0.06,array[1400,1550,1700],array[30,100,300],array[true,false,false]);
rollback;
