-- Après 74, sur une base jetable remplie par db/replay/matchs_fictifs.sql. Annulée.
-- Vérifie : reprise partielle = calcul complet, aucune écriture inutile, erreurs refusées.
-- Ancienne et nouvelle actualisation comparées : db/replay/comparer_74.sh.
begin;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.sig() returns text language plpgsql as $$
declare t text; n numeric; r text:='';
begin
 foreach t in array array['seats_v1','ratings_v2','rating_weeks_v2','ranking_players_v1','ranking_pairs_v1','rankings_v1','divisions_v1'] loop
  execute format('select count(*)*1000+coalesce(sum(hashtextextended(x::text,0)),0) from bcr_stats.%I x',t) into n; r:=r||t||n||' ';
 end loop;
 return r;
end $$;
-- Place physique des lignes : change dès qu'une ligne est réécrite.
create function pg_temp.places() returns table(t text,n bigint,s numeric) language plpgsql as $$
begin
 foreach t in array array['seats_v1','ratings_v2','rating_weeks_v2','ranking_players_v1','ranking_pairs_v1','rankings_v1','divisions_v1'] loop
  execute format('select count(*),sum(hashtextextended(x.ctid::text,0)) from bcr_stats.%I x',t) into n,s; return next;
 end loop;
end $$;
select pg_temp.check_ok(bcr_stats.refresh_v1()>1000,'jeu fictif présent');
create temporary table p0 as select * from pg_temp.places();
create temporary table s0 as select pg_temp.sig() s;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(not exists(table p0 except select * from pg_temp.places()),'rien de nouveau : aucune ligne réécrite');
select pg_temp.check_ok(s=pg_temp.sig(),'rien de nouveau : même résultat') from s0;

-- Un ajout au milieu, une correction de score, un retrait. Reprise partielle, puis tout refaire : même résultat.
create temporary table r0 as select ctid c,* from bcr_stats.ratings_v2;
select count(public.gen('t74',40,k,160)) from generate_series(1,6) k;
select public.observe();
update bcr_actif.observations set detail=jsonb_set(detail,'{score}','[[21,1],[21,2]]')
 where (tid,j,ref) in (select tournoi,jour,ref from bcr_actif.resultats where jour>=(select min(week)+280 from bcr_stats.rating_weeks_v2) order by jour,ref limit 1);
select bcr_stats.refresh_v1();
create temporary table s1 as select pg_temp.sig() s;
select pg_temp.check_ok(s0.s<>s1.s,'le changement compte') from s0,s1;
select pg_temp.check_ok(not exists(select from r0 where period_start<(select min(week)+260 from bcr_stats.rating_weeks_v2)
  and not exists(select from bcr_stats.ratings_v2 v where v.ctid=r0.c and (v.player,v.pool,v.period_start,v.rating)=(r0.player,r0.pool,r0.period_start,r0.rating))),
 'les semaines d''avant le changement ne sont pas réécrites');
truncate bcr_stats.rating_weeks_v2; delete from bcr_stats.seats_v1; delete from bcr_stats.ratings_v2; delete from bcr_stats.rankings_v1;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(s=pg_temp.sig(),'reprise partielle identique au calcul complet') from s1;

-- Des cotes effacées à la main sont refaites.
delete from bcr_stats.ratings_v2 where hashtext(player)%3=0;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(s=pg_temp.sig(),'cotes effacées refaites') from s1;

-- Ancienne cote v1 : à part, complète, sans réécriture inutile.
select pg_temp.check_ok(bcr_stats.refresh_ratings_v1()=(select count(*) from bcr_stats.seats_v1),'cote v1 complète');
create temporary table v1 as select ctid c from bcr_stats.ratings_v1;
select bcr_stats.refresh_ratings_v1();
select pg_temp.check_ok(not exists(select c from v1 except select ctid from bcr_stats.ratings_v1),'cote v1 non réécrite');

-- sync_rows_v1 : table sans clé refusée, ajout, retrait, changement et valeur vide.
do $$ begin
 perform bcr_stats.sync_rows_v1('pg_temp.p0','pg_temp.p0'); raise exception 'Échec table sans clé';
exception when object_not_in_prerequisite_state then null; end $$;
create temporary table t(a int,b text,c float8,primary key(a,b)); create temporary table n(like t);
insert into t values(1,'x',null),(2,'y',0.1),(3,'z',5); insert into n values(1,'x',null),(2,'y',0.2),(4,'w',null);
select pg_temp.check_ok(bcr_stats.sync_rows_v1('t','n')=4,'un changement, un retrait et un ajout : quatre écritures');
select pg_temp.check_ok(not exists((table t except table n) union all (table n except table t)),'contenu aligné');
select pg_temp.check_ok(bcr_stats.sync_rows_v1('t','n')=0,'second passage sans écriture');
delete from n; select pg_temp.check_ok(bcr_stats.sync_rows_v1('t','n','a<4')=2 and exists(select from t where a=4),'limite respectée');

-- Fermé aux clients, tâche de nuit présente une seule fois.
select pg_temp.check_ok(not exists(select from pg_proc p cross join (values('anon'),('authenticated'),('service_role')) r(r)
 where p.pronamespace='bcr_stats'::regnamespace and p.proname in ('sync_rows_v1','refresh_ratings_v1','rate_weeks_v2','refresh_seats_v1','refresh_core_v1','refresh_ratings_v2')
  and has_function_privilege(r.r,p.oid,'execute')),'fonctions privées');
select pg_temp.check_ok(not has_table_privilege('anon','bcr_stats.rating_weeks_v2','select') and not has_table_privilege('authenticated','bcr_stats.rating_weeks_v2','select'),'empreintes privées');
select pg_temp.check_ok((select count(*)=1 from cron.job where command='select bcr_stats.refresh_ratings_v1();'),'tâche de nuit');
select 'bcr_light_refresh_74 = OK' resultat;
rollback;
