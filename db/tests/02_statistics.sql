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
declare a jsonb; b jsonb;
begin
 if refresh_v1()<>4 then raise exception 'eligible count'; end if;
 a:=summary_v1(pg_temp.pid(1));
 b:=summary_v1(pg_temp.pid(2),'MD',pg_temp.pid(4),pg_temp.pid(1));
 if not a @> '{"matches":4,"wins":2,"losses":2,"win_rate":0.5,"deciders":1,"deciders_won":0,
 "games_won":5,"games_lost":4,"winning_days":0,"best_winning_days":1,"tournaments":1}'
 or not b @> '{"matches":1,"wins":1,"points_for":57,"points_against":58,"point_difference":-1,"deciders_won":1}'
 or summary_v1(pg_temp.pid(1),p_from=>'2025-01-03',p_to=>'2025-01-03')->>'matches'<>'2'
 or summary_v1(pg_temp.pid(1),p_partner=>pg_temp.pid(2))->>'matches'<>'0'
 or summary_v1(pg_temp.pid(5))->>'win_rate' is not null then raise exception 'summary % %',a,b; end if;
 if refresh_v1()<>4 or summary_v1(pg_temp.pid(1))<>a then raise exception 'replay'; end if;
 insert into observations(tid,j,ref,version,detail,etat)
 select tid,j,ref,'2',detail,'doublon' from observations where ref='ts-1';
 if refresh_v1()<>4 then raise exception 'duplicate'; end if;
 update observations set detail=jsonb_set(detail,'{score}','[]') where version='2';
 if refresh_v1()<>3 then raise exception 'conflicting revision'; end if;
 perform pg_temp.send(2,'2025-01-02','MD',array[3,1,2,4],'[[21,11],[21,13]]');
 if refresh_v1()<>2 then raise exception 'pending correction'; end if;
 update registre set cle_interne='local|held' where id_bcr=pg_temp.pid(3);
 if refresh_v1()<>1 then raise exception 'identity hold'; end if;
 insert into scores_lot1 values(md5('history')::uuid,'2025-01-04','lot1-10',
 jsonb_build_object('event','MS','state','ok','ids',array[pg_temp.pid(1),pg_temp.pid(2)],'w','A','g','[[21,19],[30,29]]'::jsonb));
 insert into participations select md5('history')::uuid,'2025-01-04','lot1-10',cote,place,id_bcr,nom,cle_locale,membre_propose,methode,nature
 from participations where rencontre='off-ts-1';
 if refresh_v1()<>1 then raise exception 'provisional roster'; end if;
 insert into reviewed_rosters select tournoi,jour,rencontre,fiche->'ids','fixture' from scores_lot1;
 if refresh_v1()<>2 then raise exception 'confirmed history'; end if;
 update scores_lot1 set fiche=jsonb_set(fiche,'{g}','[[21,20],[21,10]]');
 if refresh_v1()<>1 then raise exception 'invalid deuce'; end if;
 update scores_lot1 set fiche=jsonb_set(fiche,'{state}','"identity"');
 if (select count(*) from matchs_lies where origine='historique')<>0 then raise exception 'identity quarantine'; end if;
end $$;
select 'statistics passed' result;
rollback;
