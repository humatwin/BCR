-- En entier, en une transaction annulée. Comptes fictifs, disparus au ROLLBACK ; données sportives réelles en lecture.
-- Exige 45, aucune édition du Journal et des matchs validés en novembre 2026.
begin;
set local statement_timeout='180s';
do $$ begin
 if to_regprocedure('bcr_app.journal_announce()') is null then raise exception 'Migration 45 requise'; end if;
 if exists(select from bcr_app.journal_editions) then raise exception 'Aucune édition requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-45-'||i)::uuid from generate_series(1,3) i)))
 then raise exception 'Comptes de test 45 déjà présents'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-45-'||i)::uuid $$;
create function pg_temp.login(i int, aal text) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal',aal,'session_id',pg_temp.u(i+100))::text,true);
end $$;
create temporary table k(name text primary key,v jsonb);
create function pg_temp.keep(n text,v jsonb) returns jsonb language sql as $$
  insert into pg_temp.k values(n,v) on conflict(name) do update set v=excluded.v returning v $$;
create function pg_temp.g(n text) returns jsonb language sql stable as $$ select v from pg_temp.k where name=n $$;
create function pg_temp.inbox(i int) returns setof bcr_app.notifications language sql stable as $$
  select * from bcr_app.notifications where user_id=pg_temp.u(i) and category='journal' $$;

-- Comptes : 1 administrateur, 2 titulaire d'une fiche en couverture, 3 athlète absent du journal.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr45-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,3) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),(pg_temp.u(3),'athlete');

-- Catégorie et réglages.
select pg_temp.check_ok(bcr_app.notification_category('journal')->>'fr'='Journal BCR','catégorie');
select pg_temp.check_ok(bcr_app.notification_category('photo') is not null and bcr_app.notification_category('nope') is null,'autres catégories intactes');
select pg_temp.login(3,'aal1');
select pg_temp.check_ok(exists(select from jsonb_array_elements(public.bcr_notification_settings_v1()->'categories') c
  where c->>'code'='journal' and (c->>'push')::boolean and not (c->>'email')::boolean),'réglage visible, push par défaut');
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('journal',false,null)->>'ok'='true','réglage modifiable');
select pg_temp.check_ok(public.bcr_notification_settings_set_v1('journal',true,null)->>'ok'='true','réglage rétabli');
select pg_temp.check_ok(bcr_app.notification_text('photo','{"count":2}')->'title'->>'fr'='Nouvelles photos','textes de 21 intacts');
select pg_temp.check_ok(not has_function_privilege(r,'bcr_app.journal_announce()','execute'),'tâche fermée à '||r)
  from unnest(array['anon','authenticated']) r;
select pg_temp.check_ok(exists(select from cron.job where jobname='bcr-staging-journal' and schedule='*/5 * * * *'),'tâche planifiée');

-- Édition de novembre parue il y a une minute, couverture sur la fiche du compte 2.
select pg_temp.login(1,'aal2');
select pg_temp.keep('id',public.bcr_admin_journal_generate_v1('2026-11-01')->'edition'->'id');
create function pg_temp.id() returns uuid language sql stable as $$ select (pg_temp.g('id')#>>'{}')::uuid $$;
create function pg_temp.rev() returns int language sql stable as $$ select revision from bcr_app.journal_editions where edition_id=pg_temp.id() $$;
select pg_temp.keep('p',(select m->'players'->0->'id_bcr' from bcr_app.journal_editions e, jsonb_array_elements(e.content->'mentions') m
  where m->>'id'='mention:most_active:1'));
insert into bcr_app.player_claims(user_id,id_bcr,status,email_hash) values(pg_temp.u(2),pg_temp.g('p')#>>'{}','linked',bcr_app.mail_key(pg_temp.u(2)));
select pg_temp.check_ok(pg_temp.u(2) in (select bcr_app.notification_owners(pg_temp.g('p')#>>'{}')),'compte 2 titulaire');
select public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),jsonb_build_object('cover_player',pg_temp.g('p'),
  'publish_at',statement_timestamp()-interval '1 minute'));

-- Programmée mais pas encore parue : rien.
update bcr_app.journal_editions set publish_at=statement_timestamp()+interval '1 hour' where edition_id=pg_temp.id();
select public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'schedule');
select pg_temp.check_ok(bcr_app.journal_announce()=jsonb_build_object('featured',0,'others',0)
  and not exists(select from bcr_app.notifications where category='journal'),'rien avant parution');
update bcr_app.journal_editions set publish_at=statement_timestamp()-interval '1 minute' where edition_id=pg_temp.id();

-- Phase 1 : titulaires présents dans l'édition.
select pg_temp.keep('a1',bcr_app.journal_announce());
select pg_temp.check_ok((pg_temp.g('a1')->>'featured')::int>=1 and (pg_temp.g('a1')->>'others')::int=0,'phase 1');
select pg_temp.check_ok((select count(*) from pg_temp.inbox(2))=1 and (select count(*) from pg_temp.inbox(3))=0,'titulaire d''abord');
select pg_temp.check_ok((select bcr_app.notification_text(category,payload)->'title'->>'fr' from pg_temp.inbox(2))='Tu es dans le Journal'
  and (select bcr_app.notification_text(category,payload)->'body'->>'fr' from pg_temp.inbox(2))
    ='Tu figures dans le Journal BCR de novembre. Découvre-le avant tout le monde !','texte titulaire');
select pg_temp.check_ok((select payload from pg_temp.inbox(2))='{"month":"2026-11-01","in_journal":true}','charge utile sans nom');
select pg_temp.check_ok(exists(select from bcr_app.notification_deliveries d join pg_temp.inbox(2) n using(notification_id)
  where d.channel='push' and d.state='queued'),'push en file');
select pg_temp.check_ok(bcr_app.journal_announce()=jsonb_build_object('featured',0,'others',0),'attente de 15 minutes');

-- Phase 2 : tous les autres, une seule fois.
update bcr_app.journal_editions set announced_featured_at=statement_timestamp()-interval '16 minutes' where edition_id=pg_temp.id();
select pg_temp.keep('a2',bcr_app.journal_announce());
select pg_temp.check_ok((pg_temp.g('a2')->>'others')::int>=2,'phase 2');
select pg_temp.check_ok((select count(*) from pg_temp.inbox(2))=1 and (select count(*) from pg_temp.inbox(3))=1
  and (select count(*) from pg_temp.inbox(1))=1,'une seule par compte');
select pg_temp.check_ok((select bcr_app.notification_text(category,payload)->'title'->>'fr' from pg_temp.inbox(3))='Le Journal BCR est paru','texte général');
select pg_temp.check_ok(bcr_app.journal_announce()=jsonb_build_object('featured',0,'others',0),'terminé');
select pg_temp.check_ok(public.bcr_admin_journal_get_v1(pg_temp.id())->'edition'->'announced'->>'all_at' is not null,'état visible dans le site');

-- Retirée puis reprogrammée : aucune nouvelle notification (clé par mois).
select public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'withdraw');
select public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'restore');
update bcr_app.journal_editions set announced_featured_at=null,announced_all_at=null where edition_id=pg_temp.id();
select public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'schedule');
select bcr_app.journal_announce();
update bcr_app.journal_editions set announced_featured_at=statement_timestamp()-interval '16 minutes' where edition_id=pg_temp.id();
select bcr_app.journal_announce();
select pg_temp.check_ok((select count(*) from pg_temp.inbox(2))=1 and (select count(*) from pg_temp.inbox(3))=1,'pas de doublon après reprogrammation');

-- Parue depuis plus de 3 jours : pas de rattrapage.
update bcr_app.journal_editions set announced_featured_at=null,announced_all_at=null,publish_at=statement_timestamp()-interval '4 days'
  where edition_id=pg_temp.id();
select pg_temp.check_ok(bcr_app.journal_announce()=jsonb_build_object('featured',0,'others',0),'pas de rattrapage');

-- Retirée avant l'envoi : rien.
update bcr_app.journal_editions set publish_at=statement_timestamp()-interval '1 minute',state='withdrawn',withdrawn_at=statement_timestamp()
  where edition_id=pg_temp.id();
select pg_temp.check_ok(bcr_app.journal_announce()=jsonb_build_object('featured',0,'others',0),'retirée : rien');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 45 ÉCHEC : %',f; end if;
end $$;
select 'OK' as result;
rollback;
