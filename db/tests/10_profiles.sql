-- En entier, sur staging vide seulement. Ni courriel, ni compte persistant.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts) or exists(select from bcr_app.media)
    or exists(select from bcr_app.profile_reviews) or exists(select from bcr_actif.reception)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from pg_trigger where tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass)
      and not tgisinternal)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$
 select md5('bcr-10-'||i)::uuid
$$;
create function pg_temp.player(i int) returns text language sql immutable as $$
 select 'BCR-'||pg_temp.u(i+200)
$$;
-- JWT simulés après le passage de la passerelle. Les métadonnées mensongères sont volontaires.
create function pg_temp.login(i int,device int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object(
    'sub',pg_temp.u(i),'role','authenticated','aal','aal2','session_id',pg_temp.u(device+100),
    'user_metadata',jsonb_build_object('admin',true,'name','Même Nom','member_no','QC0001',
        'id_bcr',pg_temp.player(1),'email','bcr1@example.invalid'))::text,true);
end $$;
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr'||i||'@example.invalid',case when i<>4 then now() end,false
  from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(case when i=7 then 1 else i end),now(),now()
  from generate_series(1,7) i;
set local search_path=pg_catalog,bcr_actif;
-- Avoid advancing the persistent identity sequences during a rollback test.
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
-- Organisateur reconnu : depuis 16, seule la cote v2 des tournois reconnus alimente la chronologie.
insert into bcr_sync.tournaments(batch,tid,title,organizer,date_raw,starts_on,ends_on)
values(-1,md5('fixture')::uuid,'Fixture','Badminton Québec','test','2024-01-01','2025-12-31');
insert into registre(id_bcr,nom,cle_interne)
select 'BCR-'||md5(i::text)::uuid,case when i<=2 then 'Same Name' else 'Test '||i end,
       'member|QC000'||i from generate_series(1,5) i;
create function pg_temp.pid(i int) returns text language sql immutable as $$
 select 'BCR-'||md5(i::text)::uuid
$$;
create function pg_temp.send(k int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',md5('fixture')::uuid,d,
 'ts-'||k,code,(select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 if pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,'2025-01-02','MD',array[3,1,2,4],'[[18,21],[21,15],[19,21]]')<>'intégré'
 or pg_temp.send(3,'2025-01-03','MS',array[2,1],'[[21,12],[21,13]]')<>'intégré'
 or pg_temp.send(4,'2025-01-03','MS',array[1,3],'[[21,18],[21,15]]')<>'intégré'
 then raise exception 'valid fixtures rejected'; end if;
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,
 'gagnant',vainqueur,'special',false,'membres',
 (select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
 from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
do $$ begin
 if bcr_stats.refresh_v1()<>4 then raise exception 'Jeu de données incomplet'; end if;
end $$;
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values
 (pg_temp.player(1),'Éloïse Jean-Pierre','member|QC00006'),
 (pg_temp.player(2),'Éloïse Jean-Pierre','local|A'),
 (pg_temp.player(3),'Autre Joueur','local|B');
insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band)
 select id,'fr',case when id=pg_temp.u(5) then 'minor' else 'adult' end from auth.users;
insert into bcr_app.user_roles(user_id,role)
 select id,'athlete' from auth.users where id<>pg_temp.u(6);
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(6),'parent'),(pg_temp.u(3),'admin');
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(jsonb_array_length(public.bcr_find_profiles_v1('Same')->'items')=2,'homonymes visibles');
select pg_temp.check_ok(public.bcr_profile_v1(pg_temp.player(2)) @> '{"kind":"competition","can_edit":false,"fields":{}}','fiche sans numéro');
select pg_temp.check_ok(not (public.bcr_profile_v1(pg_temp.pid(1)) ?| array['member','email','user_id','cle_interne']),'pas de coordonnées');
do $$ declare page jsonb; next_page jsonb; begin
  page:=public.bcr_profile_timeline_v1(pg_temp.pid(1),2);
  perform pg_temp.check_ok(page->>'next_offset'='2' and page#>>'{items,0,type}'='match','pagination des matchs');
  next_page:=public.bcr_profile_timeline_v1(pg_temp.pid(1),20,2,(page->>'snapshot')::timestamptz);
  perform pg_temp.check_ok(next_page->'items' @> '[{"type":"rating"}]','évolution de la cote');
  perform pg_temp.check_ok(public.bcr_profile_timeline_v1(pg_temp.pid(1),2,2,now()+interval '1 hour')->>'code'='conflict','instantané périmé');
  perform pg_temp.check_ok(public.bcr_profile_timeline_v1(pg_temp.player(3))->'items'='[]'::jsonb,'chronologie vide');
  begin perform public.bcr_claim_profile_v1('Same Name','QC0001'); raise exception 'Association anonyme';
  exception when insufficient_privilege then null; end;
  begin perform public.bcr_admin_profile_cases_v1(); raise exception 'Administration anonyme';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
select pg_temp.login(6,6);
select pg_temp.check_ok(public.bcr_amateur_create_v1('Parent Test')->>'code'='role_denied','parent');
select pg_temp.login(4,4);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC0001')->>'code'='role_denied','courriel non confirmé');
select pg_temp.login(1,1);
select set_config('bcr.amateur',public.bcr_amateur_create_v1('Mon Nom')->>'id_bcr',true);
select pg_temp.check_ok(public.bcr_amateur_create_v1('Different')->>'id_bcr'=current_setting('bcr.amateur'),'amateur sans doublon');
select pg_temp.check_ok(public.bcr_profile_v1(current_setting('bcr.amateur')) @> '{"kind":"amateur","ratings":[],"can_edit":true}','amateur sans cote inventée');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Autre Nom','QC0001')->>'code'='unavailable','mauvais nom');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC1')->>'code'='unavailable','zéros obligatoires');
select pg_temp.check_ok(public.bcr_claim_profile_v1('same name','qc0001')->>'id_bcr'=pg_temp.pid(1),'lien direct');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC0001')->>'status'='linked','même requête');
select pg_temp.check_ok(public.bcr_me_v1() @> jsonb_build_object('athlete_id',pg_temp.pid(1),
 'amateur_id',current_setting('bcr.amateur'),'association','linked'),'deux historiques séparés');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC0002')->>'code'='unavailable','un seul profil de compétition');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"name":"Autre","rating":2000}',0)->>'code'='invalid_input','nom et statistiques protégés');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"is_public":false}',0)->>'code'='invalid_input','aucun mode privé');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"instagram":"https://instagram.com.invalid/fake"}',0)->>'code'='invalid_input','lien externe');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"bio":"<b>oops</b>"}',0)->>'code'='invalid_input','balises interdites');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"bio":"Badminton","city":"Montréal","province":"QC","club":"Club test","hand":"right","disciplines":["mixed","singles"],"racket_brand":"Essai","racket_model":"M1","sponsors":["A","B"],"instagram":"https://instagram.com/test","tiktok":"https://www.tiktok.com/@test","youtube":"https://youtube.com/@test"}',0)->>'revision'='1','personnalisation');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"bio":"écraser"}',0)->>'code'='conflict','révision périmée');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"club":null}',1)->>'revision'='2','effacer un champ');
select set_config('bcr.avatar',public.bcr_media_upload_v1('avatar','image/jpeg',123)->>'media_id',true);
select set_config('bcr.cover',public.bcr_media_upload_v1('cover','image/webp',234)->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_upload_v1('cover','image/webp',234)->>'code'='storage_quota','une couverture');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),jsonb_build_object('cover',current_setting('bcr.cover')),2)->>'code'='invalid_input','média en attente');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.identity_verifications),'aucune preuve inventée');
update bcr_app.media_files set state='ready';
set local role authenticated;
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),jsonb_build_object('avatar',current_setting('bcr.avatar'),
 'cover',current_setting('bcr.cover')),2)->>'revision'='3','avatar et couverture');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.cover')::uuid)->>'path'=current_setting('bcr.cover')||'/cover','aperçu de couverture');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.cover')::uuid,true)->>'code'='role_denied','couverture non téléchargeable');
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC0001')->>'code'='unavailable','second courriel');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),'{"city":"Rome"}',3)->>'code'='role_denied','écriture tierce');
select pg_temp.check_ok(public.bcr_profile_v1(pg_temp.pid(1))#>>'{fields,city}'='Montréal' and
  not (public.bcr_profile_v1(pg_temp.pid(1))->'fields' ?| array['avatar','cover','club']),'vue publique contrôlée');
select set_config('bcr.dispute',public.bcr_request_profile_v1(pg_temp.pid(1))->>'case_id',true);
select pg_temp.check_ok(public.bcr_request_profile_v1(pg_temp.pid(1))->>'case_id'=current_setting('bcr.dispute'),'dossier unique');
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.dispute')::uuid,'approve',pg_temp.u(98))->>'code'='role_denied','pas de transfert client');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_metrics_v1()#>>'{profiles,claimed}'='1','mesure de l’association');
select set_config('bcr.previous',public.bcr_admin_profile_cases_v1()#>>'{items,0,active_case}',true);
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.dispute')::uuid,'approve',pg_temp.u(98))->>'code'='conflict','remplacement non confirmé');
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.dispute')::uuid,'approve',pg_temp.u(98),current_setting('bcr.previous')::uuid)->>'ok'='true','transfert');
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_me_v1()->>'athlete_id' is null and public.bcr_me_v1()->>'amateur_id'=current_setting('bcr.amateur'),'perte du seul lien transféré');
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_me_v1()->>'association'='approved' and public.bcr_profile_v1(pg_temp.pid(1))->'fields'='{}'::jsonb,'nouveau titulaire sans contenu précédent');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.pid(1),jsonb_build_object('cover',current_setting('bcr.cover')),0)->>'code'='invalid_input','couverture tierce');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.dispute')::uuid,'detach',pg_temp.u(97))->>'ok'='true','dissociation');
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Same Name','QC0001')->>'code'='unavailable','reprise interdite après dissociation');
select set_config('bcr.local',public.bcr_request_profile_v1(pg_temp.player(2))->>'case_id',true);
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.local')::uuid,'approve',pg_temp.u(96))->>'ok'='true','attribution sans numéro');
select pg_temp.login(5,5);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Eloise Jean Pierre','qc00006')->>'status'='linked','normalisation des accents');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.player(1),'{"city":"Montréal","bio":"Test"}',0)->>'ok'='true','mineur');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_profile_v1(pg_temp.player(1))->'fields'='{}'::jsonb,'données complémentaires du mineur masquées');
reset role;
update auth.users set email='nouveau@example.invalid' where id=pg_temp.u(2);
set local role authenticated;
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_me_v1()->>'athlete_id' is null,'changement de courriel');
select pg_temp.check_ok(public.bcr_update_profile_v1(pg_temp.player(2),'{"bio":"x"}',0)->>'code'='role_denied','adresse différente');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.profile_reviews)=4,'historique des décisions');
set local role authenticated;
select pg_temp.login(3,3);
select set_config('bcr.own',public.bcr_request_profile_v1(pg_temp.player(3))->>'case_id',true);
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.own')::uuid,'approve',pg_temp.u(88))->>'code'='role_denied','autoapprobation interdite');
select pg_temp.check_ok(public.bcr_admin_review_profile_v1(current_setting('bcr.own')::uuid,'reject',pg_temp.u(88))->>'ok'='true','rejet');
reset role;
update bcr_app.profile_limits set attempts=20,started=now() where user_id=pg_temp.u(3);
set local role authenticated;
select pg_temp.check_ok(public.bcr_amateur_create_v1('Autre Test')->>'code'='rate_limited','limite');
reset role;
select 'OK' as bcr_profiles_10;
rollback;
