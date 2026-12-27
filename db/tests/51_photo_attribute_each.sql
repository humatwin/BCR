-- Suite 51, en entier, en une transaction annulée. Photographes, fiches et photos fictifs.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regprocedure('public.bcr_media_attribute_each_v1(jsonb,uuid)') is null then raise exception 'Migration 51 requise'; end if;
 if exists(select from auth.users where id=md5('bcr-51-1')::uuid) then raise exception 'Compte de test 51 présent'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures to authenticated,anon;
grant usage on sequence pg_temp.failures_n_seq to authenticated,anon;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-51-'||i)::uuid $$;
create function pg_temp.m(i int) returns uuid language sql immutable as $$ select md5('bcr-51-media-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p51-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.players(i int) returns text[] language sql stable security definer as $$
  select coalesce(array_agg(id_bcr order by id_bcr),'{}') from bcr_app.media_players where media_id=pg_temp.m(i) $$;

-- Photographes 1 et 2. Fiches 1 à 4. Photos 1 à 4 du photographe 1, photo 5 du photographe 2.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr51-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.photographer_contracts(version,body) values('t51','Texte de test 51');
set local role authenticated;
select pg_temp.login(1); select pg_temp.check_ok(public.bcr_accept_contract_v1('t51',true)->>'ok'='true','contrat 1');
select pg_temp.login(2); select pg_temp.check_ok(public.bcr_accept_contract_v1('t51',true)->>'ok'='true','contrat 2');
reset role;
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur Cinquanteun '||chr(64+i),'member|ZZ9951'||lpad(i::text,2,'0') from generate_series(1,4) i;
insert into bcr_app.media(media_id,author_id,author_role,kind)
  select pg_temp.m(i),pg_temp.u(case when i=5 then 2 else 1 end),'photographer','photo' from generate_series(1,5) i;
insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at)
  select pg_temp.m(i),'portfolio','image/jpeg',1000,'ready',now()+interval '1 day' from generate_series(1,5) i;
-- Le titulaire de la fiche 4 a retiré son nom de la photo 3.
insert into bcr_app.media_tag_blocks(media_id,id_bcr,by_role) values(pg_temp.m(3),pg_temp.pid(4),'player');

select pg_temp.check_ok(has_function_privilege('authenticated','public.bcr_media_attribute_each_v1(jsonb,uuid)','execute')
  and not has_function_privilege('anon','public.bcr_media_attribute_each_v1(jsonb,uuid)','execute'),'droits');

set local role authenticated;
select pg_temp.login(1);
-- Une attribution différente par photo, en un appel.
select set_config('bcr51.r',public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1),'players',jsonb_build_array(pg_temp.pid(1))),
  jsonb_build_object('media',pg_temp.m(2),'players',jsonb_build_array(pg_temp.pid(2),pg_temp.pid(3))),
  jsonb_build_object('media',pg_temp.m(3),'players',jsonb_build_array(pg_temp.pid(4))),
  jsonb_build_object('media',pg_temp.m(4)),
  jsonb_build_object('media',pg_temp.m(5),'players',jsonb_build_array(pg_temp.pid(1)))))::text,true);
select pg_temp.check_ok((current_setting('bcr51.r')::jsonb->>'attributed')='3','trois photos attribuées');
select pg_temp.check_ok((current_setting('bcr51.r')::jsonb->'items'->2->>'code')='player_unavailable','nom retiré respecté');
select pg_temp.check_ok((current_setting('bcr51.r')::jsonb->'items'->4->>'code')='role_denied','photo d''un autre photographe');
select pg_temp.check_ok((current_setting('bcr51.r')::jsonb->'items'->1->'players')=jsonb_build_array(pg_temp.pid(2),pg_temp.pid(3)),'joueurs renvoyés');
reset role;
select pg_temp.check_ok(pg_temp.players(1)=array[pg_temp.pid(1)],'photo 1 : joueur 1 seulement');
select pg_temp.check_ok(pg_temp.players(2)=(select array_agg(x order by x) from unnest(array[pg_temp.pid(2),pg_temp.pid(3)]) x),'photo 2 : joueurs 2 et 3');
select pg_temp.check_ok(pg_temp.players(3)='{}' and pg_temp.players(4)='{}' and pg_temp.players(5)='{}','autres photos sans joueur');

-- Correction : la photo 1 passe au joueur 3 ; l'ancien joueur disparaît.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1),'players',jsonb_build_array(pg_temp.pid(3)))))->>'attributed'='1','correction');
reset role;
select pg_temp.check_ok(pg_temp.players(1)=array[pg_temp.pid(3)],'photo 1 corrigée');

-- Entrées refusées sans rien changer.
set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(null)->>'code'='invalid_input','vide');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1('[]')->>'code'='invalid_input','liste vide');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1('{"media":"x"}')->>'code'='invalid_input','pas une liste');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(jsonb_build_object('media','pas-un-uuid')))->>'code'='invalid_input','uuid invalide');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1)),jsonb_build_object('media',pg_temp.m(1))))->>'code'='invalid_input','photo en double');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1),'autre',1)))->>'code'='invalid_input','champ inconnu');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1),'players',jsonb_build_array(1))))->>'code'='invalid_input','joueur non texte');
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(
  (select jsonb_agg(jsonb_build_object('media',md5('x'||i)::uuid)) from generate_series(1,101) i))->>'code'='invalid_input','plus de 100');
-- Erreurs propres à une photo : les autres passent.
select set_config('bcr51.e',public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(2),'players',jsonb_build_array(pg_temp.pid(1),pg_temp.pid(2),pg_temp.pid(3),pg_temp.pid(4),'BCR-x')),
  jsonb_build_object('media',pg_temp.m(4),'players',jsonb_build_array('BCR-00000000-0000-4000-a000-000000000000')),
  jsonb_build_object('media',pg_temp.m(3),'day','2026-02-31','match','R1'),
  jsonb_build_object('media',pg_temp.m(1),'players',jsonb_build_array(pg_temp.pid(1),pg_temp.pid(2)))))::text,true);
select pg_temp.check_ok(current_setting('bcr51.e')::jsonb->'items'->0->>'code'='invalid_input','plus de 4 joueurs');
select pg_temp.check_ok(current_setting('bcr51.e')::jsonb->'items'->1->>'code'='player_unavailable','fiche inconnue');
select pg_temp.check_ok(current_setting('bcr51.e')::jsonb->'items'->2->>'code'='invalid_input','date impossible');
select pg_temp.check_ok(current_setting('bcr51.e')::jsonb->>'attributed'='1','une seule réussite');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_media_attribute_each_v1(jsonb_build_array(
  jsonb_build_object('media',pg_temp.m(1),'players','[]'::jsonb)))->'items'->0->>'code'='role_denied','photographe 2 sur photo 1');
reset role;
select pg_temp.check_ok(pg_temp.players(1)=(select array_agg(x order by x) from unnest(array[pg_temp.pid(1),pg_temp.pid(2)]) x)
  and pg_temp.players(2)=(select array_agg(x order by x) from unnest(array[pg_temp.pid(2),pg_temp.pid(3)]) x),'état final');
select pg_temp.check_ok(exists(select from bcr_app.media_attribution_log where media_id=pg_temp.m(1)),'correction journalisée');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 51 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
