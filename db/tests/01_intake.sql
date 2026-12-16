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
set constraints all deferred;
do $$ begin
 if pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[21,10],[21,18]]')<>'doublon'
 or pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[21,13],[21,18]]')<>'à vérifier'
 or pg_temp.send(5,'2025-01-01','MS',array[1,1],'[[21,13],[21,18]]')<>'à vérifier'
 or pg_temp.send(6,'2025-01-01','MS',array[1,99],'[[21,13],[21,18]]')<>'à vérifier'
 or pg_temp.send(7,'2025-01-01','MS',array[3,4],'[[31,30],[21,18]]')<>'à vérifier'
 or pg_temp.send(8,'2023-12-31','MS',array[3,4],'[[21,15],[21,18]]')<>'à vérifier'
 or pg_temp.send(9,current_date+1,'MS',array[3,4],'[[21,15],[21,18]]')<>'à vérifier'
 then raise exception 'intake guard failed'; end if;
 if (select count(*) from resultats)<>4 or (select count(*) from matchs_joueurs)<>10
 or (select count(*) from participations)<>10 or (select count(*) from au('2026-01-03'))<>0
 or (select count(*) from au('2026-01-02'))<>3
 or (select count(distinct id_bcr) from registre where nom='Same Name')<>2
 or (select count(*) from registre where cle_interne='member|QC0001' and id_bcr=pg_temp.pid(1))<>1
 or publier(md5('fixture')::uuid,'2025-01-01','')<>0
 or score_ok('[[21,10],[21,10],[10,21]]','A') or score_ok('[[null,21],[5,21]]','B')
 or score_ok('[[],[]]','A') or score_ok('{}','A')
 then raise exception 'ID, expiry, score, parser or rollback invariant failed'; end if;
 if exists(select from matchs_joueurs where id_bcr=pg_temp.pid(1) and discipline='MD'
 and (cote<>'A' or place<>2 or victoire)) then raise exception 'doubles order'; end if;
end $$;
select 'intake and identity passed' result;
rollback;
