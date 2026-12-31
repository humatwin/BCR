-- Après 68, sur une base jetable SANS place ni cote (seats_v1 vide). Trois semaines de simples, calcul refait à la main. Annulée.
begin;
do $$ begin if exists(select from bcr_stats.seats_v1) or exists(select from bcr_stats.ratings_v2)
 then raise exception 'Base sans match requise'; end if; end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p68-'||i)::uuid $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('t68-'||i)::uuid $$;
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
 select pg_temp.pid(i),'Joueur 68 '||i,'member|'||case when i<=3 then 'QC' else 'ON' end||'6800'||i from generate_series(1,6) i;
create function pg_temp.game(k int,d date,label text,w int,l int) returns void language sql as $$
 insert into bcr_stats.seats_v1(player,tournoi,jour,rencontre,discipline,origine,partner,opponents,won,pf,pa,gf,ga,roster,games,side,position_in_side)
 select pg_temp.pid(a),pg_temp.ev(1),d,'off-'||k,label,'historique',null,array[pg_temp.pid(b)],a=w,
  case when a=w then 42 else 20 end,case when a=w then 20 else 42 end,case when a=w then 2 else 0 end,case when a=w then 0 else 2 end,
  jsonb_build_array(pg_temp.pid(w),pg_temp.pid(l)),'[[21,10],[21,10]]',case when a=w then 'A' else 'B' end,1
 from (values(w,l),(l,w)) v(a,b) $$;
-- Semaine 1 : 1 bat 2. Semaine 2 : 1 bat 3 (nouveau) en SMA ; 4 bat 5 en SMC, deux nouveaux. Semaine en cours : 6 bat 1.
select pg_temp.game(1,'2026-01-05','SMA',1,2),pg_temp.game(2,'2026-01-12','SMA',1,3),pg_temp.game(3,'2026-01-12','SMC',4,5),
 pg_temp.game(4,(now() at time zone 'America/Toronto')::date,'SMA',6,1);
set local search_path=pg_catalog,bcr_stats;

-- Calcul indépendant : niveaux après chaque passe, puis cotes finales.
do $$
declare lv float8[]:=array_fill(null::float8,array[6]); a record; b record; c record; d record; e record; f record; g record; x record;
 s float8[]; fin float8[]; last int; monday date:=date_trunc('week',now() at time zone 'America/Toronto')::date;
begin
 for pass in 1..5 loop
  -- Départs : niveau connu de l'autre inscrit et 1500, à parts égales. Première passe : rien de connu, donc 1500,
  -- sauf face à un joueur déjà coté.
  s[1]:=(coalesce(lv[2],1500)+1500)/2; s[2]:=(coalesce(lv[1],1500)+1500)/2;
  s[4]:=(coalesce(lv[5],1500)+1500)/2; s[5]:=(coalesce(lv[4],1500)+1500)/2;
  select * into a from period_v1(s[1],350,0.06,array[s[2]],array[350::float8],array[true]);
  select * into b from period_v1(s[2],350,0.06,array[s[1]],array[350::float8],array[false]);
  s[3]:=(coalesce(lv[1],a.new_r)+1500)/2;
  select * into c from period_v1(a.new_r,idle_rd_v1(a.new_rd,a.new_vol,0),a.new_vol,array[s[3]],array[350::float8],array[true]);
  select * into d from period_v1(s[3],350,0.06,array[a.new_r],array[idle_rd_v1(a.new_rd,a.new_vol,0)],array[false]);
  select * into e from period_v1(s[4],350,0.06,array[s[5]],array[350::float8],array[true]);
  select * into f from period_v1(s[5],350,0.06,array[s[4]],array[350::float8],array[false]);
  if pass<=4 then lv:=array[c.new_r,b.new_r,d.new_r,e.new_r,f.new_r,null]; end if;
 end loop;
 s[6]:=(lv[1]+1500)/2;
 last:=(monday-date '2026-01-12')/7-1;
 select * into g from period_v1(c.new_r,idle_rd_v1(c.new_rd,c.new_vol,last),c.new_vol,array[s[6]],array[350::float8],array[false]);
 select * into x from period_v1(s[6],350,0.06,array[c.new_r],array[idle_rd_v1(c.new_rd,c.new_vol,last)],array[true]);
 fin:=array[g.new_r,b.new_r,d.new_r,e.new_r,f.new_r,x.new_r];
 perform pg_temp.check_ok(refresh_ratings_v2()=8,'nombre de places');
 for i in 1..6 loop
  perform pg_temp.check_ok(abs((select rating from ratings_v2 where player=pg_temp.pid(i) and pool='singles' order by period_start desc limit 1)-fin[i])<1e-6,'cote du joueur '||i);
  perform pg_temp.check_ok((select level from rating_levels_v2 where player=pg_temp.pid(i)) is not distinct from lv[i]
    or abs((select level from rating_levels_v2 where player=pg_temp.pid(i))-lv[i])<1e-6,'niveau du joueur '||i);
 end loop;
end $$;
select pg_temp.check_ok((select before_week=date_trunc('week',now() at time zone 'America/Toronto')::date and seats=6 from rating_calibration_v2),'calibration sans la semaine en cours');
create temporary table first_run as select * from ratings_v2;
create temporary table first_cal as select computed_at from rating_calibration_v2;
select pg_temp.check_ok(refresh_ratings_v2()=8,'seconde actualisation');
select pg_temp.check_ok(not exists((table ratings_v2 except table first_run) union all (table first_run except table ratings_v2)),'relecture identique');
select pg_temp.check_ok((select computed_at from rating_calibration_v2)=(select computed_at from first_cal),'calibration non refaite dans la semaine');
-- La province ne compte pas : mêmes cotes si tous les numéros changent de province.
update bcr_actif.registre set cle_interne=replace(cle_interne,'member|QC','member|BC') where cle_interne like 'member|QC6800%';
delete from rating_calibration_v2;
select refresh_ratings_v2();
select pg_temp.check_ok(not exists(select from ratings_v2 r join first_run f using(player,pool,period_start) where abs(r.rating-f.rating)>1e-9),'province sans effet');
select pg_temp.check_ok(not has_function_privilege(r,'bcr_stats.rate_weeks_v2(date)','execute') and not has_function_privilege(r,'bcr_stats.refresh_ratings_v2()','execute')
  and not has_table_privilege(r,'bcr_stats.rating_levels_v2','select') and not has_table_privilege(r,'bcr_stats.rating_calibration_v2','select'),'privé pour '||r)
 from unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok((select bool_and(relrowsecurity) from pg_class where oid in ('rating_levels_v2'::regclass,'rating_calibration_v2'::regclass)),'RLS');
rollback;
