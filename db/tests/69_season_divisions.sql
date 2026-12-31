-- Suite 69, en une transaction annulée, après 69. Base locale jetable sans cote (les seuils attendus sont calculés à la main).
begin;
set local statement_timeout='120s';
do $$ begin
 if to_regclass('cron.job') is not null then raise exception 'Base sans pg_cron requise'; end if;
 if exists(select from bcr_stats.ratings_v2) then raise exception 'Base sans cote requise'; end if;
end $$;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-T69-'||i $$;
create function pg_temp.tiers(p text) returns text language sql stable as $$
 select string_agg(tier::text,',' order by period_start) from bcr_stats.divisions_v1 where player=p and pool='singles' $$;

-- 1. Saison et repli sur les seuils fixes.
select pg_temp.check_ok(bcr_stats.division_season_v1('2026-08-31')=2025 and bcr_stats.division_season_v1('2026-09-07')=2026
  and bcr_stats.division_season_v1('2027-01-04')=2026,'saison');
select pg_temp.check_ok(bcr_stats.division_mins_v1('divisions-v2','2026-09-07')='{1400,1550,1700,1850,2000}','repli sans saison');
select pg_temp.check_ok(bcr_stats.division_mins_v1('divisions-v1','2026-09-07')='{1400,1550,1700,1850,2000}','v1 fixe');

-- 2. 200 cotes d'août 2026 : 1005, 1010 … 2000. Joueur 201 provisoire (14 matchs) : jamais compté.
insert into bcr_actif.registre(id_bcr,nom,cle_interne) select pg_temp.pid(i),'Joueur T69 '||i,'member|ZZ'||(969000+i) from generate_series(1,203) i;
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total)
  select pg_temp.pid(i),'singles',date '2026-08-24',1000+5*i,80,0.06,15,15 from generate_series(1,200) i
  union all select pg_temp.pid(201),'singles',date '2026-08-24',2900,80,0.06,14,14;
select bcr_stats.refresh_divisions_v1();
-- Aucun match de la nouvelle saison : rien n'est enregistré, seuils fixes.
select pg_temp.check_ok(not exists(select from bcr_stats.division_seasons),'pas de saison sans match');
select pg_temp.check_ok(pg_temp.tiers(pg_temp.pid(140))='4','1700 : Platine avec les seuils fixes');

-- 3. Premier match de septembre. Quantiles à la main : 1005+5*199*p = 1154,25 ; 1403 ; 1701,5 ; 1900,5 ; 1980,1.
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total) values
  (pg_temp.pid(139),'singles','2026-09-07',1690,80,0.06,2,17),   -- 1695 puis 1690
  (pg_temp.pid(199),'singles','2026-09-07',1978,80,0.06,2,17),   -- 1995 Élite, puis 1978 : tampon, reste Élite
  (pg_temp.pid(198),'singles','2026-09-07',1940,80,0.06,2,17);   -- 1990 Élite, puis 1940 : Diamant
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select array_agg(min_rating order by tier) from bcr_stats.division_seasons where season=2026)='{1150,1400,1700,1900,1980}','seuils de 2026');
select pg_temp.check_ok((select count(*)=5 and bool_and(ratings=200) from bcr_stats.division_seasons),'200 cotes, une seule saison');
select pg_temp.check_ok(bcr_stats.division_mins_v1('divisions-v2','2026-01-05')='{1150,1400,1700,1900,1980}','première saison : seuils de la suivante');
select pg_temp.check_ok(pg_temp.tiers(pg_temp.pid(199))='6,6' and pg_temp.tiers(pg_temp.pid(198))='6,5' and pg_temp.tiers(pg_temp.pid(139))='3,3'
  and pg_temp.tiers(pg_temp.pid(140))='4' and pg_temp.tiers(pg_temp.pid(201)) is null,'paliers');
-- Nombre de cotes d'août par palier, de Bronze à Élite (visé : 30, 50, 60, 40, 16, 4 ; écarts dus à l'arrondi à la dizaine).
select pg_temp.check_ok((select array_agg(n order by tier) from (select tier,count(*) n from bcr_stats.divisions_v1 where period_start='2026-08-24' group by 1) x)
  =array[29,50,60,40,16,5]::bigint[],'parts');

-- 4. Les seuils ne bougent plus de la saison, même si les cotes changent.
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total)
  select pg_temp.pid(i),'singles',date '2026-10-05',1300+5*i,80,0.06,3,20 from generate_series(1,100) i;
update bcr_stats.ratings_v2 set rating=rating+7 where period_start='2026-08-24' and player=pg_temp.pid(50);
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select array_agg(min_rating order by tier) from bcr_stats.division_seasons)='{1150,1400,1700,1900,1980}','seuils fixes dans la saison');

-- 5. Saison suivante : nouveaux seuils ; sans match joué, ni palier ni seuils affichés ne changent.
create temp table avant as select bcr_app.division_card(pg_temp.pid(140),'singles') c140,bcr_app.division_card(pg_temp.pid(199),'singles') c199;
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total) values(pg_temp.pid(200),'singles','2027-09-06',1990,80,0.06,1,16);
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select count(distinct season)=2 from bcr_stats.division_seasons),'deux saisons');
select pg_temp.check_ok((select array_agg(min_rating order by tier) from bcr_stats.division_seasons where season=2026)='{1150,1400,1700,1900,1980}','2026 conservée');
select pg_temp.check_ok((select array_agg(min_rating order by tier) from bcr_stats.division_seasons where season=2027)<>'{1150,1400,1700,1900,1980}','2027 différente');
select pg_temp.check_ok((select c140=bcr_app.division_card(pg_temp.pid(140),'singles') and c199=bcr_app.division_card(pg_temp.pid(199),'singles') from avant),'aucun changement sans jouer');
-- L'échelle publique est celle de la saison en cours.
select pg_temp.check_ok((select array_agg((t->>'min_rating')::int order by (t->>'tier')::int) from jsonb_array_elements(public.bcr_divisions_v1('singles')->'tiers') t where t->>'min_rating' is not null)
  =(select array_agg(min_rating order by tier) from bcr_stats.division_seasons where season=2027) and public.bcr_divisions_v1()->>'version'='divisions-v2','échelle publique');

-- 6. Carte : mêmes champs que 22.
select pg_temp.check_ok(bcr_app.division_card(pg_temp.pid(198),'singles')=jsonb_build_object('version','divisions-v2','tier',5,'name',jsonb_build_object('fr','Diamant','en','Diamond'),
  'min_rating',1900,'rating',1940,'demotion_below',1875,'since','2026-09-07','next',jsonb_build_object('tier',6,'name',jsonb_build_object('fr','Élite','en','Elite'),'min_rating',1980,'points_to_go',40)),'carte');
select pg_temp.check_ok((select c->'next'='null'::jsonb and c->>'demotion_below'='1955' from (select bcr_app.division_card(pg_temp.pid(199),'singles') c) x),'carte Élite');
select pg_temp.check_ok(bcr_app.division_card(pg_temp.pid(201),'singles') is null,'provisoire : aucune carte');

-- 7. Jalons : version v2 seulement. Rejeu identique.
select pg_temp.check_ok(not exists(select from bcr_stats.milestones_v1 where version='divisions-v1')
  and (select count(*) from bcr_stats.milestones_v1 where kind='division_first' and version='divisions-v2')=200,'jalons');
create temp table rejeu as select * from bcr_stats.divisions_v1;
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok(not exists(select * from rejeu except select * from bcr_stats.divisions_v1) and (select count(*) from rejeu)=(select count(*) from bcr_stats.divisions_v1),'rejeu');

-- 8. Moins de 200 cotes ou paliers trop serrés : rien n'est enregistré.
delete from bcr_stats.division_seasons;
delete from bcr_stats.ratings_v2 where player in (select pg_temp.pid(i) from generate_series(1,10) i);
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok(not exists(select from bcr_stats.division_seasons),'190 cotes : seuils gardés');
update bcr_stats.ratings_v2 set rating=1500+random()*20,total=30;
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total)
  select pg_temp.pid(i),'doubles',date '2026-08-24',1510,80,0.06,15,15 from generate_series(1,50) i;
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok(not exists(select from bcr_stats.division_seasons),'paliers trop serrés : seuils gardés');

-- 9. Tables et fonctions privées.
select pg_temp.check_ok(not has_table_privilege('anon','bcr_stats.division_seasons','select') and not has_table_privilege('authenticated','bcr_stats.division_shares','select')
  and not has_function_privilege('anon','bcr_stats.fix_division_seasons_v1(text)','execute') and not has_function_privilege('authenticated','bcr_app.division_card(text,text)','execute'),'privé');
rollback;
