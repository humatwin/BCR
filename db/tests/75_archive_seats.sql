-- Après 75, sur une base jetable sans match (db/replay/rejouer.sh). Personnes fictives. Annulée.
-- L'égalité entre circuit actuel et archive est vérifiée par db/replay/comparer_75.sh.
begin;
do $$ begin if exists(select from bcr_stats.seats_v1) or exists(select from bcr_archive.days) then raise exception 'Base sans match requise'; end if; end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('t75-'||i)::uuid $$;
-- Un match de page : tableau, tour, joueurs « NUM Prénom Nom », score, gagnant.
create function pg_temp.m(t text,r text,p text[],s jsonb,g text,special boolean default false) returns jsonb language sql as $$
 select jsonb_build_object('bloc','9:00 AM','tableau',t,'tour',r,'lieu',null,'noms',(select jsonb_agg(substr(x,position(' ' in x)+1) order by n) from unnest(p) with ordinality u(x,n)),
  'membres',(select jsonb_agg(split_part(x,' ',1) order by n) from unnest(p) with ordinality u(x,n)),'score',s,'gagnant',g,'special',special) $$;
create function pg_temp.seats(i int) returns bigint language sql as $$ select count(*) from bcr_stats.seats_v1 where tournoi=pg_temp.ev(i) $$;
create function pg_temp.fiche(n text) returns text language sql as $$ select id_bcr from bcr_actif.registre where cle_interne='member|'||n $$;
insert into bcr_archive.tournaments(tid,title,organizer,starts_on,ends_on,date_raw) values
 (pg_temp.ev(1),'Ontario Open','Badminton Ontario','2026-01-05','2026-01-06','t'),(pg_temp.ev(2),'Club Night','Club Z','2026-01-05','2026-01-05','t'),
 (pg_temp.ev(3),'BC Open','Badminton BC','2026-02-02','2026-02-03','t'),(pg_temp.ev(4),'Old Ontario','Badminton Ontario','2019-01-05','2019-01-05','t'),
 (pg_temp.ev(5),'Alberta Open','Badminton Alberta','2026-03-02','2026-03-03','t');
insert into bcr_actif.registre(nom,cle_interne) values('Zoé Tremblay','member|QC100');

select bcr_archive.store_day(pg_temp.ev(1),'2026-01-05',jsonb_build_array(
 pg_temp.m('SMA','Finale',array['QC100 Zoe Tremblay [2]','ON1000 Ann Lee'],'[[21,10],[21,18]]','A'),
 pg_temp.m('SMA','Demie',array['ON1000 Ann Lee','ON2000 Bo Roy'],'[[15,9],[13,15],[16,14]]','A'),
 pg_temp.m('DMA','Finale',array['QC100 Zoé Tremblay','ON1000 Ann Lee','ON2000 Bo Roy','AB3000 Cy Fox'],'[[18,21],[19,21]]','B'),
 pg_temp.m('SMA','Forfait',array['QC100 Zoé Tremblay','ON2000 Bo Roy'],'[[21,0],[21,0]]','A',true),
 pg_temp.m('SMA','Incomplet',array['QC100 Zoé Tremblay','AB3000 Cy Fox'],'[[21,10]]','A'),
 pg_temp.m('SMA','Faux gagnant',array['QC100 Zoé Tremblay','AB3000 Cy Fox'],'[[21,10],[21,11]]','B'),
 pg_temp.m('SMA','Score impossible',array['QC100 Zoé Tremblay','AB3000 Cy Fox'],'[[21,20],[21,11]]','A'),
 pg_temp.m('DMA','Équipe seule',array['QC100 Zoé Tremblay','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Sans numéro',array['QC100 Zoé Tremblay',' Dan Ray'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Autre nom',array['QC100 Zelda Tremblay','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Deux noms A',array['ON4000 Eve Kim','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Deux noms B',array['ON4000 Guy Kim','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Homonyme A',array['ON5000 Ida Ng','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','Homonyme B',array['ON6000 Ida Ng','ON1000 Ann Lee'],'[[21,10],[21,11]]','A')));
select bcr_archive.store_day(pg_temp.ev(2),'2026-01-05',jsonb_build_array(pg_temp.m('SMA','Finale',array['QC100 Zoé Tremblay','ON1000 Ann Lee'],'[[21,10],[21,18]]','A')));
select bcr_archive.store_day(pg_temp.ev(4),'2019-01-05',jsonb_build_array(pg_temp.m('SMA','Finale',array['QC100 Zoé Tremblay','ON1000 Ann Lee'],'[[21,10],[21,18]]','A')));
select pg_temp.check_ok(bcr_stats.refresh_if_new_v1() @> '{"refreshed":true,"matches":3}','archive nouvelle : trois matchs comptés');
select pg_temp.check_ok(pg_temp.seats(1)=8 and pg_temp.seats(2)=0 and pg_temp.seats(4)=0,'deux simples et un double ; club et vieille saison non comptés');
select pg_temp.check_ok((select array_agg(cle_interne order by cle_interne)=array['member|AB3000','member|ON1000','member|ON2000','member|QC100'] from bcr_actif.registre),
 'fiches créées sans deviner : ni deux noms pour un numéro, ni deux numéros pour un nom, ni autre nom');
select pg_temp.check_ok((select matches=3 and held=5 and cardinality(waiting)=5 from bcr_archive.seated where tid=pg_temp.ev(1)),'cinq matchs en attente d''identité');
select pg_temp.check_ok((select partner=pg_temp.fiche('ON1000') and opponents=array[pg_temp.fiche('ON2000'),pg_temp.fiche('AB3000')] and not won and pf=37 and pa=42 and gf=0 and ga=2 and side='A' and position_in_side=1 and origine='collecte' and rencontre like 'off-ts-%'
 from bcr_stats.seats_v1 where player=pg_temp.fiche('QC100') and discipline='DMA'),'double : équipe, rivaux, points et ordre');
select pg_temp.check_ok((select count(*)=1 and min(title)='Ontario Open' from bcr_sync.tournaments where tid in (pg_temp.ev(1),pg_temp.ev(2),pg_temp.ev(4))),'titre du tournoi reconnu seulement');
select pg_temp.check_ok((select count(*) from bcr_stats.ratings_v2)=(select count(distinct (player,case when partner is null then 1 else 2 end)) from bcr_stats.seats_v1),'cotes calculées');
select pg_temp.check_ok(bcr_stats.refresh_if_new_v1() ? 'unchanged','rien de nouveau');

-- Correction d'une journée, puis journée ajoutée.
select bcr_archive.store_day(pg_temp.ev(1),'2026-01-05',jsonb_build_array(
 pg_temp.m('SMA','Finale',array['QC100 Zoe Tremblay [2]','ON1000 Ann Lee'],'[[10,21],[18,21]]','B'),
 pg_temp.m('SMA','Demie',array['ON1000 Ann Lee','ON2000 Bo Roy'],'[[15,9],[13,15],[16,14]]','A'),
 pg_temp.m('SMA','Autre nom',array['QC100 Zelda Tremblay','ON1000 Ann Lee'],'[[21,10],[21,11]]','A')));
select bcr_archive.store_day(pg_temp.ev(1),'2026-01-06',jsonb_build_array(pg_temp.m('SMA','Exhibition',array['ON7000 Lou Ott','QC100 Zoé Tremblay'],'[[21,10],[21,18]]','A')));
select pg_temp.check_ok(bcr_stats.refresh_if_new_v1() @> '{"refreshed":true,"matches":3}','correction, retrait et ajout');
select pg_temp.check_ok((select not won and games='[[10,21],[18,21]]' from bcr_stats.seats_v1 where player=pg_temp.fiche('QC100') and jour='2026-01-05'),'résultat corrigé');

-- Une fiche au bon nom arrive : le match en attente compte.
insert into bcr_actif.registre(nom,cle_interne) values('Eve Kim','member|ON4000');
select bcr_archive.store_day(pg_temp.ev(3),'2026-02-02',jsonb_build_array(pg_temp.m('SDA','Finale',array['ON4000 Guy Kim','ON1000 Ann Lee'],'[[21,10],[21,11]]','A')));
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=0 and (select held=1 from bcr_archive.seated where tid=pg_temp.ev(3)),'autre nom que la fiche : en attente');
update bcr_actif.registre set nom='Guy Kim' where cle_interne='member|ON4000';
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=2 and (select held=0 from bcr_archive.seated where tid=pg_temp.ev(3)),'identité confirmée : compté');

-- Même numéro provincial, nom avec ou sans second prénom ou dans un autre ordre : une seule fiche, nommée comme le plus souvent.
-- Prénoms différents, numéro de club, ou une écriture qui est aussi le nom d'un autre numéro : en attente.
select bcr_archive.store_day(pg_temp.ev(5),'2026-03-02',jsonb_build_array(
 pg_temp.m('SMA','A',array['AB8000 Amy Li Wong','ON1000 Ann Lee'],'[[21,10],[21,11]]','A'),pg_temp.m('SMA','B',array['AB8000 Wong Amy','ON1000 Ann Lee'],'[[21,10],[21,12]]','A'),
 pg_temp.m('SMA','C',array['AB8100 Tim Hall','ON1000 Ann Lee'],'[[21,10],[21,13]]','A'),pg_temp.m('SMA','D',array['AB8100 Tom Hall','ON1000 Ann Lee'],'[[21,10],[21,14]]','A'),
 pg_temp.m('SMA','E',array['CSF82 Kim Roy','ON1000 Ann Lee'],'[[21,10],[21,15]]','A'),pg_temp.m('SMA','F',array['CSF82 Kim Jo Roy','ON1000 Ann Lee'],'[[21,10],[21,16]]','A'),
 pg_temp.m('SMA','G',array['AB8300 Sam Poe','ON1000 Ann Lee'],'[[21,10],[21,17]]','A'),pg_temp.m('SMA','H',array['AB8300 Sam Ray Poe','AB8400 Sam Poe'],'[[21,10],[21,18]]','A')));
select bcr_archive.store_day(pg_temp.ev(5),'2026-03-03',jsonb_build_array(pg_temp.m('SMA','I',array['AB8000 Amy Li Wong','ON2000 Bo Roy'],'[[21,10],[21,11]]','A'),
 pg_temp.m('SMA','J',array['ON2000 Bo Max Roy','AB3000 Cy Fox'],'[[21,10],[21,11]]','A')));
select bcr_stats.refresh_v1();
select pg_temp.check_ok((select array_agg(nom order by nom collate "C")=array['Amy Li Wong'] from bcr_actif.registre where cle_interne ~ 'AB8|CSF82'),'une fiche, écriture la plus fréquente ; les autres attendent');
select pg_temp.check_ok((select count(*)=3 from bcr_stats.seats_v1 where player=pg_temp.fiche('AB8000')) and (select count(*)=2 from bcr_stats.seats_v1 where player=pg_temp.fiche('ON2000') and tournoi=pg_temp.ev(5))
 and (select matches=4 and held=6 from bcr_archive.seated where tid=pg_temp.ev(5)),'second prénom : compté ; prénoms différents, club et nom partagé : en attente');

select pg_temp.check_ok((select count(*)=2 from bcr_archive.people where id=any(bcr_archive.profile_people(pg_temp.fiche('AB8000'))))
 and (select count(*)=2 and count(distinct card)=1 and bool_and(id_bcr=pg_temp.fiche('AB8000')) from bcr_archive.person_cards(bcr_archive.profile_people(pg_temp.fiche('AB8000')))),'historique : les deux écritures, une seule carte');

-- L'administrateur exclut un tournoi, puis revient ; il inclut un club.
set local session_replication_role=replica;
insert into bcr_app.rating_events(event_id,included,body,decided_by) values(pg_temp.ev(3),false,null,pg_temp.ev(9)),(pg_temp.ev(2),true,'provincial',pg_temp.ev(9));
set local session_replication_role=origin;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=0 and pg_temp.seats(2)=2 and not exists(select from bcr_archive.seated where tid=pg_temp.ev(3)),'décisions suivies');
delete from bcr_app.rating_events; select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=2 and pg_temp.seats(2)=0,'décisions retirées');

-- Le circuit actuel intègre ensuite le même match, puis se contredit : l'archive ne le compte ni deux fois, ni malgré la contradiction.
create temporary table f as select tid,day,m.ref,m.detail from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) m where tid=pg_temp.ev(3);
insert into bcr_actif.reception(source,tournoi,jour,ref,discipline,joueurs,manches,recu) select 'Tournamentsoftware',tid,day,ref,'SDA',jsonb_build_array(pg_temp.fiche('ON4000'),pg_temp.fiche('ON1000')),detail->'score',clock_timestamp() from f;
insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select tid,day,ref,'1',detail,'intégré' from f;
create temporary table before as select ctid c from bcr_stats.seats_v1 where tournoi=pg_temp.ev(3);
select pg_temp.check_ok((select etat from bcr_actif.reception)='intégré' and bcr_stats.refresh_if_new_v1() ? 'refreshed','intégré par le circuit actuel');
select pg_temp.check_ok(pg_temp.seats(3)=2 and not exists(select c from before except select ctid from bcr_stats.seats_v1),'même match : compté une fois, places non réécrites');
insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select tid,day,ref,'2',jsonb_set(detail,'{score}','[[21,3],[21,4]]'),'à vérifier' from f;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=0,'contradiction du circuit actuel respectée');

-- Même match sous un autre tour dans le circuit actuel.
delete from bcr_actif.observations; update bcr_actif.resultats set ref='ts-autre'; update bcr_actif.reception set ref='ts-autre';
update bcr_actif.participations set rencontre='off-ts-autre'; insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select tid,day,'ts-autre','1',detail,'intégré' from f;
delete from bcr_archive.seated; select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.seats(3)=2 and (select min(rencontre)='off-ts-autre' from bcr_stats.seats_v1 where tournoi=pg_temp.ev(3)),'tour renommé : pas de doublon');

select pg_temp.check_ok(bcr_app.source_status(true,false,'identités à rapprocher')='validated' and bcr_app.source_status(true,true,'identités à rapprocher')='correction_pending'
 and bcr_app.source_status(false,false,'identités à rapprocher')='pending' and bcr_app.source_status(true,true,'intégré')='validated','état affiché');
select pg_temp.check_ok(not exists(select from pg_proc p cross join (values('anon'),('authenticated'),('service_role')) r(r) where p.pronamespace in('bcr_archive'::regnamespace,'bcr_stats'::regnamespace) and p.proname in
  ('stats_since','valid_matches','same_name','same_member','linked','create_profiles','add_seat_matches','refresh_seats_v1','refresh_if_new_v1') and has_function_privilege(r.r,p.oid,'execute'))
 and not has_table_privilege('anon','bcr_archive.seated','select') and not has_table_privilege('authenticated','bcr_archive.seated','select'),'fermé aux clients');
select 'bcr_archive_seats_75 = OK' resultat;
rollback;
