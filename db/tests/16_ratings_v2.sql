-- État d'avant 68 : départ à 1500 pour tous. Après 68, utiliser la suite 68.
-- En entier, sur staging vide seulement, après 16. Ni compte, ni joueur, ni décision persistants.
begin;
set local statement_timeout='30s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from bcr_app.users) or exists(select from bcr_actif.reception)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from bcr_app.rating_events) or exists(select from bcr_app.discipline_labels)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-16-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p16-'||i)::uuid $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('t16-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;

-- 1. Règle des tournois reconnus, sans base.
select pg_temp.check_ok(bcr_app.rating_body_rule('Canadian Championships','Badminton Canada')='canada','Badminton Canada');
select pg_temp.check_ok(bcr_app.rating_body_rule('Circuit Élite','Badminton Québec')='quebec','Badminton Québec accentué');
select pg_temp.check_ok(bcr_app.rating_body_rule('Circuit','BADMINTON QUEBEC')='quebec','Badminton Québec majuscules');
select pg_temp.check_ok(bcr_app.rating_body_rule('Tournoi Élite ABC Sherbrooke','Club Sherbrooke')='quebec','ABC dans le titre');
select pg_temp.check_ok(bcr_app.rating_body_rule('Championnat universitaire','RSEQ')='rseq','RSEQ organisateur');
select pg_temp.check_ok(bcr_app.rating_body_rule('Championnat RSEQ','Université Laval')='rseq','RSEQ dans le titre');
select pg_temp.check_ok(bcr_app.rating_body_rule('Open du Club X','Club X') is null,'club seul exclu');
select pg_temp.check_ok(bcr_app.rating_body_rule('ABCD Open','Club ABCD') is null,'mot ABC partiel exclu');
select pg_temp.check_ok(bcr_app.rating_body_rule(null,null) is null,'vide exclu');
select pg_temp.check_ok(bcr_stats.provisional_v2(14) and not bcr_stats.provisional_v2(15),'seuil de 15 matchs');
select pg_temp.check_ok((select included and decided_by='ranking_history' from bcr_app.rating_event_v2(md5('absent')::uuid,true))
  and (select not included and decided_by is null from bcr_app.rating_event_v2(md5('absent')::uuid,false)),'historique reconnu, inconnu exclu');

-- 2. Jeu de données : cinq tournois dont un non reconnu, huit fiches dont deux homonymes.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr16-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band) select id,'fr','adult' from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete');
set local search_path=pg_catalog,bcr_actif;
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,organizer,date_raw,starts_on,ends_on) values
 (-1,pg_temp.ev(1),'Circuit Élite','Badminton Québec','test','2025-01-01','2025-03-31'),
 (-1,pg_temp.ev(2),'Tournoi Élite ABC Sherbrooke','Club Sherbrooke','test','2025-01-01','2025-03-31'),
 (-1,pg_temp.ev(3),'Open du Club X','Club X','test','2025-01-01','2025-03-31'),
 (-1,pg_temp.ev(4),'Championnat RSEQ universitaire','Université Laval','test','2025-01-01','2025-03-31'),
 (-1,pg_temp.ev(5),'Canadian Championships','Badminton Canada','test','2025-01-01','2025-03-31');
insert into registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),case when i<=2 then 'Same Name' else 'Joueur '||i end,'member|QC600'||i
  from generate_series(1,8) i;
create function pg_temp.send(k int, e int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',pg_temp.ev(e),d,'ts-'||k,code,
  (select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
create function pg_temp.observe() returns void language sql as $$
 insert into bcr_actif.observations(tid,j,ref,version,detail,etat)
 select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,'gagnant',vainqueur,'special',false,
  'membres',(select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
    from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join bcr_actif.registre on id=id_bcr)),'intégré'
 from bcr_actif.resultats r
 where not exists(select from bcr_actif.observations o where (o.tid,o.j,o.ref)=(r.tournoi,r.jour,r.ref))
$$;
-- Semaine du 6 janvier : simple, double, mixte, un simple dans un tournoi non reconnu, un libellé à classer.
-- Semaine du 13 janvier : double ABC aux cotes déjà différentes, simple RSEQ, mixte Badminton Canada.
do $$ begin
 if pg_temp.send(1,1,'2025-01-06','SMA',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,1,'2025-01-07','DMA',array[1,3,2,4],'[[21,15],[21,17]]')<>'intégré'
 or pg_temp.send(3,1,'2025-01-08','MXB',array[5,6,7,8],'[[15,11],[15,13]]')<>'intégré'
 or pg_temp.send(4,3,'2025-01-08','SMA',array[3,4],'[[21,12],[21,13]]')<>'intégré'
 or pg_temp.send(5,1,'2025-01-09','Tableau principal',array[7,8],'[[21,19],[22,20]]')<>'intégré'
 or pg_temp.send(6,2,'2025-01-14','DMA',array[1,2,3,4],'[[18,21],[19,21]]')<>'intégré'
 or pg_temp.send(7,4,'2025-01-15','SMA',array[5,1],'[[21,19],[21,17]]')<>'intégré'
 or pg_temp.send(8,5,'2025-01-16','XD',array[1,6,5,8],'[[21,16],[16,21],[21,18]]')<>'intégré'
 then raise exception 'Fixtures refusées'; end if;
end $$;
set constraints all immediate;
select pg_temp.observe();
set local search_path=pg_catalog,bcr_stats,bcr_actif;

-- 3. Calcul : la v1 garde tout, la v2 retient seulement les tournois reconnus et les disciplines classées.
do $$
declare r record; a record; b record; c record; d record; opp float8; dev float8; digest jsonb;
begin
 if refresh_v1()<>8 then raise exception 'Échec nombre de matchs'; end if;
 if (select sum(played) from ratings_v1)<>(select count(*) from seats_v1) or (select count(*) from seats_v1)<>24
 then raise exception 'Échec couverture v1'; end if;
 if (select sum(played) from ratings_v2)<>20 then raise exception 'Échec couverture v2 (non reconnu et à classer exclus)'; end if;
 if exists(select from ratings_v2 where player in (pg_temp.pid(7),pg_temp.pid(8)) and pool='singles')
   or exists(select from ratings_v2 where player in (pg_temp.pid(3),pg_temp.pid(4)) and pool='singles')
 then raise exception 'Échec exclusions v2'; end if;
 -- Non-régression : même formule en simple, donc mêmes valeurs que la v1 pour les joueurs non touchés.
 if exists(
   (select player,period_start,rating,rd,sigma,played,total from ratings_v1 where pool='singles'
      and player in (pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(5)))
   except
   (select player,period_start,rating,rd,sigma,played,total from ratings_v2 where pool='singles'))
 then raise exception 'Échec non-régression du simple'; end if;
 -- Mixte séparé en v2, compté avec le double en v1.
 if not exists(select from ratings_v2 where player=pg_temp.pid(5) and pool='mixed' and total=2)
   or exists(select from ratings_v2 where player=pg_temp.pid(5) and pool='doubles')
   or not exists(select from ratings_v1 where player=pg_temp.pid(5) and pool='doubles' and total=2)
   or (select count(*) from ratings_v2 where pool='mixed' and period_start='2025-01-06')<>4
 then raise exception 'Échec mixte séparé'; end if;
 -- Première semaine, quatre nouveaux joueurs : rival équivalent 1500, incertitude sqrt(3)·350/2.
 select * into r from period_v1(1500,350,0.06,array[1500],array[350*sqrt(3)/2],array[true]);
 if abs((select rating from ratings_v2 where player=pg_temp.pid(1) and pool='doubles' and period_start='2025-01-06')-r.new_r)>1e-7
 then raise exception 'Échec moyenne d''équipe, semaine 1'; end if;
 -- Deuxième semaine : cotes différentes. Rival de 1 = r1 + (r3+r4)/2 - (r1+r2)/2.
 select * into a from ratings_v2 where player=pg_temp.pid(1) and pool='doubles' and period_start='2025-01-06';
 select * into b from ratings_v2 where player=pg_temp.pid(2) and pool='doubles' and period_start='2025-01-06';
 select * into c from ratings_v2 where player=pg_temp.pid(3) and pool='doubles' and period_start='2025-01-06';
 select * into d from ratings_v2 where player=pg_temp.pid(4) and pool='doubles' and period_start='2025-01-06';
 if a.rating=b.rating then raise exception 'Échec jeu de données'; end if;
 opp:=a.rating+(c.rating+d.rating)/2-(a.rating+b.rating)/2;
 dev:=sqrt(idle_rd_v1(b.rd,b.sigma,0)^2+idle_rd_v1(c.rd,c.sigma,0)^2+idle_rd_v1(d.rd,d.sigma,0)^2)/2;
 select * into r from period_v1(a.rating,idle_rd_v1(a.rd,a.sigma,0),a.sigma,array[opp],array[dev],array[false]);
 if abs((select rating from ratings_v2 where player=pg_temp.pid(1) and pool='doubles' and period_start='2025-01-13')-r.new_r)>1e-7
   or abs((select rd from ratings_v2 where player=pg_temp.pid(1) and pool='doubles' and period_start='2025-01-13')-r.new_rd)>1e-7
 then raise exception 'Échec moyenne d''équipe, semaine 2'; end if;
 if abs((select rating from ratings_v1 where player=pg_temp.pid(1) and pool='doubles' and period_start='2025-01-13')-r.new_r)<1e-6
 then raise exception 'Échec : la v1 devrait différer de la v2 en double'; end if;
 -- Relecture identique.
 select jsonb_agg(t order by player,pool,period_start) into digest from ratings_v2 t;
 perform refresh_v1();
 if digest is distinct from (select jsonb_agg(t order by player,pool,period_start) from ratings_v2 t)
 then raise exception 'Échec relecture instable'; end if;
end $$;

-- 4. Statut provisoire : 15 simples de plus pour la fiche 1 (17 au total), sur des jours distincts.
set constraints all deferred;
select pg_temp.send(100+i,1,('2025-02-03'::date+i),'SMA',array[1,2],'[[21,10],[21,12]]') from generate_series(0,14) i;
set constraints all immediate;
select pg_temp.observe();
select pg_temp.check_ok(bcr_stats.refresh_v1()=23,'nouveaux matchs');
select pg_temp.check_ok((select provisional from bcr_app.ratings where id_bcr=pg_temp.pid(1) and pool='singles')=false
  and (select provisional from bcr_app.ratings where id_bcr=pg_temp.pid(1) and pool='mixed')
  and (select version from bcr_app.ratings where id_bcr=pg_temp.pid(1) and pool='singles')='bcr-glicko2-v2'
  and (select count(distinct version) from bcr_app.rating_history)=1,'vues publiées en v2 avec statut provisoire');
reset search_path;

-- 5. Lectures client.
set local role authenticated;
select pg_temp.login(2);
select set_config('bcr.r',public.bcr_ratings_v2(pg_temp.pid(1),'singles')::text,true);
select pg_temp.check_ok(current_setting('bcr.r')::jsonb @> '{"version":"bcr-glicko2-v2","pool":"singles","provisional_below":15}'
  and current_setting('bcr.r')::jsonb @> '{"current":{"matches":17,"provisional":false}}','cote actuelle confirmée');
select pg_temp.check_ok(current_setting('bcr.r')::jsonb->'items' @> '[{"provisional":true}]'
  and current_setting('bcr.r')::jsonb->'items' @> '[{"provisional":false}]','historique avec passage du provisoire');
select pg_temp.check_ok(public.bcr_ratings_v2(pg_temp.pid(5),'mixed') @> '{"current":{"matches":2,"provisional":true}}','mixte provisoire');
select pg_temp.check_ok(public.bcr_ratings_v2(pg_temp.pid(3),'singles') @> '{"current":null,"items":[]}','aucune cote avant un match reconnu');
select pg_temp.check_ok(public.bcr_ratings_v2(pg_temp.pid(1),'singles',2,0)->>'next_offset'='2','pagination');
select pg_temp.check_ok(public.bcr_ratings_v1(pg_temp.pid(5),'doubles') @> '{"version":"bcr-glicko2-v1"}','v1 toujours lisible');
do $$ begin
  perform public.bcr_ratings_v2(pg_temp.pid(1),'team');
  raise exception 'Échec discipline invalide acceptée';
exception when sqlstate '22023' then null; end $$;
select pg_temp.check_ok(public.bcr_profile_timeline_v1(pg_temp.pid(5))->'items' @> '[{"type":"rating","pool":"mixed","provisional":true}]','chronologie v2');
select pg_temp.check_ok(public.bcr_profile_v1(pg_temp.pid(5))->'ratings' @> '[{"pool":"mixed","version":"bcr-glicko2-v2","matches":2}]','fiche publique en v2');

-- 6. Administration des tournois reconnus.
select pg_temp.check_ok(public.bcr_admin_rating_events_v1()->>'code'='role_denied','liste réservée');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'include','quebec')->>'code'='role_denied','décision réservée');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_rating_events_v1()->'items' @> jsonb_build_array(jsonb_build_object(
  'event',pg_temp.ev(3),'title','Open du Club X','organizer','Club X','status','pending','matches',1))
  and jsonb_array_length(public.bcr_admin_rating_events_v1()->'items')=1,'un tournoi en attente');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_rating_events_v1('included')->'items')=4
  and public.bcr_admin_rating_events_v1('included')->'items' @> jsonb_build_array(jsonb_build_object(
    'event',pg_temp.ev(4),'body','rseq','decided_by','rule')),'tournois reconnus par la règle');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'include')->>'code'='invalid_input','organisme obligatoire');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'exclude','quebec')->>'code'='invalid_input','organisme sans objet');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'merge')->>'code'='invalid_input','action inconnue');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(md5('nulle part')::uuid,'include','canada')->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'include','quebec','Étape ABC vérifiée')
  @> '{"ok":true,"applies_at_next_refresh":true}','inclusion manuelle');
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(5),'exclude',null,'Test')->>'ok'='true','exclusion manuelle');
select pg_temp.check_ok(public.bcr_admin_rating_events_v1('excluded')->'items' @> jsonb_build_array(jsonb_build_object(
  'event',pg_temp.ev(5),'status','excluded','decided_by','admin')),'exclusion listée');
reset role;
select pg_temp.check_ok(bcr_stats.refresh_v1()=23,'actualisation');
select pg_temp.check_ok((select sum(played) from bcr_stats.ratings_v2)=20+30+2-4
  and exists(select from bcr_stats.ratings_v2 where player=pg_temp.pid(3) and pool='singles')
  and not exists(select from bcr_stats.ratings_v2 where player=pg_temp.pid(5) and pool='mixed' and total=2),'décisions appliquées');
set local role authenticated;
select pg_temp.check_ok(public.bcr_admin_set_rating_event_v1(pg_temp.ev(5),'reset')->>'ok'='true'
  and public.bcr_admin_set_rating_event_v1(pg_temp.ev(3),'reset')->>'ok'='true','retour à la règle');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.rating_events),'décisions retirées');

-- 7. Correction tardive et reconstruction vide.
set local search_path=pg_catalog,bcr_stats,bcr_actif;
do $$
declare before float8;
begin
 perform refresh_v1();
 select rating into strict before from ratings_v2 where player=pg_temp.pid(1) and pool='singles' and period_start='2025-01-13';
 update observations set etat='à vérifier' where ref='ts-1';
 perform refresh_v1();
 if not exists(select from ratings_v2 where player=pg_temp.pid(1) and pool='singles' and period_start='2025-01-13'
    and total=1 and rating<>before) then raise exception 'Échec correction historique'; end if;
 update observations set etat='à vérifier';
 perform refresh_v1();
 if exists(select from ratings_v2) or exists(select from ratings_v1) then raise exception 'Échec lignes résiduelles'; end if;
end $$;
reset search_path;

-- 8. Privilèges.
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_ratings_v2(text,text,integer,integer,timestamp with time zone)','execute')
  and not has_function_privilege('anon','public.bcr_admin_rating_events_v1(text,integer,integer)','execute')
  and not has_function_privilege('anon','public.bcr_admin_set_rating_event_v1(uuid,text,text,text)','execute'),'fermé aux invités');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_stats.ratings_v2','select')
  and not has_table_privilege('authenticated','bcr_app.rating_events','select')
  and not has_table_privilege('anon','bcr_app.rating_history','select')
  and not has_function_privilege('authenticated','bcr_app.rating_event_v2(uuid,boolean)','execute')
  and not has_function_privilege('authenticated','bcr_stats.refresh_ratings_v2()','execute'),'tables et fonctions internes privées');
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='bcr_stats.ratings_v2'::regclass)
  and (select relrowsecurity from pg_class where oid='bcr_app.rating_events'::regclass),'RLS');
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace
   and proname in ('bcr_ratings_v2','bcr_admin_rating_events_v1','bcr_admin_set_rating_event_v1','bcr_profile_timeline_v1')
   and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))),'fonctions sécurisées');
select 'OK' as bcr_ratings_16;
rollback;
