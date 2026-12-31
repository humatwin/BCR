-- Suite 78, en une transaction annulée, après 78 et un passage de keep_faced. Vraies fiches de l'archive, rien d'écrit ne reste.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create temp table who as select person from bcr_archive.faced_sums order by days desc,person limit 5;
select pg_temp.check_ok((select count(*)=5 from who),'bilans présents');
select pg_temp.check_ok(not exists((select w.person me,f.* from who w,bcr_archive.faced(array[w.person]) f) except all (select w.person,f.* from who w,bcr_archive.faced_live(array[w.person]) f))
 and not exists((select w.person me,f.* from who w,bcr_archive.faced_live(array[w.person]) f) except all (select w.person,f.* from who w,bcr_archive.faced(array[w.person]) f)),'mêmes lignes');
select pg_temp.check_ok(not exists((select f.* from bcr_archive.faced(array(select person from who)) f) except all (select f.* from bcr_archive.faced_live(array(select person from who)) f)),'plusieurs personnes');
-- Une journée relue rend le bilan périmé : calcul direct, puis bilan refait.
update bcr_archive.faced_sums set matches=array_fill(9::smallint,array[cardinality(matches)]) where person=(select person from who limit 1);
select pg_temp.check_ok((select bool_and(matches=9) from bcr_archive.faced(array[(select person from who limit 1)])),'bilan gardé utilisé');
update bcr_archive.days set read_at=clock_timestamp() where id=(select days[1] from bcr_archive.presence where person=(select person from who limit 1));
select pg_temp.check_ok(not exists(select from bcr_archive.faced(array[(select person from who limit 1)]) except select from bcr_archive.faced_live(array[(select person from who limit 1)]))
 and (select not bool_and(matches=9) from bcr_archive.faced(array[(select person from who limit 1)])),'bilan périmé ignoré');
select pg_temp.check_ok(not has_table_privilege('anon','bcr_archive.faced_sums','select') and not has_function_privilege('anon','bcr_archive.keep_faced(int)','execute'),'droits');
rollback;
