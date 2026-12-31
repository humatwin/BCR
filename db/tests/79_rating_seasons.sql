-- Suite 79, en une transaction annulée, après 79. Noms fictifs, calcul sur quatre joueurs seulement.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
select pg_temp.check_ok(bcr_stats.rating_season_v2('2026-08-24')=2025 and bcr_stats.rating_season_v2('2026-08-31')=2026 and bcr_stats.rating_season_v2('2025-09-01')=2025
 and bcr_stats.rating_season_v2('2027-08-30')=2027,'la semaine du 1er septembre ouvre la saison');
insert into bcr_actif.registre(nom,cle_interne) values('Ana Un','member|QC9979001'),('Bo Deux','member|ZZ7902'),('Cé Trois','member|ZZ7903'),('Dé Quatre','member|ZZ7904');
create function pg_temp.f(n text) returns text language sql as $$ select id_bcr from bcr_actif.registre where cle_interne='member|'||n $$;
create temp table before on commit drop as select count(*) n from bcr_stats.rating_seeds_v2;
insert into bcr_stats.rating_seeds_v2 values
 ('QC9979001','autre ecriture','singles',1800,80,0.06,'2025-05-05'),('ZZ7902',bcr_actif.nom_cle('Bo Deux'),'singles',1600,90,0.06,'2025-05-05'),
 ('ZZ7903',bcr_actif.nom_cle('Quelqu''un d''autre'),'singles',2400,60,0.06,'2025-05-05'),('ZZ7999','sans fiche','singles',2400,60,0.06,'2025-05-05');
create temp table rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,opponents text[],won boolean,discipline text,week date) on commit drop;
create temp table rating_prior(week date,player text,pool text,r float8,vol float8,dev float8,n int,primary key(week,player,pool)) on commit drop;
create temp table ratings_run(like bcr_stats.ratings_v2,primary key(player,pool,period_start)) on commit drop;
create temp table anchors_run(season int,pool text,anchor float8,primary key(season,pool)) on commit drop;
select bcr_stats.seed_ratings_v2();
select pg_temp.check_ok(exists(select from ratings_run where player=pg_temp.f('QC9979001') and rating=1800 and total=0) and exists(select from ratings_run where player=pg_temp.f('ZZ7902')),'numéro provincial, ou même nom');
select pg_temp.check_ok(not exists(select from ratings_run where player=pg_temp.f('ZZ7903')),'numéro repris par une autre personne refusé');
delete from ratings_run where player not in (pg_temp.f('QC9979001'),pg_temp.f('ZZ7902'));
create function pg_temp.play(a text,b text,d date,ref text) returns void language sql as $$
 insert into rated_v2 select p,'00000000-0000-4000-8000-000000000079',d,ref,'singles',null,array[o],w,'SD A',date_trunc('week',d::timestamp)::date
 from (values(pg_temp.f(a),pg_temp.f(b),true),(pg_temp.f(b),pg_temp.f(a),false)) v(p,o,w) $$;
select pg_temp.play('QC9979001','ZZ7902','2025-10-04','a'),pg_temp.play('ZZ7903','ZZ7904','2025-10-04','b'),pg_temp.play('QC9979001','ZZ7903','2026-10-03','c');
select bcr_stats.rate_weeks_v2('2025-09-01','infinity');
select pg_temp.check_ok((select anchor=1700 from anchors_run where season=2025 and pool='singles') and (select anchor=1500 from anchors_run where season=2025 and pool='mixed'),'ancrage : moyenne de la saison finie, 1500 sans joueur');
select pg_temp.check_ok((select r=1800 and n=0 from rating_prior where player=pg_temp.f('QC9979001') and week='2025-09-29'),'départ à l''état de 2024-2025');
-- Deux connus (1800 et 1600) et l'ancrage : tous les inscrits du tableau de la même semaine.
select pg_temp.check_ok((select abs(r-1700)<1e-9 from rating_prior where player=pg_temp.f('ZZ7904') and week='2025-09-29'),'nouveau ramené vers l''ancrage');
select pg_temp.check_ok((select abs(a.anchor-(select avg(rating) from ratings_run where period_start='2025-09-29'))<1e-9 from anchors_run a where season=2026 and pool='singles'),'ancrage de la saison suivante');
select pg_temp.check_ok((select p.r=r.rating from rating_prior p join ratings_run r on r.player=p.player and r.period_start='2025-09-29' where p.player=pg_temp.f('QC9979001') and p.week='2026-09-28'),'aucune cote ne saute en septembre');
select pg_temp.check_ok((select total=2 from ratings_run where player=pg_temp.f('QC9979001') and period_start='2026-09-28'),'matchs comptés depuis septembre 2025');
select pg_temp.check_ok(not exists(select from pg_class c where c.oid in ('bcr_stats.rating_seeds_v2'::regclass,'bcr_stats.rating_anchors_v2'::regclass) and not relrowsecurity)
 and not has_table_privilege('anon','bcr_stats.rating_seeds_v2','select') and not has_function_privilege('authenticated','bcr_stats.seed_ratings_v2()','execute'),'droits');
rollback;
-- Après une actualisation complète : aucune ligne avant septembre 2025, toutes les places comptées, ancrages gardés.
do $$ begin
 if exists(select from bcr_stats.ratings_v2 where period_start<'2025-09-01') or (select sum(played) from bcr_stats.ratings_v2)<>(select sum(seats) from bcr_stats.rating_weeks_v2)
  or (select count(*) from bcr_stats.rating_anchors_v2 where season=2026)<>3 then raise exception 'Échec cotes installées'; end if; end $$;
