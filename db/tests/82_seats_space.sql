-- Suite 82, sur une base déjà calculée. Annulée à la fin. Environ une minute.
-- 1) Un match retiré puis un match faussé sont refaits à l'identique par le calcul. 2) Écriture à travers la vue. 3) Droits.
begin;
set local statement_timeout='10min';
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.empreinte() returns text language sql as $$ select count(*)||':'||sum(hashtextextended(s::text,0)::numeric) from bcr_stats.seats_v1 s $$;
select bcr_stats.refresh_seats_v1();
create temp table avant as select pg_temp.empreinte() h,(select count(*) from bcr_stats.matches_v1) n,(select count(*) from bcr_stats.places_v1) p;
-- Matchs que le calcul peut refaire : ceux du circuit actuel.
create temp table cible as select m.id,m.tournoi,m.jour,m.rencontre,cardinality(m.roster) c,row_number() over(partition by cardinality(m.roster) order by m.id) r
 from bcr_stats.matches_v1 m join bcr_stats.eligible_v1 e using(tournoi,jour,rencontre);
select pg_temp.check_ok((select count(distinct c)=2 from cible),'simple et double à refaire');
delete from bcr_stats.matches_v1 where id in(select id from cible where r<=20);
select pg_temp.check_ok((select count(*) from bcr_stats.places_v1)=(select p from avant)-120,'places retirées avec le match');
update bcr_stats.matches_v1 set won_a=not won_a where id in(select id from cible where r between 21 and 30);
update bcr_stats.matches_v1 set games='[[21,0],[21,0]]' where id in(select id from cible where r between 31 and 40);
select pg_temp.check_ok(pg_temp.empreinte()<>(select h from avant),'écart vu');
select pg_temp.check_ok(bcr_stats.refresh_seats_v1()=(select n from avant) and pg_temp.empreinte()=(select h from avant),'matchs refaits à l''identique');
-- Une place mal rangée arrête le calcul.
do $$ begin
 begin delete from bcr_stats.places_v1 where (match,pos) in(select match,pos from bcr_stats.places_v1 limit 1); perform bcr_stats.refresh_seats_v1(); raise exception 'Échec place manquante';
 exception when raise_exception then if sqlerrm<>'incomplete seats' then raise; end if; end; end $$;
-- Vue : sortie puis retour de deux matchs, place par place.
create temp table copie as select s.* from bcr_stats.seats_v1 s join cible using(tournoi,jour,rencontre) where r=41;
delete from bcr_stats.seats_v1 s using copie c where s.player=c.player and s.tournoi=c.tournoi and s.jour=c.jour and s.rencontre=c.rencontre;
select pg_temp.check_ok((select count(*) from bcr_stats.places_v1)=(select p from avant)-6,'retrait par la vue');
insert into bcr_stats.seats_v1 select * from copie;
select pg_temp.check_ok(pg_temp.empreinte()=(select h from avant),'retour par la vue');
select pg_temp.check_ok(not has_table_privilege('anon','bcr_stats.seats_v1','select') and not has_table_privilege('authenticated','bcr_stats.matches_v1','select')
 and not has_table_privilege('service_role','bcr_stats.places_v1','select') and not has_function_privilege('anon','bcr_stats.refresh_seats_v1()','execute')
 and not has_function_privilege('anon','bcr_stats.write_seat_v1()','execute'),'droits');
rollback;
