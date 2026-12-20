-- Suite 40, en une transaction annulée. Comptes fictifs seulement, disparus au ROLLBACK.
-- Exige qu'aucun live ne soit ouvert sur le staging (sinon la création est refusée, comme prévu).
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('bcr_app.lives') is null then raise exception 'Migration 40 requise'; end if;
 if exists(select from bcr_app.lives where status<>'ended') then raise exception 'Un live est ouvert sur le staging'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-40-'||i)::uuid from generate_series(1,2) i)))
 then raise exception 'Comptes de test 40 déjà présents'; end if;
end $$;
create temporary table failures(n serial,label text);
create temporary table ids(k text primary key,v uuid);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-40-'||i)::uuid $$;
create function pg_temp.login(i int, aal text) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal',aal,'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.live() returns uuid language sql as $$ select v from pg_temp.ids where k='live' $$;
create function pg_temp.rev() returns integer language sql as $$ select revision from bcr_app.lives where live_id=pg_temp.live() $$;

-- Comptes : 1 administrateur, 2 athlète.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr40-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete');

-- 1. Droits.
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_live_v1()','execute'),'lecture publique anon');
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_admin_live_save_v1(uuid,integer,jsonb)','execute'),'écriture refusée à anon');
select pg_temp.check_ok(not has_table_privilege('authenticated','bcr_app.lives','select'),'table fermée');

-- 2. Identifiants YouTube.
select pg_temp.check_ok(bcr_app.youtube_id('dQw4w9WgXcQ')='dQw4w9WgXcQ','id nu');
select pg_temp.check_ok(bcr_app.youtube_id('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3')='dQw4w9WgXcQ','watch');
select pg_temp.check_ok(bcr_app.youtube_id('https://youtube.com/live/dQw4w9WgXcQ?si=x')='dQw4w9WgXcQ','live');
select pg_temp.check_ok(bcr_app.youtube_id('https://youtu.be/dQw4w9WgXcQ')='dQw4w9WgXcQ','youtu.be');
select pg_temp.check_ok(bcr_app.youtube_id('https://evil.example/watch?v=dQw4w9WgXcQ') is null,'autre domaine refusé');
select pg_temp.check_ok(bcr_app.youtube_id('http://youtu.be/dQw4w9WgXcQ') is null,'http refusé');

-- 3. Refus hors administrateur en 2FA.
select pg_temp.login(1,'aal1');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B"}')->>'code'='role_denied','aal1 refusé');
select pg_temp.login(2,'aal2');
select pg_temp.check_ok(public.bcr_admin_lives_v1()->>'code'='role_denied','athlète refusé');

-- 4. Création, validation champ par champ.
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A"}')->>'field'='player_b','joueur B requis');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B","youtube":"https://x.example"}')->>'field'='youtube','adresse YouTube invalide');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B","score_a":31}')->>'field'='score_a','score borné');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B","color":1}')->>'field'='color','champ inconnu');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B","status":"ended"}')->>'field'='status','création terminée refusée');
insert into pg_temp.ids select 'live',(r->'live'->>'id')::uuid from (select public.bcr_admin_live_save_v1(null,null,
  '{"title":"Finale BCR","player_a":"Dupont / Roy","player_b":"Tremblay / Côté","youtube":"https://youtu.be/dQw4w9WgXcQ"}') r) x
  where r->>'ok'='true';
select pg_temp.check_ok(pg_temp.live() is not null,'création');
select pg_temp.check_ok((select status='scheduled' and youtube_id='dQw4w9WgXcQ' and score_a=0 and revision=0 and started_at is null
  from bcr_app.lives where live_id=pg_temp.live()),'état initial');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t","player_a":"A","player_b":"B"}')->>'code'='already_open','un seul live ouvert');

-- 5. Lecture publique (invité).
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_live_v1()->'live'->>'player_b'='Tremblay / Côté','lecture invité');
select pg_temp.check_ok(public.bcr_admin_lives_v1()->>'code'='role_denied','invité refusé en admin');

-- 6. Score, révision, conflit, passage en direct.
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),0,'{"status":"live","score_a":1,"server":"a"}')->'live'->>'revision'='1','point et début');
select pg_temp.check_ok((select started_at is not null from bcr_app.lives where live_id=pg_temp.live()),'début horodaté');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),0,'{"score_a":2}')->>'code'='conflict','révision périmée');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),pg_temp.rev(),'{"status":"scheduled"}')->>'field'='status','retour en programmé refusé');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),pg_temp.rev(),'{"server":"c"}')->>'field'='server','serveur invalide');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),pg_temp.rev(),'{"youtube":null,"board":false}')->'live'->>'youtube_id' is null,'vidéo retirée');
select pg_temp.check_ok(public.bcr_live_v1()->'live'->>'board'='false','tableau masqué visible');

-- 7. Fin du live : fermé, invisible au public, plus modifiable.
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),pg_temp.rev(),'{"status":"ended"}')->>'ok'='true','fin');
select pg_temp.check_ok(public.bcr_live_v1()->'live'='null'::jsonb,'public : aucun live');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(pg_temp.live(),pg_temp.rev(),'{"score_a":3}')->>'code'='live_ended','terminé figé');
select pg_temp.check_ok(public.bcr_admin_lives_v1()->'recent'->0->>'id'=pg_temp.live()::text,'historique admin');
select pg_temp.check_ok(public.bcr_admin_live_save_v1(null,null,'{"title":"t2","player_a":"A","player_b":"B"}')->>'ok'='true','nouveau live après la fin');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'bcr_live_40 ÉCHEC : %',f; end if;
  raise notice 'bcr_live_40 = OK';
end $$;
select 'bcr_live_40 = OK' as result, (select count(*) from pg_temp.failures) as failures;
rollback;
