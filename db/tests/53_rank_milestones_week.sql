-- Suite 53, en une transaction annulée, après 53. Fonctionne sur le staging rempli : fiches fictives,
-- classements MS et MD remplacés dans la transaction, tout est restauré par l'annulation.
begin;
set local statement_timeout='120s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-T53-'||i $$;
-- Une actualisation des jalons, dans l'ordre de refresh_v1().
create function pg_temp.pass() returns bigint language plpgsql as $$
begin
  perform bcr_stats.refresh_divisions_v1();
  perform bcr_stats.refresh_partner_milestones_v1();
  return bcr_stats.settle_rank_milestones_v1();
end $$;
create function pg_temp.kinds(i int, b text) returns text language sql stable as $$
  select string_agg(kind||':'||rank,' ' order by array_position(array['number_1','top_10','top_50','top_100'],kind))
  from bcr_stats.milestones_v1 where player=pg_temp.pid(i) and board=b and version='rankings-v1'
    and week=(select date_trunc('week',as_of::timestamp)::date from bcr_stats.rankings_state_v1) $$;
create function pg_temp.solo(i int, rk int, prev int) returns void language sql as $$
  insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week)
  values ('MS','canada','','',rk,pg_temp.pid(i),prev,1600,100,20,'2026-12-14') $$;
create function pg_temp.pair(i int, j int, rk int) returns void language sql as $$
  insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,partner,previous_rank,rating,rd,matches,last_week)
  values ('MD','canada','','',rk,pg_temp.pid(i),pg_temp.pid(j),null,1600,100,20,'2026-12-14') $$;

select pg_advisory_xact_lock(63982572);
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur T53 '||i,'member|ZZ'||(953000+i) from generate_series(1,5) i;
insert into bcr_stats.rankings_state_v1(as_of,compared_to) values('2027-01-06','2027-01-03')
  on conflict(singleton) do update set as_of=excluded.as_of,compared_to=excluded.compared_to;
create temp table closed_before as select * from bcr_stats.milestones_v1 where version='rankings-v1' and week<'2027-01-04';

-- 1. Premier passage sur des données incomplètes : 1 est premier en simple ; 1 et 2 premiers en double.
delete from bcr_stats.rankings_v1 where board in ('MS','MD');
select pg_temp.solo(1,1,null),pg_temp.solo(2,2,null),pg_temp.pair(1,2,1),pg_temp.pair(3,4,2);
select pg_temp.pass();
select pg_temp.check_ok(pg_temp.kinds(1,'MS')='number_1:1 top_10:1 top_50:1 top_100:1'
  and pg_temp.kinds(2,'MS')='top_10:2 top_50:2 top_100:2','premier passage, simple');
select pg_temp.check_ok(pg_temp.kinds(1,'MD')=pg_temp.kinds(2,'MD') and pg_temp.kinds(1,'MD') like 'number_1:1 %',
  'deux partenaires premiers ensemble');

-- 2. L'historique avance : 2 devient premier, 1 est troisième. Un seul N° 1 en simple.
-- 1 et 3 forment la première paire ; 2 n'est plus premier, 1 le reste malgré sa paire avec 2 au 60e rang.
delete from bcr_stats.rankings_v1 where board in ('MS','MD');
select pg_temp.solo(2,1,null),pg_temp.solo(1,3,null),pg_temp.pair(1,3,1),pg_temp.pair(1,2,60);
select pg_temp.check_ok(pg_temp.pass()>0,'jalons retirés');
select pg_temp.check_ok((select array_agg(player) from bcr_stats.milestones_v1 where board='MS' and kind='number_1' and week='2027-01-04')
  =array[pg_temp.pid(2)],'un seul N° 1 en simple');
select pg_temp.check_ok(pg_temp.kinds(1,'MS')='top_10:3 top_50:3 top_100:3','seuils encore atteints, rang à jour');
select pg_temp.check_ok(pg_temp.kinds(1,'MD')='number_1:1 top_10:1 top_50:1 top_100:1'
  and pg_temp.kinds(3,'MD')=pg_temp.kinds(1,'MD'),'meilleure paire retenue');
select pg_temp.check_ok(pg_temp.kinds(2,'MD')='top_100:60','ancien partenaire : top 100 seulement');
select pg_temp.check_ok(pg_temp.kinds(4,'MD') is null,'paire sortie du classement');

-- 3. Rejeu : rien ne change, dates d'inscription comprises.
create temp table replay as select * from bcr_stats.milestones_v1;
select pg_temp.check_ok(pg_temp.pass()=0,'rejeu sans retrait');
select pg_temp.check_ok(not exists((select * from replay except select * from bcr_stats.milestones_v1)
  union all (select * from bcr_stats.milestones_v1 except select * from replay)),'rejeu idempotent');

-- 4. Un rang par âge ou par province ne donne ni ne garde un jalon canadien.
delete from bcr_stats.rankings_v1 where board='MS';
select pg_temp.solo(2,1,null);
insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,rating,rd,matches,last_week)
values ('MS','canada','','U17',1,pg_temp.pid(1),1600,100,20,'2026-12-14'),
       ('MS','province','QC','',1,pg_temp.pid(1),1600,100,20,'2026-12-14');
select pg_temp.pass();
select pg_temp.check_ok(pg_temp.kinds(1,'MS') is null,'premier U17 et provincial : aucun jalon canadien');

-- 5. Semaine suivante : 1 passe premier. Le N° 1 de 2, d'une semaine terminée, reste.
update bcr_stats.rankings_state_v1 set as_of='2027-01-11',compared_to='2027-01-10';
delete from bcr_stats.rankings_v1 where board='MS';
select pg_temp.solo(1,1,null),pg_temp.solo(2,2,1);
select pg_temp.pass();
select pg_temp.check_ok((select string_agg(player||' '||week,', ' order by week) from bcr_stats.milestones_v1 where board='MS' and kind='number_1'
    and player like 'BCR-T53-%')=pg_temp.pid(2)||' 2027-01-04, '||pg_temp.pid(1)||' 2027-01-11','semaine terminée conservée');
select pg_temp.check_ok(not exists(select * from closed_before except select * from bcr_stats.milestones_v1),'anciennes semaines intactes');

-- 6. Chaîne d'actualisation et droits.
select pg_temp.check_ok((select prosrc like '%refresh_partner_milestones_v1()%settle_rank_milestones_v1()%' from pg_proc
  where oid='bcr_stats.refresh_v1()'::regprocedure),'appelée par refresh_v1');
select pg_temp.check_ok(not has_function_privilege('anon','bcr_stats.settle_rank_milestones_v1()','execute')
  and not has_function_privilege('authenticated','bcr_stats.settle_rank_milestones_v1()','execute')
  and not has_function_privilege('authenticated','bcr_stats.refresh_v1()','execute'),'droits');
select 'bcr_rank_milestones_53 = OK' result;
rollback;
