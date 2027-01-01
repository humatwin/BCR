-- Après 76, sur une base jetable : matchs_fictifs.sql (weeks=68, players=100, per=16) puis archive_fictive.sql (db/replay). Annulée.
begin;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.sig() returns text language plpgsql as $$
declare t text; n numeric; r text:='';
begin
 foreach t in array array['seats_v1','ratings_v2','rating_weeks_v2','ranking_players_v1','ranking_pairs_v1','rankings_v1','divisions_v1'] loop
  execute format('select count(*)*1000+coalesce(sum(hashtextextended(x::text,0)),0) from bcr_stats.%I x',t) into n; r:=r||t||n||' ';
 end loop; return r;
end $$;
-- Ce que l'app montre : journées, tableaux, état du tournoi, matchs du mois, poids des joueurs dans la recherche.
create function pg_temp.shown() returns table(k text,v text) language sql as $$
 select 'jour '||x.tid||x.d||i.match,(i.status,i.discipline,i.round,i.slot,i.per_side)::text from (select tid,day d from bcr_archive.days where hashtext(tid::text)%4=0) x cross join lateral bcr_app.day_items(x.tid,x.d) i
 union all select 'tableau '||x.tid||m.rencontre,m::text from (select distinct tid from bcr_archive.days where hashtext(tid::text)%4=0) x cross join lateral bcr_app.event_draw_matches(x.tid) m
 union all select 'état '||x.tid,((public.bcr_event_status_v1(x.tid)->'days')::text) from (select distinct tid from bcr_archive.days where hashtext(tid::text)%4=0) x
 union all select 'mois '||m.rencontre,m::text from bcr_app.journal_month_matches('2026-02-01') m
 union all select 'poids '||r.id_bcr,p::text from (select id_bcr from bcr_actif.registre order by 1 limit 40) r cross join lateral bcr_app.player_prominence(r.id_bcr,'2025-01-01') p
 union all select 'match '||s.rencontre,(public.bcr_match_v1(s.tournoi,s.jour,s.rencontre)-'snapshot')::text from (select distinct tournoi,jour,rencontre from bcr_stats.seats_v1 where hashtext(rencontre)%50=0) s $$;
-- Les observations fictives n'ont ni nom ni tour : reprendre celles de l'archive, comme une vraie lecture.
update bcr_actif.observations o set detail=l.detail from bcr_archive.day_log(null) l where l.tid=o.tid and l.ref=o.ref;
insert into bcr_actif.observations(tid,j,ref,version,detail,etat)
 select tid,min(day),'ts-jamais','1','{"tableau":"SMA","tour":"R16","bloc":"9:00 AM","noms":["A B","C D"],"membres":["QC1","QC2"],"score":null,"gagnant":null,"special":false}','sans gagnant' from bcr_archive.days group by tid;
select bcr_stats.refresh_v1();
create temporary table s0 as select pg_temp.sig() s;
create temporary table v0 as select * from pg_temp.shown();
create temporary table p0 as select ctid c from bcr_stats.seats_v1;
select pg_temp.check_ok((select count(*)>500 from v0),'écrans relevés');

-- Trois tournois douteux : score différent, match absent de l'archive, côtés inversés.
create temporary table bad as select tid,row_number() over(order by min(day)) i from bcr_archive.days group by tid order by 2 limit 3;
create temporary table fix as select r.tournoi,r.ref,r.manches,r.joueurs from bcr_actif.resultats r join bad on bad.tid=r.tournoi;
update bcr_actif.resultats set manches='[[21,1],[21,2]]' where (tournoi,ref)=(select tournoi,min(ref) from bcr_actif.resultats join bad on tid=tournoi and i=1 group by 1);
insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select o.tid,o.j,'ts-perdu','1',jsonb_set(o.detail,'{membres}','["QC1","QC2"]'),'statut spécial' from bcr_actif.observations o join bad on bad.tid=o.tid and i=2 and o.etat='intégré' limit 1;
update bcr_actif.resultats set joueurs=(select jsonb_agg(v order by n desc) from jsonb_array_elements(joueurs) with ordinality u(v,n)) where (tournoi,ref)=(select tournoi,min(ref) from bcr_actif.resultats join bad on tid=tournoi and i=3 group by 1);
create temporary table w0 as select (select count(*) from bcr_actif.observations) o,(select count(*) from bcr_actif.resultats) r,(select count(*) from bcr_actif.participations) p;
create temporary table c1 as select bcr_archive.compact(500) j;
select pg_temp.check_ok((select count(*)=3 from bcr_archive.compacted where reason is not null) and (select array_agg(distinct c.reason order by c.reason) from bcr_archive.compacted c join bad using(tid))=array['match absent de l''archive','résultat différent dans l''archive'],
 'tournois douteux gardés');
select pg_temp.check_ok(not exists(select from bcr_actif.resultats r join bcr_archive.compacted c on c.tid=r.tournoi where c.reason is null) and not exists(select from bcr_actif.participations r join bcr_archive.compacted c on c.tid=r.tournoi where c.reason is null)
 and not exists(select from bcr_actif.reception r join bcr_archive.compacted c on c.tid=r.tournoi where c.reason is null) and not exists(select from bcr_actif.observations r join bcr_archive.compacted c on c.tid=r.tid where c.reason is null),'copies lourdes parties');
select pg_temp.check_ok((select count(*) from bcr_actif.observations where j<current_date-61 and tid not in (select tid from bcr_archive.compacted where reason is not null))=0
 and (select count(*)>0 from bcr_actif.observations where j>=current_date-61),'les 60 derniers jours restent');
-- Retour à l'état de départ des tournois douteux.
update bcr_actif.resultats r set manches=f.manches,joueurs=f.joueurs from fix f where (f.tournoi,f.ref)=(r.tournoi,r.ref);
delete from bcr_actif.observations where ref='ts-perdu';
select pg_temp.check_ok(bcr_archive.compact(500)->>'compactes'='0','un tournoi gardé attend une nouvelle lecture ou 30 jours');
delete from bcr_archive.compacted where reason is not null;
select pg_temp.check_ok((select bcr_archive.compact(500)->>'gardes')='0','tout est compacté ensuite');
-- Plus de tournois à relire que ne le permet un passage : rien ne disparaît en attendant.
do $$ begin execute replace(pg_get_functiondef('bcr_archive.add_seat_matches(int)'::regprocedure),'DEFAULT 100','DEFAULT 3'); end $$;
select bcr_stats.refresh_v1();
select pg_temp.check_ok((select count(*)>3 from bcr_archive.seated where read_at='-infinity'),'des tournois attendent leur relecture');
select pg_temp.check_ok(s=pg_temp.sig(),'rien ne disparaît en attendant la relecture') from s0;
do $$ begin execute replace(pg_get_functiondef('bcr_archive.add_seat_matches(int)'::regprocedure),'DEFAULT 3','DEFAULT 100'); end $$;
do $$ declare i int:=0; begin loop perform bcr_stats.refresh_v1(); i:=i+1; exit when i>5 or not exists(select from bcr_archive.seated where read_at='-infinity'); end loop; end $$;
select pg_temp.check_ok(s=pg_temp.sig(),'mêmes places, cotes, classements et divisions') from s0;
select pg_temp.check_ok(not exists(select c from p0 except select ctid from bcr_stats.seats_v1),'aucune place réécrite');
create temporary table v1 as select * from pg_temp.shown();
select pg_temp.check_ok(not exists((table v0 except table v1) union all (table v1 except table v0)),'mêmes écrans');
select pg_temp.check_ok(bcr_archive.compact(500) @> '{"compactes":0,"gardes":0}','rien de plus à faire');

-- Une photo reliée à un vieux match : la participation revient, sans changer les places.
create temporary table m as select s.tournoi,s.jour,s.rencontre,s.player from bcr_stats.seats_v1 s join bcr_archive.compacted c on c.tid=s.tournoi order by 1,2,3,4 limit 1;
insert into auth.users(id,email) values(md5('t76')::uuid,'t76@example.invalid');
do $$ declare b text:=pg_get_functiondef('bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text)'::regprocedure); q text; begin
 q:=substring(b from 'insert into bcr_actif[.]participations.*?on conflict do nothing;');
 q:=replace(replace(replace(q,'p_event','(select tournoi from m)'),'p_day','(select jour from m)'),'p_match','(select rencontre from m)'); execute q; execute q;
end $$;
select pg_temp.check_ok((select count(*) in (2,4) and bool_or(p.id_bcr=m.player) and count(distinct (cote,place))=count(*) from bcr_actif.participations p join m using(tournoi,jour,rencontre)),'participation recréée une seule fois');

select pg_temp.check_ok((select count(*)=3 from cron.job where jobname in ('bcr-archive','bcr-archive-semaine','bcr-archive-compactage')),'tâches');
select pg_temp.check_ok(not exists(select from (values('anon'),('authenticated'),('service_role')) r(r) where has_function_privilege(r.r,'bcr_archive.compact(int)','execute')
 or has_function_privilege(r.r,'bcr_archive.day_log(uuid,date,date)','execute') or has_function_privilege(r.r,'bcr_app.day_items(uuid,date)','execute') or has_table_privilege(r.r,'bcr_archive.compacted','select')),'fermé aux clients');
select 'bcr_compact_results_76 = OK' resultat;
rollback;
