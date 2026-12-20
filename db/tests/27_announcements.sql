-- En entier, en une transaction annulée. N'exige pas un staging vide : comptes, fiche et tournoi de test sont
-- fictifs et disparaissent au ROLLBACK. Exige l'absence d'annonce et d'administrateur réel (index d'unicité 07).
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('bcr_app.announcements') is null then raise exception 'Migration 27 requise'; end if;
 if exists(select from bcr_app.announcements) or exists(select from bcr_app.announcement_log)
    or exists(select from bcr_app.user_roles where role='admin')
    or exists(select from auth.users where id=any(array(select md5('bcr-27-'||i)::uuid from generate_series(1,4) i)))
    or not exists(select from bcr_sync.runs)
 then raise exception 'Aucune annonce, aucun administrateur ni compte de test 27 requis'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,service_role,anon;
grant usage on sequence failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then insert into pg_temp.failures(label) values(label); end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-27-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p27-'||i)::uuid $$;
create function pg_temp.tid(i int) returns uuid language sql immutable as $$ select md5('t27-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;
create function pg_temp.titles(j jsonb) returns text language sql immutable as $$
  select string_agg(x->>'title',',' order by o) from jsonb_array_elements(j->'items') with ordinality t(x,o) $$;
create temporary table ids(k text primary key,id uuid,rev int);
grant select,insert,update on ids to authenticated;
create function pg_temp.keep(p_k text,r jsonb) returns jsonb language plpgsql as $$
begin
  if r->>'ok'='true' then
    insert into pg_temp.ids values(p_k,(r->'announcement'->>'id')::uuid,(r->'announcement'->>'revision')::int)
    on conflict(k) do update set id=excluded.id,rev=excluded.rev;
  end if;
  return r;
end $$;
create function pg_temp.id(k text) returns uuid language sql stable as $$ select id from pg_temp.ids where ids.k=$1 $$;
create function pg_temp.rev(k text) returns int language sql stable as $$ select rev from pg_temp.ids where ids.k=$1 $$;

-- Comptes : 1 administrateur, 2 athlète anglophone, 3 suspendu, 4 administrateur suspendu impossible (index) → athlète.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr27-'||i||'@example.invalid',now(),false from generate_series(1,4) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,4) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,4) i;
insert into bcr_app.account_settings(user_id,locale,age_band,blocked_at)
  select pg_temp.u(i),case when i=2 then 'en' else 'fr' end,'adult',case when i=3 then now() end from generate_series(1,4) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),(pg_temp.u(3),'athlete'),
  (pg_temp.u(4),'athlete');
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values(pg_temp.pid(1),'Joueur Vingtsept','member|ZZ992701');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
  values((select max(id) from bcr_sync.runs),pg_temp.tid(1),'ZZT27','test',current_date,current_date);

-- 1. Droits.
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_home_announcements_v1(text)','execute')
  and not has_function_privilege('anon','public.bcr_admin_announcements_v1(text,integer,integer)','execute')
  and not has_function_privilege('anon','public.bcr_admin_announcement_save_v1(jsonb,uuid,integer)','execute')
  and not has_function_privilege('anon','public.bcr_admin_announcement_state_v1(uuid,integer,text)','execute')
  and not has_function_privilege('anon','public.bcr_admin_announcement_log_v1(uuid)','execute'),'droits invités');
select pg_temp.check_ok(not has_function_privilege(r,'bcr_app.announcement_save(uuid,uuid,integer,jsonb)','execute')
  and not has_function_privilege(r,'bcr_app.announcement_state(uuid,uuid,integer,text)','execute')
  and not has_table_privilege(r,'bcr_app.announcements','select')
  and not has_table_privilege(r,'bcr_app.announcement_log','select'),'fermé '||r)
  from unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok((select bool_and(relrowsecurity) from pg_class
  where oid in ('bcr_app.announcements'::regclass,'bcr_app.announcement_log'::regclass)),'RLS');

-- 2. Accueil vide et refus d'administration.
set local role authenticated;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_home_announcements_v1() @> '{"ok":true,"locale":"fr","items":[]}','accueil vide');
select pg_temp.check_ok(public.bcr_home_announcements_v1('de')->>'code'='invalid_input','langue refusée');
select pg_temp.check_ok(public.bcr_admin_announcements_v1()->>'code'='role_denied','invité refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"X"}')->>'code'='role_denied','invité : écriture refusée');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"X"}')->>'code'='role_denied','athlète refusé');
select pg_temp.check_ok(public.bcr_admin_announcements_v1()->>'code'='role_denied','athlète : liste refusée');

-- 3. Création et validation (administrateur).
select pg_temp.login(1);
select pg_temp.check_ok(pg_temp.keep('a',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','  Bienvenue sur BCR  ',
  'title_en','Welcome to BCR','body_fr','Ligne 1'||E'\n'||'Ligne 2','body_en','Line','label_fr','NOUVEAU','label_en','NEW')))
  @> '{"ok":true,"announcement":{"state":"draft","title_fr":"Bienvenue sur BCR","revision":1,"live":false}}','création brouillon');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{}')->>'field'='title_fr','titre exigé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr',repeat('x',81)))->>'field'='title_fr','titre trop long');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','x','body_fr',repeat('x',281)))->>'field'='body_fr','texte trop long');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','x','label_fr',repeat('x',21)))->>'field'='label_fr','étiquette trop longue');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','a'||E'\t'||'b'))->>'field'='title_fr','contrôle refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":12}')->>'field'='title_fr','type refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","state":"published"}')->>'field'='state','clé inconnue');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","body_en":"y"}')->>'field'='title_en','anglais sans titre');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"url"}')->>'field'='link_target','lien incomplet');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"url","link_target":"http://a.b"}')->>'field'='link_target','http refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"url","link_target":"javascript:alert(1)"}')->>'field'='link_target','javascript refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"ftp","link_target":"x"}')->>'field'='link_kind','type de lien refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"player","link_target":"BCR-inconnu"}')->>'code'='link_unavailable','fiche inconnue');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","link_kind":"event","link_target":"pas-un-uuid"}')->>'field'='link_target','tournoi mal formé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','x','link_kind','event','link_target',gen_random_uuid()))->>'code'='link_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","pin":0}')->>'field'='pin','rang refusé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","starts_at":"2027-01-02","ends_at":"2027-01-01"}')->>'field'='ends_at','fin avant début');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"title_fr":"x","starts_at":"pas une date"}')->>'field'='starts_at','date refusée');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('[]')->>'code'='invalid_input','objet exigé');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1(null)->>'code'='invalid_input','champs nuls');

-- Autres annonces : B épinglée avec lien fiche, C programmée, D expirée par la suite, E lien tournoi, F lien web.
select pg_temp.keep('b',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Épinglée','pin',1,
  'link_kind','player','link_target',pg_temp.pid(1))));
select pg_temp.keep('c',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Programmée',
  'starts_at',statement_timestamp()+interval '1 day')));
select pg_temp.keep('d',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Expire',
  'starts_at',statement_timestamp()-interval '2 day','ends_at',statement_timestamp()+interval '1 hour')));
select pg_temp.keep('e',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Tournoi',
  'starts_at',statement_timestamp()-interval '1 day','link_kind','event','link_target',pg_temp.tid(1))));
select pg_temp.keep('f',public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Web',
  'starts_at',statement_timestamp()-interval '3 day','link_kind','url','link_target','https://badmintoncanada.ca/x?y=1')));
select pg_temp.check_ok((select count(*) from pg_temp.ids)=6,'six annonces créées');

-- 4. Modification versionnée.
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"body_en":null}',pg_temp.id('a'),99)->>'code'='conflict','révision périmée');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"body_en":null}',pg_temp.id('a'))->>'code'='conflict','révision absente');
select pg_temp.check_ok(public.bcr_admin_announcement_save_v1('{"body_en":null}',gen_random_uuid(),1)->>'code'='not_found','annonce inconnue');
select pg_temp.check_ok(pg_temp.keep('a',public.bcr_admin_announcement_save_v1('{"body_en":null,"label_en":null}',pg_temp.id('a'),pg_temp.rev('a')))
  @> '{"ok":true,"announcement":{"revision":2,"body_en":null,"title_en":"Welcome to BCR","body_fr":"Ligne 1\nLigne 2"}}','modification partielle');

-- 5. Publication.
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('a'),pg_temp.rev('a'),'launch')->>'code'='invalid_input','action inconnue');
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('a'),1,'publish')->>'code'='conflict','publication périmée');
select pg_temp.check_ok(bool_and(pg_temp.keep(k,public.bcr_admin_announcement_state_v1(pg_temp.id(k),pg_temp.rev(k),'publish'))->>'ok'='true'),'publication')
  from unnest(array['a','b','c','d','e','f']) k;
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.announcements where state='published' and published_at is not null)=6,'six publiées');
set local role authenticated;

-- 6. Lecture de l'accueil : invités, langue, ordre, programmation, liens.
select pg_temp.guest();
select pg_temp.check_ok(pg_temp.titles(public.bcr_home_announcements_v1())='Épinglée,Bienvenue sur BCR,Tournoi,Expire,Web','ordre et programmation');
select pg_temp.check_ok(public.bcr_home_announcements_v1()->'items'->1 @> '{"title":"Bienvenue sur BCR","body":"Ligne 1\nLigne 2","label":"NOUVEAU","locale":"fr","link":null,"pinned":false}','annonce française');
select pg_temp.check_ok(public.bcr_home_announcements_v1('en')->'items'->1 @> '{"title":"Welcome to BCR","body":null,"label":null,"locale":"en"}','annonce anglaise');
select pg_temp.check_ok(public.bcr_home_announcements_v1('en')->'items'->0 @> '{"title":"Épinglée","locale":"fr","pinned":true}','repli français');
select pg_temp.check_ok(public.bcr_home_announcements_v1()->'items'->0->'link'=jsonb_build_object('kind','player','target',pg_temp.pid(1)),'lien fiche');
select pg_temp.check_ok(public.bcr_home_announcements_v1()->'items'->2->'link'=jsonb_build_object('kind','event','target',pg_temp.tid(1)),'lien tournoi');
select pg_temp.check_ok(public.bcr_home_announcements_v1()->'items'->4->'link'@>'{"kind":"url"}','lien web');
select pg_temp.check_ok(not (public.bcr_home_announcements_v1()::text ~ '(revision|created_by|updated_by|state|ZZ992701)'),'aucun champ interne');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_home_announcements_v1()->>'locale'='en','langue du compte');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_home_announcements_v1()->>'locale'='fr' and jsonb_array_length(public.bcr_home_announcements_v1()->'items')=5,'compte suspendu : lecture invité');

-- Fiche rendue privée : le lien disparaît, l'annonce reste.
reset role;
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(1),false)
  on conflict(id_bcr) do update set is_public=false;
set local role authenticated;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_home_announcements_v1()->'items'->0 @> '{"title":"Épinglée","link":null}','lien fiche privée retiré');

-- Fin de diffusion et plafond de 10.
reset role;
update bcr_app.announcements set ends_at=statement_timestamp() where announcement_id=pg_temp.id('d');
set local role authenticated;
select pg_temp.check_ok(pg_temp.titles(public.bcr_home_announcements_v1())='Épinglée,Bienvenue sur BCR,Tournoi,Web','fin exclue');
select pg_temp.login(1);
select pg_temp.check_ok(bool_and(public.bcr_admin_announcement_state_v1((r->'announcement'->>'id')::uuid,1,'publish')->>'ok'='true'),'douze de plus')
  from (select public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Lot '||i,
    'starts_at',statement_timestamp()-make_interval(days=>10+i))) r from generate_series(1,12) i) x;
select pg_temp.check_ok(jsonb_array_length(public.bcr_home_announcements_v1()->'items')=10,'plafond de 10');

-- 7. Administration : liste, filtres, retrait, archive, suppression, historique.
select pg_temp.check_ok(public.bcr_admin_announcements_v1() @> '{"ok":true,"total":18,"home_limit":10}','liste complète');
select pg_temp.check_ok((public.bcr_admin_announcements_v1('live')->>'total')::int=16,'filtre en ligne');
select pg_temp.check_ok(public.bcr_admin_announcements_v1('draft')->>'total'='0','filtre brouillon');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_announcements_v1(null,5,15)->'items')=3,'pagination');
select pg_temp.check_ok(public.bcr_admin_announcements_v1('x')->>'code'='invalid_input','filtre refusé');
select pg_temp.check_ok(public.bcr_admin_announcements_v1(null,0)->>'code'='invalid_input','limite refusée');
select pg_temp.check_ok(pg_temp.keep('a',public.bcr_admin_announcement_state_v1(pg_temp.id('a'),pg_temp.rev('a'),'unpublish'))
  @> '{"announcement":{"state":"draft","live":false}}','retour en brouillon');
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('a'),pg_temp.rev('a'),'delete')->>'code'='delete_denied','suppression après publication refusée');
select pg_temp.check_ok(pg_temp.keep('a',public.bcr_admin_announcement_state_v1(pg_temp.id('a'),pg_temp.rev('a'),'archive'))
  @> '{"announcement":{"state":"archived"}}','archive');
select pg_temp.check_ok(public.bcr_home_announcements_v1()::text !~ 'Bienvenue','archivée masquée');
select pg_temp.keep('g',public.bcr_admin_announcement_save_v1('{"title_fr":"Brouillon"}'));
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('g'),pg_temp.rev('g'),'delete')->>'ok'='true','suppression brouillon');
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('g'),1,'delete')->>'code'='not_found','déjà supprimée');
reset role;
update bcr_app.announcements set ends_at=statement_timestamp()-interval '1 minute',starts_at=statement_timestamp()-interval '1 hour'
  where announcement_id=pg_temp.id('c');
update bcr_app.announcements set state='draft' where announcement_id=pg_temp.id('c');
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_admin_announcement_state_v1(pg_temp.id('c'),pg_temp.rev('c'),'publish')->>'field'='ends_at','publier expirée refusé');
select pg_temp.check_ok((select string_agg(x->>'action',',' order by o) from jsonb_array_elements(public.bcr_admin_announcement_log_v1(pg_temp.id('a'))->'items')
  with ordinality t(x,o))='archive,unpublish,publish,update,create','historique');
select pg_temp.check_ok(public.bcr_admin_announcement_log_v1(pg_temp.id('a'))->'items'->0->>'actor'=pg_temp.u(1)::text,'auteur journalisé');
reset role;
select pg_temp.check_ok(exists(select from bcr_app.announcement_log where announcement_id=pg_temp.id('g') and action='delete'),'suppression journalisée');

-- 8. Publication depuis l'éditeur SQL (rôle propriétaire, sans session).
select pg_temp.check_ok(pg_temp.keep('h',bcr_app.announcement_save(null,null,null,'{"title_fr":"Depuis SQL","starts_at":"2026-01-01T00:00:00Z"}'))->>'ok'='true','éditeur SQL : création');
select pg_temp.check_ok(bcr_app.announcement_state(null,pg_temp.id('h'),1,'publish') @> '{"ok":true,"announcement":{"live":true}}','éditeur SQL : publication');

-- 9. Plan de lecture : index partiel utilisable.
select pg_temp.check_ok(exists(select from pg_indexes where indexname='announcements_live'),'index accueil');

do $$ begin
 if exists(select from pg_temp.failures) then
  raise exception 'Échecs : %',(select string_agg(label,' | ' order by n) from pg_temp.failures);
 end if;
end $$;
select 'Suite 27 réussie' as resultat;
rollback;
