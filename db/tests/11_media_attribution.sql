-- En entier, sur staging vide seulement. Ni courriel, ni compte, ni photo persistants.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts) or exists(select from bcr_app.media)
    or exists(select from bcr_actif.reception) or exists(select from bcr_actif.registre)
    or exists(select from bcr_sync.runs where src<>'bc')
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-11-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p11-'||i)::uuid $$;
create function pg_temp.sha(i int) returns text language sql immutable as $$ select encode(sha256(('photo'||i)::bytea),'hex') $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100),'user_metadata',jsonb_build_object('admin',true))::text,true);
end $$;
-- Comptes : 1 et 4 photographes, 2 athlète majeur, 5 athlète déclaré mineur, 3 administrateur, 6 athlète tiers.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr11-'||i||'@example.invalid',now(),false from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,6) i;
set local search_path=pg_catalog,bcr_actif;
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on) values
 (-1,md5('t11')::uuid,'Tournoi Essai','test','2025-01-01','2025-01-05'),
 (-1,md5('t11-b')::uuid,'Autre Essai','test','2025-02-01','2025-02-01');
insert into registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),case when i<=2 then 'Same Name' else 'Joueur '||i end,'member|QC100'||i
  from generate_series(1,5) i;
create function pg_temp.send(k int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',md5('t11')::uuid,d,'ts-'||k,code,
  (select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 if pg_temp.send(1,'2025-01-02','MS',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,'2025-01-03','MD',array[3,1,2,4],'[[18,21],[21,15],[19,21]]')<>'intégré'
 then raise exception 'Fixtures refusées'; end if;
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,'gagnant',vainqueur,'special',false,
 'membres',(select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
   from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
do $$ begin if bcr_stats.refresh_v1()<>2 then raise exception 'Jeu incomplet'; end if; end $$;
reset search_path;
select set_config('bcr.single',(select rencontre from bcr_stats.seats_v1 where jour='2025-01-02' limit 1),true);
select set_config('bcr.double',(select rencontre from bcr_stats.seats_v1 where jour='2025-01-03' limit 1),true);
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select id,'fr',case when id=pg_temp.u(5) then 'minor' else 'adult' end from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(2),'athlete'),(pg_temp.u(5),'athlete'),
  (pg_temp.u(6),'athlete'),(pg_temp.u(3),'admin'),(pg_temp.u(1),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('v1','Texte de test');
-- Simuler uniquement les réponses positives de Storage. Le ROLLBACK restaure la lecture réelle.
create temporary table facts(bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
grant select on pg_temp.facts to authenticated,service_role;

set local role authenticated;
-- Signature du contrat et associations des fiches.
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','contrat 1');
-- Depuis 12, le photographe choisit son nom de crédit avant de déposer.
do $$ begin
 if to_regprocedure('public.bcr_photographer_credit_v1(text)') is not null then
  execute 'select public.bcr_photographer_credit_v1($1)' using 'Essai';
 end if;
end $$;
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','contrat 4');
-- Depuis 12, le photographe choisit son nom de crédit avant de déposer.
do $$ begin
 if to_regprocedure('public.bcr_photographer_credit_v1(text)') is not null then
  execute 'select public.bcr_photographer_credit_v1($1)' using 'Essai';
 end if;
end $$;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC1001')->>'status'='linked','titulaire majeur');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur 3','QC1003')->>'status'='linked','titulaire mineur');

-- Tournois et rencontres validées.
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_find_events_v1('essai')->'items' @> jsonb_build_array(jsonb_build_object('id',md5('t11')::uuid)),'recherche tournoi');
select pg_temp.check_ok(public.bcr_find_events_v1('x')->>'code'='invalid_input','recherche trop courte');
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v1(md5('t11')::uuid)->'items')=2,'deux rencontres');
select pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v1(md5('t11')::uuid,'2025-01-03')->'items'->0->'players')=4,'double complet');
select pg_temp.check_ok(public.bcr_event_matches_v1(md5('t11')::uuid,'2025-01-03')#>>'{items,0,players,0,side}'='A','ordre des côtés');
select pg_temp.check_ok(public.bcr_event_matches_v1(md5('t11')::uuid,'2030-01-01')->'items'='[]'::jsonb,'jour vide');

-- Dépôt avec empreinte et doublons.
select set_config('bcr.photo',public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))
  @> jsonb_build_object('code','duplicate_photo','media_id',current_setting('bcr.photo')),'doublon');
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,'ABC')->>'code'='invalid_input','empreinte invalide');
select pg_temp.login(4);
select set_config('bcr.other',public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'media_id',true);
select pg_temp.check_ok(current_setting('bcr.other')<>'','même fichier chez un autre photographe');
select pg_temp.login(1);
reset role;
update bcr_app.media_files set expires_at=now()-interval '1 second' where media_id=current_setting('bcr.photo')::uuid;
set local role authenticated;
select set_config('bcr.photo',public.bcr_media_upload_v1('portfolio','image/jpeg',100,null,pg_temp.sha(1))->>'media_id',true);
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.media_files where state='deleting')=1,'réservation expirée libérée');
set local role authenticated;

-- Attribution.
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,array[pg_temp.pid(1)])->>'code'='role_denied','non auteur');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3),pg_temp.pid(4),pg_temp.pid(5)])->>'code'='invalid_input','cinq joueurs');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(1)])->>'code'='invalid_input','joueur répété');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array['BCR-inconnu'])->>'code'='player_unavailable','fiche inconnue');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1)],md5('inconnu')::uuid)->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1)],null,'2025-01-02',current_setting('bcr.single'))->>'code'='invalid_input','match sans tournoi');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(3)],md5('t11')::uuid,'2025-01-02',current_setting('bcr.single'))->>'code'='match_mismatch','joueur absent du simple');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1)],md5('t11')::uuid,'2025-01-03',current_setting('bcr.single'))->>'code'='match_mismatch','mauvaise date');
-- Photo de double : quatre joueurs de la rencontre.
select pg_temp.check_ok(jsonb_array_length(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(3),pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(4)],md5('t11')::uuid,'2025-01-03',current_setting('bcr.double'))->'players')=4,'double');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(3),pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(4)],md5('t11')::uuid,'2025-01-03',current_setting('bcr.double'))->>'day'='2025-01-03','rejeu');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.media_attribution_log where action='attribute')=1,'rejeu sans trace');
set local role authenticated;
-- Correction : tournoi seul, puis autre tournoi, puis match.
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(5)],md5('t11')::uuid) @> jsonb_build_object('match',null,'event',jsonb_build_object('title','Tournoi Essai')),'tournoi sans match');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1)],md5('t11-b')::uuid)#>>'{event,title}'='Autre Essai','changement de tournoi');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(2)],md5('t11')::uuid,'2025-01-02',current_setting('bcr.single'))->>'match'=current_setting('bcr.single'),'retour au simple');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,'{}')->'players'='[]'::jsonb,'photo sans joueur');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3)])->>'event' is null,'joueurs seuls');

-- Publication : intention avant l'étape 7, diffusion après la variante prête.
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.photo')::uuid,true) @> '{"requested":true,"visible":false}','intention');
select pg_temp.check_ok(public.bcr_player_media_v1(pg_temp.pid(1))->'items'='[]'::jsonb,'invisible avant traitement');
reset role;
insert into facts values
 ('bcr-originals',current_setting('bcr.photo')||'/source',jsonb_build_object('owner_id',pg_temp.u(1),'mime','image/jpeg','bytes',100)),
 ('bcr-previews',current_setting('bcr.photo')||'/watermarked','{"mime":"image/webp","bytes":50}'),
 -- Vignette exigée depuis 12, sans effet avant.
 ('bcr-previews',current_setting('bcr.photo')||'/thumb','{"mime":"image/webp","bytes":20}');
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.photo')::uuid)->>'state'='uploaded','confirmation');
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.photo')::uuid,'watermarked')->>'state'='ready','variante');
reset role;
-- Le connecteur staging envoie le script en un seul message : statement_timestamp() y reste figé
-- au début. On recule la diffusion d'une seconde pour que la galerie la voie comme via HTTP.
update bcr_app.media_files set published_at=statement_timestamp()-interval '1 second'
  where media_id=current_setting('bcr.photo')::uuid and published_at is not null;
-- Relevé avant le changement de rôle : anon n'a aucun accès au schéma bcr_app.
select set_config('bcr.has14',(to_regclass('bcr_app.match_reports') is not null)::text,true);
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(jsonb_array_length(public.bcr_player_media_v1(pg_temp.pid(1))->'items')=1,'galerie publique');
select pg_temp.check_ok(public.bcr_player_media_v1(pg_temp.pid(3))#>>'{items,0,media_id}'=current_setting('bcr.photo'),'mineur visible sans autorisation');
select pg_temp.check_ok(not (public.bcr_player_media_v1(pg_temp.pid(1))->'items'->0 ?| array['author_id','sha256','path']),'aucun champ privé');
select pg_temp.check_ok(public.bcr_player_media_v1(pg_temp.pid(1),51)->>'code'='invalid_input','pagination');
do $$ begin
  begin perform public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,'{}'); raise exception 'Attribution anonyme';
  exception when insufficient_privilege then null; end;
  -- Depuis 14, les rencontres d'un tournoi sont publiques. Avant 14, elles exigent une session.
  if current_setting('bcr.has14')='true' then
    perform pg_temp.check_ok(jsonb_array_length(public.bcr_event_matches_v1(md5('t11')::uuid)->'items')=2,'rencontres publiques');
  else
    begin perform public.bcr_event_matches_v1(md5('t11')::uuid); raise exception 'Rencontres anonymes';
    exception when insufficient_privilege then null; end;
  end if;
end $$;
reset role;
set local role authenticated;

-- Retrait par le titulaire, puis interdiction de réattribuer.
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_media_untag_v1(current_setting('bcr.photo')::uuid,pg_temp.pid(1))->>'code'='role_denied','tiers');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_media_untag_v1(current_setting('bcr.photo')::uuid,pg_temp.pid(1))->>'removed'='true','retrait titulaire');
select pg_temp.check_ok(public.bcr_media_untag_v1(current_setting('bcr.photo')::uuid,pg_temp.pid(1))->>'removed'='true','retrait rejouable');
select pg_temp.check_ok(public.bcr_player_media_v1(pg_temp.pid(1))->'items'='[]'::jsonb,'retiré de la galerie');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,
  array[pg_temp.pid(1),pg_temp.pid(2)])->>'code'='player_unavailable','réattribution interdite');
select pg_temp.check_ok(public.bcr_my_media_v1()->'items'->0->'removed_players'=jsonb_build_array(pg_temp.pid(1)),'auteur informé');
-- Administrateur : retrait d'un nom et suspension.
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_media_untag_v1(current_setting('bcr.photo')::uuid,pg_temp.pid(2))->>'removed'='true','retrait admin');
select pg_temp.check_ok(public.bcr_admin_media_v1(current_setting('bcr.photo')::uuid,'suspend')->>'suspended'='true','suspension');
select pg_temp.check_ok(public.bcr_player_media_v1(pg_temp.pid(3))->'items'='[]'::jsonb,'suspendue invisible');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.photo')::uuid,true)->>'code'='role_denied','republication refusée');
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.photo')::uuid,array[pg_temp.pid(3)])->>'code'='role_denied','attribution suspendue');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_admin_media_v1(current_setting('bcr.photo')::uuid,'restore')->>'code'='role_denied','admin requis');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_admin_media_v1(current_setting('bcr.photo')::uuid,'restore')->>'suspended'='false','rétablissement');
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.photo')::uuid,true) @> '{"visible":true}','republication');
select pg_temp.check_ok(public.bcr_media_publish_v1(current_setting('bcr.photo')::uuid,false) @> '{"visible":false,"requested":false}','dépublication');

-- Proposition sur une fiche : un joueur obligatoire pour publier.
select set_config('bcr.prop',public.bcr_media_upload_v1('player','image/jpeg',10,pg_temp.pid(4),pg_temp.sha(2))->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_attribute_v1(current_setting('bcr.prop')::uuid,'{}')->>'code'='invalid_input','fiche ciblée sans joueur');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.media_attribution_log where media_id=current_setting('bcr.prop')::uuid)=1,'trace de la proposition');
select pg_temp.check_ok((select count(*) from bcr_app.media_attribution_log where media_id=current_setting('bcr.photo')::uuid
  and action in ('untag','suspend','restore'))=4,'décisions tracées');
-- Purge : les empreintes, retraits et traces disparaissent avec la photo.
update bcr_app.media_files set state='deleting',published_at=null,publish_requested_at=null where media_id=current_setting('bcr.photo')::uuid;
delete from facts;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.photo')::uuid)->>'state'='deleted','purge');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.media_hashes where media_id=current_setting('bcr.photo')::uuid)
  and not exists(select from bcr_app.media_tag_blocks where media_id=current_setting('bcr.photo')::uuid)
  and not exists(select from bcr_app.media_attribution_log where media_id=current_setting('bcr.photo')::uuid),'purge complète');
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname in ('bcr_media_attribute_v1','bcr_media_publish_v1',
   'bcr_media_untag_v1','bcr_admin_media_v1','bcr_my_media_v1','bcr_find_events_v1','bcr_event_matches_v1','bcr_player_media_v1','bcr_media_upload_v1')
 and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)) or (proname<>'bcr_player_media_v1' and has_function_privilege('anon',oid,'execute')
   -- Depuis 14, la recherche de tournois et leurs rencontres sont ouvertes aux invités.
   and not (proname in ('bcr_find_events_v1','bcr_event_matches_v1') and to_regclass('bcr_app.match_reports') is not null)))
),'privilèges et contexte SQL');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_app.media_tag_blocks','select')
  and not has_table_privilege('anon','bcr_app.media_attribution_log','select'),'tables privées');
select 'OK' as bcr_media_11;
rollback;
