-- En entier, en une transaction annulée. Exige l'absence de moment fort et de donnée vidéo, pas un staging
-- vide : les données sportives et les comptes réels de staging ne sont ni lus ni modifiés. Les joueurs,
-- le tournoi et les rencontres sont fictifs, propres au test, et disparaissent au ROLLBACK.
begin;
set local statement_timeout='20s';
do $$ begin
 if exists(select from auth.users where id=any(array[md5('bcr-20-1')::uuid,md5('bcr-20-2')::uuid,md5('bcr-20-3')::uuid]))
    or exists(select from bcr_app.video_recordings) or exists(select from bcr_app.video_clips)
    or exists(select from bcr_app.highlights)
    or exists(select from bcr_actif.registre where cle_interne like 'member|ZZ9920%')
 then raise exception 'Aucun moment fort, aucune donnée vidéo ni compte de test 20 requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-20-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p20-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.system() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"service_role"}',true); end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;

-- Comptes : 1 administrateur, 2 athlète titulaire de la fiche 1, 3 athlète sans fiche.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr20-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,3) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),(pg_temp.u(3),'athlete');
insert into bcr_app.events(event_id,title,starts_on) values(pg_temp.u(50),'Tournoi test 20','2026-12-12'),
  (pg_temp.u(60),'Autre tournoi 20','2026-12-13');
-- Six fiches fictives. 1 et 2 portent le même nom (homonymes). 6 sert de joueur hors match.
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),case when i<=2 then 'Homonyme Vingt' else 'Joueur Vingt '||i end,'member|ZZ9920'||i
  from generate_series(1,6) i;
-- Double D1 (A : 1 et 3, B : 2 et 4) et simple S1 (A : 5, B : 1), validés, le 2026-12-12.
insert into bcr_stats.seats_v1(player,tournoi,jour,rencontre,discipline,origine,partner,opponents,won,pf,pa,gf,ga,
    roster,games,side,position_in_side)
  select pg_temp.pid(p),pg_temp.u(50),'2026-12-12',m,d,'collecte',pt,opp,w,42,30,2,0,ro,'[[21,15],[21,15]]',s,pos
  from (values
    ('D1','DM',1,pg_temp.pid(3),array[pg_temp.pid(2),pg_temp.pid(4)],true,'A',1),
    ('D1','DM',3,pg_temp.pid(1),array[pg_temp.pid(2),pg_temp.pid(4)],true,'A',2),
    ('D1','DM',2,pg_temp.pid(4),array[pg_temp.pid(1),pg_temp.pid(3)],false,'B',1),
    ('D1','DM',4,pg_temp.pid(2),array[pg_temp.pid(1),pg_temp.pid(3)],false,'B',2),
    ('S1','SM',5,null,array[pg_temp.pid(1)],true,'A',1),
    ('S1','SM',1,null,array[pg_temp.pid(5)],false,'B',1)) t(m,d,p,pt,opp,w,s,pos)
  cross join lateral (select case when m='D1' then jsonb_build_array(pg_temp.pid(1),pg_temp.pid(3),pg_temp.pid(2),pg_temp.pid(4))
    else jsonb_build_array(pg_temp.pid(5),pg_temp.pid(1)) end ro) r;
-- Storage simulé : seules les réponses déclarées existent. Le ROLLBACK restaure la lecture réelle.
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role,anon;
create function pg_temp.ready(clip text) returns void language plpgsql as $$
begin
 insert into pg_temp.facts values('bcr-clips',clip||'/clip.mp4','{"mime":"video/mp4","bytes":100000}'),
   ('bcr-clips',clip||'/poster.webp','{"mime":"image/webp","bytes":5000}');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 set local role service_role;
 if public.bcr_video_ready_v1(clip::uuid)->>'state' is distinct from 'ready' then raise exception 'Extrait % non prêt',clip; end if;
 reset role;
end $$;

-- 1. Titulaire de la fiche 1 (homonyme), extraits de l'étape 12.
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Homonyme Vingt','ZZ99201')->>'status'='linked','titulaire fiche 1');
select pg_temp.login(1);
-- Enregistrement A lié au double D1, B lié à une rencontre pas encore publiée, C sans rencontre.
select set_config('bcr.ra',public.bcr_video_recording_v1(pg_temp.u(50),'mp4',600000,'2026-12-12','D1')->>'recording_id',true);
select set_config('bcr.rb',public.bcr_video_recording_v1(pg_temp.u(50),'mp4',600000,'2026-12-12','R99')->>'recording_id',true);
select set_config('bcr.rc',public.bcr_video_recording_v1(pg_temp.u(60),'mkv',600000)->>'recording_id',true);
select set_config('bcr.c'||n,public.bcr_video_clip_v1(current_setting('bcr.'||r)::uuid,s,s+10000)->>'clip_id',true)
  from (values (1,'ra',0),(2,'ra',20000),(3,'ra',40000),(4,'rb',0),(5,'rc',0),(6,'ra',60000),(7,'ra',80000)) t(n,r,s);
reset role;
select pg_temp.ready(current_setting('bcr.c'||n)) from generate_series(1,5) n;
select pg_temp.ready(current_setting('bcr.c7'));
-- c6 reste en file (pas encore découpé).

-- 2. Droits et entrées invalides du dépôt.
set local role authenticated;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c1')::uuid,'smash')->>'code'='role_denied','dépôt invité');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c1')::uuid,'smash')->>'code'='role_denied','dépôt athlète');
select pg_temp.check_ok(public.bcr_admin_highlights_v1()->>'code'='role_denied','file par un athlète');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_highlight_submit_v1(c,k,cap,conf)->>'code'='invalid_input','dépôt refusé '||n)
  from (values (1,current_setting('bcr.c1')::uuid,'dunk',null::text,null::numeric),
    (2,null,'smash',null,null),
    (3,current_setting('bcr.c1')::uuid,'smash','<b>bravo</b>',null),
    (4,current_setting('bcr.c1')::uuid,'smash',repeat('x',281),null),
    (5,current_setting('bcr.c1')::uuid,'smash',e'ligne\nsuivante',null),
    (6,current_setting('bcr.c1')::uuid,'smash',null,0.5)) t(n,c,k,cap,conf);
select pg_temp.check_ok(public.bcr_highlight_submit_v1(gen_random_uuid(),'smash')->>'code'='clip_unavailable','extrait inconnu');

-- 3. Dépôt par l'administrateur : approuvé, attribution automatique du double, côtés conservés.
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c1')::uuid,'smash','  Quel   smash ! ')
  @>'{"ok":true,"state":"approved","duplicate":false,"players":4}','dépôt administrateur');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c1')::uuid,'rally')
  @>'{"ok":true,"state":"approved","duplicate":true}','second dépôt identique');
reset role;
select pg_temp.check_ok((select caption='Quel smash !' and kind='smash' and origin='admin' and submitted_by=pg_temp.u(1)
  and match_day='2026-12-12' and match_ref='D1' and event_id=pg_temp.u(50)
  from bcr_app.highlights where clip_id=current_setting('bcr.c1')::uuid),'légende nettoyée, rencontre reprise');
select pg_temp.check_ok((select array_agg(id_bcr||side order by position) from bcr_app.highlight_players
  where clip_id=current_setting('bcr.c1')::uuid)=array[pg_temp.pid(1)||'A',pg_temp.pid(3)||'A',pg_temp.pid(2)||'B',pg_temp.pid(4)||'B'],'ordre de la source');
select pg_temp.check_ok(bcr_app.highlight_card(current_setting('bcr.c1')::uuid)#>>'{title,fr}'
  ='Smash · Homonyme Vingt / Joueur Vingt 3 – Homonyme Vingt / Joueur Vingt 4','titre généré');
select pg_temp.check_ok(bcr_app.highlight_card(current_setting('bcr.c1')::uuid)#>>'{title,en}' like 'Smash · %','titre anglais');
select pg_temp.check_ok(bcr_app.highlight_card(current_setting('bcr.c1')::uuid)->>'duration_ms'='10000','durée');

-- 4. Candidats du système (future IA) : en attente de l'administrateur.
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c2')::uuid,'rally',null,0.8765)
  @>'{"ok":true,"state":"candidate","players":4}','candidat IA');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c4')::uuid,'winner')
  @>'{"ok":true,"state":"candidate","players":0}','rencontre pas encore publiée : aucun joueur');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c5')::uuid,'save')
  @>'{"ok":true,"state":"candidate","players":0}','sans rencontre');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c6')::uuid,'other',null,1)
  @>'{"ok":true,"state":"candidate"}','extrait encore en file');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c3')::uuid,'smash',null,1.5)->>'code'='invalid_input','confiance hors bornes');
reset role;
select pg_temp.check_ok((select confidence=0.877 and submitted_by is null and decided_at is null and approved_at is null
  from bcr_app.highlights where clip_id=current_setting('bcr.c2')::uuid),'confiance arrondie');
select pg_temp.check_ok(bcr_app.highlight_card(current_setting('bcr.c5')::uuid)#>>'{title,fr}'='Sauvetage · Autre tournoi 20','titre sans joueur');

-- 5. File et décisions de l'administrateur.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_highlights_v1()->'items')=4,'quatre candidats');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('approved')#>>'{items,0,waiting}'='consent','approuvé, en attente du consentement');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('approved')#>>'{items,0,visible}'='false','invisible');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('nope')->>'code'='invalid_input','filtre inconnu');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c2')::uuid,'approve','Très bon échange')
  @>'{"ok":true,"state":"approved","visible":false}','candidat approuvé');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c2')::uuid,'approve')->>'code'='invalid_input','double approbation');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c4')::uuid,'discard')
  @>'{"ok":true,"state":"discarded"}','candidat écarté');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c4')::uuid,'suspend')->>'code'='invalid_input','suspendre un écarté');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c4')::uuid,'approve')
  @>'{"ok":true,"state":"approved"}','écarté puis approuvé');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c6')::uuid,'approve')
  @>'{"ok":true,"state":"approved","visible":false}','approuvé, extrait en file');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('approved')->'items' @> jsonb_build_array(jsonb_build_object(
  'clip_id',current_setting('bcr.c6'),'waiting','clip')),'en attente de l''extrait');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(gen_random_uuid(),'approve')->>'code'='highlight_unavailable','moment inconnu');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c2')::uuid,'publish')->>'code'='invalid_input','action inconnue');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c5')::uuid,'approve')->>'code'='role_denied','décision par un athlète');

-- 6. Corrections de l'administrateur.
select pg_temp.login(1);
-- Simple S1 : attribution automatique depuis la rencontre (p_players null).
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c5')::uuid,'save',null,'2026-12-12','S1')->>'code'='match_unavailable','rencontre hors du tournoi');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c4')::uuid,'winner',null,'2026-12-12','S1')
  #>>'{players}'=jsonb_build_array(jsonb_build_object('id_bcr',pg_temp.pid(5),'name','Joueur Vingt 5','side','A'),
    jsonb_build_object('id_bcr',pg_temp.pid(1),'name','Homonyme Vingt','side','B'))::text,'simple automatique');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c4')::uuid,'winner',null,'2026-12-12','R99')
  ->'players'='[]'::jsonb,'retour à la rencontre de l''enregistrement, non publiée');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c4')::uuid,'winner',null,'2026-12-12','R98')
  ->>'code'='match_unavailable','rencontre inconnue');
-- Attribution manuelle : joueur hors du match refusé, homonyme accepté par son identifiant seulement.
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash',null,'2026-12-12','D1',
  array[pg_temp.pid(6)])->>'code'='match_mismatch','joueur hors du match');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash',null,'2026-12-12','D1',
  array['BCR-inconnu'])->>'code'='player_unavailable','fiche inconnue');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(c,k,null,d,m,p)->>'code'='invalid_input','correction refusée '||n)
  from (values (1,current_setting('bcr.c1')::uuid,'smash','2026-12-12'::date,null::text,null::text[]),
    (2,current_setting('bcr.c1')::uuid,'smash',null,null,array[pg_temp.pid(1),pg_temp.pid(1)]),
    (3,current_setting('bcr.c1')::uuid,'smash',null,null,array[pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3),pg_temp.pid(4),pg_temp.pid(5)]),
    (4,current_setting('bcr.c1')::uuid,'jump',null,null,null),
    (5,current_setting('bcr.c1')::uuid,'smash',null,null,array[null::text])) t(n,c,k,d,m,p);
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash','Smash décisif','2026-12-12','D1',
  array[pg_temp.pid(2)])->'players'=jsonb_build_array(jsonb_build_object('id_bcr',pg_temp.pid(2),'name','Homonyme Vingt','side','B')),
  'homonyme choisi par identifiant');
-- Sans rencontre : joueurs libres, sans côté.
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c5')::uuid,'save',null,null,null,
  array[pg_temp.pid(6)])@>jsonb_build_object('players',jsonb_build_array(jsonb_build_object('id_bcr',pg_temp.pid(6),'side',null))),'sans rencontre, sans côté');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c5')::uuid,'save',null,null,null,null)->'players'='[]'::jsonb,'automatique sans rencontre');
-- Retour à l'attribution automatique du double.
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash','Smash décisif','2026-12-12','D1')->'players')=4,'retour automatique');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.highlight_log where action='edit')=6,'corrections tracées, répétition ignorée');

-- 7. Retrait d'un nom par le titulaire, puis aucune réattribution.
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(1))->>'code'='role_denied','retrait par un tiers');
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(1))->>'code'='session_required','retrait invité');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(2))->>'code'='role_denied','homonyme non détenu');
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(1))@>'{"ok":true,"removed":true}','retrait par le titulaire');
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(1))@>'{"ok":true,"removed":true}','retrait répété');
select pg_temp.login(1);
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash','Smash décisif','2026-12-12','D1')->'players')=3,'automatique sans le nom retiré');
select pg_temp.check_ok(public.bcr_admin_highlight_edit_v1(current_setting('bcr.c1')::uuid,'smash',null,'2026-12-12','D1',
  array[pg_temp.pid(1)])->>'code'='player_unavailable','réattribution interdite');
select pg_temp.check_ok(public.bcr_admin_highlights_v1('all')->'items' @> jsonb_build_array(jsonb_build_object(
  'clip_id',current_setting('bcr.c1'),'removed_players',jsonb_build_array(pg_temp.pid(1)))),'retrait visible par l''administrateur');
select pg_temp.check_ok(public.bcr_highlight_untag_v1(current_setting('bcr.c1')::uuid,pg_temp.pid(4))@>'{"ok":true,"removed":true}','retrait administrateur');
reset role;
select pg_temp.check_ok((select by_role from bcr_app.highlight_tag_blocks where clip_id=current_setting('bcr.c1')::uuid and id_bcr=pg_temp.pid(4))='admin','retrait administrateur tracé');

-- 8. Sans consentement (étape 17 absente), rien n'est diffusé.
set local role anon;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_highlights_v1()@>'{"ok":true,"items":[],"next":null}','accueil vide');
select pg_temp.check_ok(public.bcr_highlights_v1(pg_temp.pid(3))->'items'='[]'::jsonb,'fiche vide');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c1')::uuid)->>'code'='highlight_unavailable','moment invisible');
select pg_temp.check_ok(public.bcr_highlight_access_v1(current_setting('bcr.c1')::uuid)->>'code'='highlight_unavailable','aucun lien');
reset role;

-- 9. Consentement simulé (remplacement annulé au ROLLBACK) : diffusion, filtres, curseur.
create or replace function bcr_app.highlight_consented(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$ select true $$;
set local role anon;
select pg_temp.guest();
-- Approuvés et prêts : c1, c2, c4 (c6 en file, c5 et c3 non approuvés).
select pg_temp.check_ok((select array_agg(e->>'clip_id' order by i) from jsonb_array_elements(public.bcr_highlights_v1(p_limit=>10)->'items')
  with ordinality t(e,i))=array[current_setting('bcr.c4'),current_setting('bcr.c2'),current_setting('bcr.c1')],'fil de l''accueil');
select set_config('bcr.page',public.bcr_highlights_v1(p_limit=>2)::text,true);
select pg_temp.check_ok(jsonb_array_length(current_setting('bcr.page')::jsonb->'items')=2
  and current_setting('bcr.page')::jsonb#>>'{next,before_id}'=current_setting('bcr.c2'),'première page');
select pg_temp.check_ok(public.bcr_highlights_v1(p_limit=>2,p_before=>(current_setting('bcr.page')::jsonb#>>'{next,before}')::timestamptz,
  p_before_id=>(current_setting('bcr.page')::jsonb#>>'{next,before_id}')::uuid)
  @>jsonb_build_object('items',jsonb_build_array(jsonb_build_object('clip_id',current_setting('bcr.c1'))),'next',null),'page suivante sans doublon');
select pg_temp.check_ok(jsonb_array_length(public.bcr_highlights_v1(p_limit=>2,p_before=>(current_setting('bcr.page')::jsonb#>>'{next,before}')::timestamptz,
  p_before_id=>(current_setting('bcr.page')::jsonb#>>'{next,before_id}')::uuid)->'items')=1,'dernière page');
select pg_temp.check_ok((select array_agg(e->>'clip_id' order by e->>'clip_id') from jsonb_array_elements(public.bcr_highlights_v1(pg_temp.pid(3))->'items') e)
  =(select array_agg(x order by x) from unnest(array[current_setting('bcr.c1'),current_setting('bcr.c2')]) x),'fiche joueur 3');
select pg_temp.check_ok((select array_agg(e->>'clip_id') from jsonb_array_elements(public.bcr_highlights_v1(pg_temp.pid(1))->'items') e)
  =array[current_setting('bcr.c2')],'nom retiré : c1 absent de la fiche 1');
select pg_temp.check_ok(public.bcr_highlights_v1(pg_temp.pid(6))->'items'='[]'::jsonb,'fiche sans moment');
select pg_temp.check_ok(public.bcr_highlights_v1('BCR-inconnu')->>'code'='player_unavailable','fiche inconnue');
select pg_temp.check_ok(jsonb_array_length(public.bcr_highlights_v1(p_event=>pg_temp.u(50),p_limit=>10)->'items')=3,'tournoi');
select pg_temp.check_ok((select array_agg(e->>'clip_id') from jsonb_array_elements(
  public.bcr_highlights_v1(p_event=>pg_temp.u(50),p_day=>'2026-12-12',p_match=>'D1',p_limit=>10)->'items') e)
  =array[current_setting('bcr.c2'),current_setting('bcr.c1')],'match');
select pg_temp.check_ok(public.bcr_highlights_v1(p_event=>pg_temp.u(60))->'items'='[]'::jsonb,'tournoi sans moment approuvé');
select pg_temp.check_ok(public.bcr_highlights_v1(a,b,c,d,l)->>'code'='invalid_input','lecture refusée '||n)
  from (values (1,pg_temp.pid(1),pg_temp.u(50),null::date,null::text,4),
    (2,null,null,'2026-12-12'::date,null,4),(3,null,pg_temp.u(50),null,'D1',4),
    (4,null,null,null,null,0),(5,null,null,null,null,21)) t(n,a,b,c,d,l);
select pg_temp.check_ok(public.bcr_highlights_v1(p_before=>now())->>'code'='invalid_input','curseur incomplet');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c1')::uuid)
  @>jsonb_build_object('ok',true,'caption','Smash décisif','kind',jsonb_build_object('code','smash','fr','Smash'),
    'event',jsonb_build_object('title','Tournoi test 20'),'day','2026-12-12','match','D1'),'moment public');
select pg_temp.check_ok(not (public.bcr_highlight_v1(current_setting('bcr.c1')::uuid) ?| array['origin','confidence','state','submitted_by']),'aucun champ interne');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c6')::uuid)->>'code'='highlight_unavailable','extrait en file invisible');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c5')::uuid)->>'code'='highlight_unavailable','candidat invisible');
select pg_temp.check_ok(public.bcr_highlight_access_v1(current_setting('bcr.c1')::uuid)
  =jsonb_build_object('ok',true,'bucket','bcr-clips','path',current_setting('bcr.c1')||'/clip.mp4','ttl',60),'lien vidéo');
select pg_temp.check_ok(public.bcr_highlight_access_v1(current_setting('bcr.c1')::uuid,'poster')->>'path'=current_setting('bcr.c1')||'/poster.webp','lien aperçu');
select pg_temp.check_ok(public.bcr_highlight_access_v1(current_setting('bcr.c1')::uuid,'source')->>'code'='invalid_input','partie inconnue');
select pg_temp.check_ok(public.bcr_highlight_access_v1(current_setting('bcr.c5')::uuid)->>'code'='highlight_unavailable','lien d''un candidat');
reset role;

-- 10. Suspension, suppression de l'extrait, extrait refusé.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c2')::uuid,'suspend','Plainte')
  @>'{"ok":true,"suspended":true,"visible":false}','suspension');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c2')::uuid)->>'code'='highlight_unavailable','suspendu invisible');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_highlights_v1('suspended')->'items')=1,'file des suspendus');
select pg_temp.check_ok(public.bcr_admin_highlight_review_v1(current_setting('bcr.c2')::uuid,'restore')
  @>'{"ok":true,"suspended":false,"visible":true}','rétablissement');
-- Suppression demandée de l'extrait c4 : le moment disparaît aussitôt, puis avec la purge.
select pg_temp.check_ok(public.bcr_admin_video_clip_delete_v1(current_setting('bcr.c4')::uuid,true)@>'{"state":"deleting"}','suppression de l''extrait');
select pg_temp.check_ok(public.bcr_highlight_v1(current_setting('bcr.c4')::uuid)->>'code'='highlight_unavailable','extrait en suppression invisible');
select pg_temp.check_ok(not (public.bcr_admin_highlights_v1('all')->'items' @> jsonb_build_array(jsonb_build_object('clip_id',current_setting('bcr.c4')))),'masqué de la file');
select pg_temp.check_ok(public.bcr_highlight_submit_v1(current_setting('bcr.c4')::uuid,'smash')->>'code'='clip_unavailable','dépôt sur extrait en suppression');
reset role;
delete from pg_temp.facts where name like current_setting('bcr.c4')||'/%';
set local role service_role;
select pg_temp.system();
select pg_temp.check_ok(public.bcr_video_clip_purge_v1(current_setting('bcr.c4')::uuid)@>'{"state":"deleted"}','purge de l''extrait');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.highlights where clip_id=current_setting('bcr.c4')::uuid)
  and not exists(select from bcr_app.highlight_players where clip_id=current_setting('bcr.c4')::uuid)
  and not exists(select from bcr_app.highlight_log where clip_id=current_setting('bcr.c4')::uuid),'moment effacé avec l''extrait');

-- 11. Droits.
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname like any(array['bcr_highlight%','bcr_admin_highlight%'])
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))),'fonctions protégées');
select pg_temp.check_ok((select count(*) from pg_proc where pronamespace='public'::regnamespace
  and proname like any(array['bcr_highlight%','bcr_admin_highlight%']))=8,'huit fonctions');
select pg_temp.check_ok(has_function_privilege('anon',f,'execute'),'lecture invitée '||f)
  from unnest(array['public.bcr_highlights_v1(text,uuid,date,text,integer,timestamptz,uuid)','public.bcr_highlight_v1(uuid)',
    'public.bcr_highlight_access_v1(uuid,text)']) f;
select pg_temp.check_ok(not has_function_privilege('anon',f,'execute'),'pas d''invité '||f)
  from unnest(array['public.bcr_highlight_submit_v1(uuid,text,text,numeric)','public.bcr_admin_highlight_edit_v1(uuid,text,text,date,text,text[])',
    'public.bcr_admin_highlight_review_v1(uuid,text,text)','public.bcr_highlight_untag_v1(uuid,text)','public.bcr_admin_highlights_v1(text,integer,integer)']) f;
select pg_temp.check_ok(not has_function_privilege(r,f,'execute'),'fonction interne '||f||' '||r)
  from unnest(array['bcr_app.highlight_consented(uuid)','bcr_app.highlight_visible(uuid)','bcr_app.highlight_card(uuid)',
    'bcr_app.highlight_auto_players(uuid)','bcr_app.log_highlight(uuid,uuid,text,text,jsonb)']) f,
    unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok(not has_table_privilege(r,t,'select') and (select relrowsecurity from pg_class where oid=t::regclass),'table privée '||t||' '||r)
  from unnest(array['bcr_app.highlights','bcr_app.highlight_players','bcr_app.highlight_tag_blocks','bcr_app.highlight_log']) t,
       unnest(array['anon','authenticated','service_role']) r;
select 'OK' as bcr_highlights_20;
rollback;
