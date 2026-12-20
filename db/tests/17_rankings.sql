-- En entier, sur staging vide seulement, après 17. Ni compte, ni joueur, ni décision persistants.
-- Les dates sont relatives au jour de Montréal pour vérifier l'inactivité et la variation hebdomadaire.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from bcr_app.users) or exists(select from bcr_actif.reception)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from bcr_app.rating_events) or exists(select from bcr_app.discipline_labels)
    or exists(select from bcr_app.ranking_genders)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-17-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p17-'||i)::uuid $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('t17-'||i)::uuid $$;
create function pg_temp.today() returns date language sql stable as $$ select (statement_timestamp() at time zone 'America/Montreal')::date $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;

-- 1. Règles pures.
select pg_temp.check_ok(bcr_stats.ranking_board_v1('singles','men')='MS' and bcr_stats.ranking_board_v1('singles','women')='WS'
  and bcr_stats.ranking_board_v1('doubles','men')='MD' and bcr_stats.ranking_board_v1('doubles','women')='WD'
  and bcr_stats.ranking_board_v1('mixed',null)='XD' and bcr_stats.ranking_board_v1('singles',null) is null,'listes');
select pg_temp.check_ok(bcr_stats.ranking_active_v1('2025-12-15','2026-12-15')
  and bcr_stats.ranking_active_v1('2025-12-09','2026-12-15')
  and not bcr_stats.ranking_active_v1('2025-12-08','2026-12-15'),'limite de 12 mois (semaine entière)');

-- 2. Comptes : 1 administrateur, 2 titulaire majeur de la fiche 1, 3 titulaire mineur de la fiche 4.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr17-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select pg_temp.u(i),'fr',case when i=3 then 'minor' else 'adult' end from generate_series(1,3) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),(pg_temp.u(3),'athlete');

-- 3. Tournois, fiches et classement ABC.
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.runs(id,src,url,version_id) overriding system value values(-2,'qc','fixture',-2);
insert into bcr_sync.tournaments(batch,tid,title,organizer,date_raw,starts_on,ends_on) values
 (-1,pg_temp.ev(1),'Circuit Élite','Badminton Québec','test',pg_temp.today()-520,pg_temp.today()),
 (-1,pg_temp.ev(2),'Open du Club X','Club X','test',pg_temp.today()-520,pg_temp.today()),
 (-1,pg_temp.ev(3),'Championnat RSEQ','Université Laval','test',pg_temp.today()-520,pg_temp.today());
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur '||i,'member|QC'||(6000+i) from generate_series(1,10) i;
insert into bcr_sync.abc(batch,member_no,full_name,class_label) values
 (-2,'QC6002','Joueur 2','A mas'),(-2,'QC6004','Joueur 4','A fem'),
 (-2,'QC6006','Joueur 6','B mas'),(-2,'QC6008','Joueur 8','B fem');
insert into bcr_app.player_claims(user_id,id_bcr,status) values
 (pg_temp.u(2),pg_temp.pid(1),'linked'),(pg_temp.u(3),pg_temp.pid(4),'linked');
insert into bcr_app.profile_details(id_bcr,author_id,fields) values
 (pg_temp.pid(1),pg_temp.u(2),'{"province":"ON","city":"Ottawa"}'),
 (pg_temp.pid(4),pg_temp.u(3),'{"province":"BC","city":"Victoria"}');

set local search_path=pg_catalog,bcr_actif;
create function pg_temp.send(k int, e int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-k,'Tournamentsoftware',pg_temp.ev(e),d,'ts-'||k,code,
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
-- Simple messieurs 1>2 et 2>3 (16 chacun), simple dames 4>5 et 4>6, simple ouvert 8>7 dont le 15e cette
-- semaine, simple U17 RSEQ 3>1, mixte 1+4>2+5, double dames 4+6>5+8, simple ancien 9>10 (inactifs),
-- un simple dans un tournoi non reconnu (aucune cote, mais indice de sexe), un mixte isolé (provisoire).
set constraints all deferred;
do $$
declare d date:=pg_temp.today(); s text; n int:=0;
begin
 for i in 0..15 loop
  n:=n+1; s:=pg_temp.send(n,1,d-200+i,'SMA',array[1,2],'[[21,10],[21,12]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,d-200+i,'SMA',array[2,3],'[[21,15],[21,13]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
 end loop;
 for i in 0..14 loop
  n:=n+1; s:=pg_temp.send(n,1,d-180+i,'SDA',array[4,5],'[[21,11],[21,9]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,d-160+i,'SDA',array[4,6],'[[21,17],[21,19]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,case when i=14 then d else d-150+i end,'Simple A',array[8,7],'[[21,18],[21,18]]');
  if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,d-120+i,'XD',array[1,4,2,5],'[[21,19],[21,19]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,d-100+i,'DD',array[4,6,5,8],'[[21,14],[21,16]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
  n:=n+1; s:=pg_temp.send(n,1,d-500+i,'SMA',array[9,10],'[[21,14],[21,16]]'); if s<>'intégré' then raise exception 'Fixture % %',n,s; end if;
 end loop;
 n:=n+1; s:=pg_temp.send(n,3,d-10,'SM U17',array[3,1],'[[21,19],[21,19]]'); if s<>'intégré' then raise exception 'Fixture U17 %',s; end if;
 n:=n+1; s:=pg_temp.send(n,2,d-50,'SMA',array[3,2],'[[21,10],[21,10]]'); if s<>'intégré' then raise exception 'Fixture club %',s; end if;
 n:=n+1; s:=pg_temp.send(n,1,d-30,'XD',array[3,6,7,10],'[[21,10],[21,10]]'); if s<>'intégré' then raise exception 'Fixture mixte %',s; end if;
end $$;
set constraints all immediate;
select pg_temp.observe();
reset search_path;

-- 4. Actualisation.
select pg_temp.check_ok(bcr_stats.refresh_v1()=125,'nombre de matchs');
select pg_temp.check_ok((select as_of=pg_temp.today() and compared_to=date_trunc('week',pg_temp.today()::timestamp)::date-1
  from bcr_stats.rankings_state_v1),'dates de référence');

-- Indices par fiche.
select pg_temp.check_ok((select gender='men' and gender_state='rule' and province is null
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(3)),'fiche 3 : messieurs, sans province');
select pg_temp.check_ok((select gender='men' and province='ON' and province_source='declared'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(1)),'fiche 1 : province déclarée (majeur)');
select pg_temp.check_ok((select gender='men' and abc_gender='men' and province='QC' and province_source='abc'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(2)),'fiche 2 : ABC, Québec');
select pg_temp.check_ok((select gender='women' and province='QC' and province_source='abc'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(4)),'fiche 4 : déclaration du mineur ignorée');
select pg_temp.check_ok((select gender is null and gender_state='conflict' and women_draws=30 and abc_gender='men'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(6)),'fiche 6 : conflit');
select pg_temp.check_ok((select gender is null and gender_state='unknown'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(7)),'fiche 7 : inconnu');
select pg_temp.check_ok((select gender='women' and gender_state='rule'
   from bcr_stats.ranking_players_v1 where player=pg_temp.pid(8)),'fiche 8 : tableaux dames et classe ABC');

-- Contenu des listes.
create function pg_temp.board(b text,sc text default 'canada',a text default '',g text default '') returns text[]
language sql stable as $$
 select coalesce(array_agg(player order by rank),'{}') from bcr_stats.rankings_v1 where (board,scope,area,age)=(b,sc,a,g)
$$;
select pg_temp.check_ok(pg_temp.board('MS')=array[pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3)],'simple messieurs : ordre, inactifs exclus');
select pg_temp.check_ok((select array_agg(x order by x) from unnest(pg_temp.board('WS')) x)
  =(select array_agg(x order by x) from unnest(array[pg_temp.pid(4),pg_temp.pid(5),pg_temp.pid(8)]) x),'simple dames : conflit exclu');
select pg_temp.check_ok(not (pg_temp.pid(6)=any(pg_temp.board('WS'))) and not (pg_temp.pid(7)=any(pg_temp.board('MS'))),'sexe requis');
select pg_temp.check_ok(cardinality(pg_temp.board('XD'))=4 and cardinality(pg_temp.board('WD'))=3
  and not (pg_temp.pid(6)=any(pg_temp.board('WD'))) and pg_temp.board('MD')='{}','mixte sans sexe, double dames');
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1 where player in (pg_temp.pid(9),pg_temp.pid(10))),'inactifs exclus partout');
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1 where matches<15),'provisoires exclus');
select pg_temp.check_ok((select matches from bcr_stats.rankings_v1 where board='MS' and scope='canada' and age='' and player=pg_temp.pid(2))=32,
  'tournoi non reconnu sans effet');
select pg_temp.check_ok(pg_temp.board('MS','province','QC')=array[pg_temp.pid(2)]
  and pg_temp.board('MS','province','ON')=array[pg_temp.pid(1)]
  and pg_temp.board('WS','province','BC')='{}'
  and not exists(select from bcr_stats.rankings_v1 where scope not in ('canada','province')),'province, aucune ville');
select pg_temp.check_ok(pg_temp.board('MS','canada','','U17')=array[pg_temp.pid(1),pg_temp.pid(3)]
  and pg_temp.board('MS','province','ON','U17')=array[pg_temp.pid(1)]
  and pg_temp.board('XD','canada','','U17')=array[pg_temp.pid(1)],'catégorie d''âge');
-- Général BCR : moyenne des cotes classées, par sexe ; le conflit (fiche 6) reste exclu.
create function pg_temp.sorted(x text[]) returns text[] language sql immutable as $$ select array_agg(v order by v) from unnest(x) v $$;
select pg_temp.check_ok(pg_temp.sorted(pg_temp.board('OM'))=pg_temp.sorted(array[pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3)])
  and pg_temp.sorted(pg_temp.board('OW'))=pg_temp.sorted(array[pg_temp.pid(4),pg_temp.pid(5),pg_temp.pid(8)]),'général par sexe');
select pg_temp.check_ok((select abs(o.rating-(m.rating+x.rating)/2)<1e-9 and o.matches=m.matches+x.matches
  from bcr_stats.rankings_v1 o
  join bcr_stats.rankings_v1 m on (m.board,m.scope,m.age,m.player)=('MS','canada','',o.player)
  join bcr_stats.rankings_v1 x on (x.board,x.scope,x.age,x.player)=('XD','canada','',o.player)
  where (o.board,o.scope,o.age,o.player)=('OM','canada','',pg_temp.pid(1))),'général = moyenne simple et mixte');
select pg_temp.check_ok((select o.rating=m.rating from bcr_stats.rankings_v1 o
  join bcr_stats.rankings_v1 m on (m.board,m.scope,m.age,m.player)=('MS','canada','',o.player)
  where (o.board,o.scope,o.age,o.player)=('OM','canada','',pg_temp.pid(3))),'général avec une seule discipline');
select pg_temp.check_ok((select count(*) from bcr_stats.rankings_v1 where board='OW' and scope='canada' and age='' and player=pg_temp.pid(4))=1
  and (select matches from bcr_stats.rankings_v1 where board='OW' and scope='canada' and age='' and player=pg_temp.pid(4))=30+15+15,'général : trois disciplines');
-- Variation : la fiche 8 atteint 15 matchs cette semaine, donc nouvelle ; les autres comparées au dimanche.
select pg_temp.check_ok((select previous_rank is null from bcr_stats.rankings_v1
  where board='WS' and scope='canada' and age='' and player=pg_temp.pid(8)),'nouvelle entrée');
select pg_temp.check_ok(not exists(
  select from bcr_stats.rankings_v1 r
  left join bcr_stats.rankings_at_v1((select compared_to from bcr_stats.rankings_state_v1)) p using(board,scope,area,age,player)
  where r.previous_rank is distinct from p.rank),'rang précédent');
select pg_temp.check_ok((select count(*) from bcr_stats.rankings_v1 where previous_rank is not null)>0,'comparaison effective');
-- Un an plus tard sans match : tout le monde devient inactif.
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_at_v1(pg_temp.today()+400)),'inactivité future');
-- Relecture identique.
select set_config('bcr.digest',(select jsonb_agg(r order by board,scope,area,age,rank) from bcr_stats.rankings_v1 r)::text,true);
select pg_temp.check_ok(bcr_stats.refresh_v1()=125
  and current_setting('bcr.digest')=(select jsonb_agg(r order by board,scope,area,age,rank) from bcr_stats.rankings_v1 r)::text,'relecture stable');

-- 5. Lectures publiques (invité).
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select set_config('bcr.r',public.bcr_rankings_v1('MS')::text,true);
select pg_temp.check_ok(current_setting('bcr.r')::jsonb @> jsonb_build_object('ok',true,'board','MS','scope','canada','total',3,
  'version','bcr-glicko2-v2','rules',jsonb_build_object('min_matches',15,'inactive_after_months',12))
  and current_setting('bcr.r')::jsonb->'items'->0 @> jsonb_build_object('rank',1,'id_bcr',pg_temp.pid(1),'name','Joueur 1',
    'province','ON','matches',17)
  and current_setting('bcr.r')::jsonb->'items'->0 ? 'movement'
  and current_setting('bcr.r')::jsonb->>'next_offset' is null,'classement invité');
select set_config('bcr.p',public.bcr_rankings_v1('MS','canada',null,null,2,0)::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.p')::jsonb->'items')=2
  and current_setting('bcr.p')::jsonb->>'next_offset'='2'
  and public.bcr_rankings_v1('MS','canada',null,null,2,2,(current_setting('bcr.p')::jsonb->>'snapshot')::timestamptz)->'items'
     @> jsonb_build_array(jsonb_build_object('rank',3,'id_bcr',pg_temp.pid(3))),'pagination');
select pg_temp.check_ok(public.bcr_rankings_v1('MS','canada',null,null,2,2,now()+interval '1 hour')->>'code'='conflict','instantané périmé');
select pg_temp.check_ok(public.bcr_rankings_v1('WS')->'items' @> jsonb_build_array(jsonb_build_object('id_bcr',pg_temp.pid(8),'movement','new'))
  ,'mouvement nouveau');
select pg_temp.check_ok(public.bcr_rankings_v1('MS','city','ON/ottawa')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','canada',null,'U17')->>'total'='2'
  and public.bcr_rankings_v1('MD')->'items'='[]'::jsonb
  and public.bcr_rankings_v1('OM')->>'total'='3' and public.bcr_ranking_filters_v1('OW')->>'ok'='true','filtres et liste vide');
select pg_temp.check_ok(public.bcr_rankings_v1('XS')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','province',null)->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','province','ZZ')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','canada','QC')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','city','Ottawa')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','canada',null,'17')->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','canada',null,null,0)->>'code'='invalid_input'
  and public.bcr_rankings_v1('MS','canada',null,null,10,10)->>'code'='invalid_input','paramètres refusés');
select set_config('bcr.f',public.bcr_ranking_filters_v1('MS')::text,true);
select pg_temp.check_ok(current_setting('bcr.f')::jsonb @> '{"provinces":[{"province":"ON","players":1},{"province":"QC","players":1}],
  "ages":[{"age":"U17","players":2}]}' and not current_setting('bcr.f')::jsonb ? 'cities'
  and public.bcr_ranking_filters_v1('XX')->>'code'='invalid_input','filtres');
select set_config('bcr.m',public.bcr_ranking_position_v1(pg_temp.pid(1))::text,true);
select pg_temp.check_ok(current_setting('bcr.m')::jsonb @> jsonb_build_object('ok',true,'province','ON','positions',jsonb_build_array(
    jsonb_build_object('board','MS','scope','canada','rank',1,'of',3),
    jsonb_build_object('board','MS','scope','province','area','ON','rank',1,'of',1),
    jsonb_build_object('board','XD','scope','canada','rank',1)))
  and current_setting('bcr.m')::jsonb->'pools' @> '[{"pool":"singles","state":"ranked"},{"pool":"doubles","state":"no_rating"},{"pool":"mixed","state":"ranked"}]',
  'positions de la fiche 1');
select pg_temp.check_ok(public.bcr_ranking_position_v1(pg_temp.pid(9))->'pools' @> '[{"pool":"singles","state":"inactive","matches":15}]'
  and public.bcr_ranking_position_v1(pg_temp.pid(9))->'positions'='[]'::jsonb,'raison : inactif');
select pg_temp.check_ok(public.bcr_ranking_position_v1(pg_temp.pid(7))->'pools' @> '[{"pool":"singles","state":"gender_unknown"}]'
  and public.bcr_ranking_position_v1(pg_temp.pid(6))->'pools' @> '[{"pool":"singles","state":"gender_unknown"},{"pool":"doubles","state":"gender_unknown"}]'
  ,'raison : sexe à préciser');
select pg_temp.check_ok(public.bcr_ranking_position_v1(pg_temp.pid(2))->'pools' @> '[{"pool":"doubles","state":"no_rating"}]','raison : aucune cote');
select pg_temp.check_ok(public.bcr_ranking_position_v1('BCR-inconnu')->>'code'='player_unavailable'
  and public.bcr_ranking_position_v1(null)->>'code'='invalid_input','fiche inconnue');
do $$ begin
  perform public.bcr_admin_ranking_genders_v1(); raise exception 'Administration anonyme';
exception when insufficient_privilege then null; end $$;
reset role;

select pg_temp.check_ok(public.bcr_ranking_position_v1(pg_temp.pid(3))->'pools'
  @> '[{"pool":"singles","state":"ranked"},{"pool":"mixed","state":"provisional","matches":1}]','raison : provisoire');
-- Fiche suspendue : retirée des classements à l'actualisation suivante.
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(3),false);
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.board('MS')=array[pg_temp.pid(1),pg_temp.pid(2)],'fiche suspendue retirée');
delete from bcr_app.player_settings where id_bcr=pg_temp.pid(3);

-- 6. Administration du sexe de classement.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_admin_ranking_genders_v1()->>'code'='role_denied'
  and public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(6),'women')->>'code'='role_denied','réservé à l''administrateur');
select pg_temp.login(1);
select set_config('bcr.g',public.bcr_admin_ranking_genders_v1()::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.g')::jsonb->'items')=2
  and current_setting('bcr.g')::jsonb->'items' @> jsonb_build_array(
    jsonb_build_object('id_bcr',pg_temp.pid(6),'state','conflict','women_draws',30,'abc_gender','men'),
    jsonb_build_object('id_bcr',pg_temp.pid(7),'state','unknown','men_draws',0,'women_draws',0)),'dossiers à examiner');
select pg_temp.check_ok(public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(6),'female')->>'code'='invalid_input'
  and public.bcr_admin_set_ranking_gender_v1('BCR-inconnu','women')->>'code'='player_unavailable'
  and public.bcr_admin_ranking_genders_v1('x')->>'code'='invalid_input','décision refusée');
select pg_temp.check_ok(public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(6),'women','Tableaux dames')
    @> '{"ok":true,"applies_at_next_refresh":true}'
  and public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(2),'none','Test') ->>'ok'='true','décisions');
reset role;
select bcr_stats.refresh_v1();
select pg_temp.check_ok(pg_temp.pid(6)=any(pg_temp.board('WS')) and pg_temp.pid(6)=any(pg_temp.board('WD'))
  and pg_temp.board('MS')=array[pg_temp.pid(1),pg_temp.pid(3)]
  and pg_temp.pid(2)=any(pg_temp.board('XD'))
  and (select gender_state from bcr_stats.ranking_players_v1 where player=pg_temp.pid(2))='excluded','décisions appliquées');
set local role authenticated;
select pg_temp.check_ok(public.bcr_admin_ranking_genders_v1('admin')->'items' @> jsonb_build_array(
  jsonb_build_object('id_bcr',pg_temp.pid(6),'state','admin','decision','women')),'décisions listées');
select pg_temp.check_ok(public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(6),'reset')->>'ok'='true'
  and public.bcr_admin_set_ranking_gender_v1(pg_temp.pid(2),'reset')->>'ok'='true','retour à la règle');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.ranking_genders),'décisions retirées');

-- 7. Correction tardive et reconstruction vide.
update bcr_actif.observations set etat='à vérifier';
select bcr_stats.refresh_v1();
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1) and not exists(select from bcr_stats.ranking_players_v1)
  and public.bcr_rankings_v1('MS') @> '{"ok":true,"total":0,"items":[]}','reconstruction vide');

-- 8. Privilèges.
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_rankings_v1(text,text,text,text,integer,integer,timestamp with time zone)','execute')
  and has_function_privilege('anon','public.bcr_ranking_filters_v1(text)','execute')
  and has_function_privilege('anon','public.bcr_ranking_position_v1(text)','execute')
  and not has_function_privilege('anon','public.bcr_admin_ranking_genders_v1(text,integer,integer)','execute')
  and not has_function_privilege('anon','public.bcr_admin_set_ranking_gender_v1(text,text,text)','execute'),'droits des invités');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_stats.rankings_v1','select')
  and not has_table_privilege('anon','bcr_stats.ranking_players_v1','select')
  and not has_table_privilege('authenticated','bcr_app.ranking_genders','select')
  and not has_function_privilege('authenticated','bcr_stats.refresh_rankings_v1()','execute')
  and not has_function_privilege('anon','bcr_stats.rankings_at_v1(date)','execute')
  and not has_function_privilege('anon','bcr_app.ranking_error(text)','execute'),'tables et fonctions internes privées');
select pg_temp.check_ok((select bool_and(relrowsecurity) from pg_class where oid in ('bcr_stats.rankings_v1'::regclass,
  'bcr_stats.ranking_players_v1'::regclass,'bcr_stats.rankings_state_v1'::regclass,'bcr_app.ranking_genders'::regclass)),'RLS');
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace
   and proname in ('bcr_rankings_v1','bcr_ranking_filters_v1','bcr_ranking_position_v1',
     'bcr_admin_ranking_genders_v1','bcr_admin_set_ranking_gender_v1')
   and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))),'fonctions sécurisées');
select 'OK' as bcr_rankings_17;
rollback;
