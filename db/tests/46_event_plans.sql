-- En entier, en une transaction annulée. Comptes fictifs, disparus au ROLLBACK ; calendrier réel en lecture.
begin;
set local statement_timeout='120s';
do $$ begin
 if to_regclass('bcr_app.event_plans') is null then raise exception 'Migration 46 requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-46-'||i)::uuid from generate_series(1,3) i)))
 then raise exception 'Comptes de test 46 déjà présents'; end if;
end $$;
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-46-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal','aal1','session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;
create function pg_temp.home() returns jsonb language sql as $$ select public.bcr_home_events_v1() $$;
create function pg_temp.has(h jsonb,e uuid,src text) returns boolean language sql immutable as $$
  select exists(select from jsonb_array_elements(h->'items') i where i->>'id'=e::text and (src is null or i->>'source'=src)) $$;

-- Tournois réels par état (dates de Montréal).
create temporary table ev as
  select tid,(bcr_app.event_info(tid))->>'state' state,starts_on from (select distinct tid,starts_on from bcr_sync.tournaments) t;
create function pg_temp.pick(s text,n int default 1) returns uuid language sql stable as $$
  select tid from pg_temp.ev where state=s order by starts_on,tid offset n-1 limit 1 $$;
do $$ begin
 if pg_temp.pick('upcoming',2) is null or pg_temp.pick('finished') is null then raise exception 'Calendrier insuffisant'; end if;
end $$;

-- Comptes : 1 et 2 athlètes, 3 suspendu.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr46-'||i||'@example.invalid',now(),false from generate_series(1,3) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,3) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,3) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,3) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from generate_series(1,3) i;
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(3);

-- Droits.
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.event_plans','select'),'table fermée à '||r)
  from unnest(array['anon','authenticated']) r;
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_home_events_v1()','execute')
  and has_function_privilege('authenticated','public.bcr_event_plan_set_v1(uuid,boolean)','execute'),'RPC réservées aux sessions');
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_home_events_v1()->>'code'='session_required','invité refusé');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'))->>'ok'='false'
  and not exists(select from bcr_app.event_plans where user_id=pg_temp.u(3)),'compte suspendu refusé');

-- Enregistrer, répéter, lire.
select pg_temp.login(1);
select pg_temp.check_ok(pg_temp.home()->'items'='[]' or not pg_temp.has(pg_temp.home(),pg_temp.pick('upcoming'),'plan'),'accueil vide au départ');
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'))->>'going'='true','j''y participe');
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'),true)->>'ok'='true'
  and (select count(*) from bcr_app.event_plans where user_id=pg_temp.u(1))=1,'répétition sans doublon');
select pg_temp.check_ok(public.bcr_event_plan_v1(pg_temp.pick('upcoming'))->>'going'='true'
  and public.bcr_event_plan_v1(pg_temp.pick('upcoming',2))->>'going'='false','état du bouton');
select pg_temp.check_ok(pg_temp.has(pg_temp.home(),pg_temp.pick('upcoming'),'plan'),'rappel sur l''accueil');
select pg_temp.check_ok((select i->'label'->>'fr' from jsonb_array_elements(pg_temp.home()->'items') i where i->>'id'=pg_temp.pick('upcoming')::text)
  =bcr_app.event_reminder_label((select starts_on from pg_temp.ev where tid=pg_temp.pick('upcoming')),null,
    (statement_timestamp() at time zone 'America/Toronto')::date)->>'fr','libellé du rappel');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(pg_temp.home()->'items') i
  where i->'links'->>'tournament' is null or i->>'title' is null),'fiche du tournoi complète');
select pg_temp.login(2);
select pg_temp.check_ok(not pg_temp.has(pg_temp.home(),pg_temp.pick('upcoming'),'plan'),'propre au compte');

-- Refus.
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('finished'))->>'code'='event_finished','tournoi terminé');
select pg_temp.check_ok(public.bcr_event_plan_set_v1(gen_random_uuid())->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_event_plan_set_v1(null)->>'code'='invalid_input'
  and public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'),null)->>'code'='invalid_input','paramètres nuls');

-- Fin du tournoi : le rappel disparaît sans action.
insert into bcr_app.event_plans(user_id,tid) values(pg_temp.u(1),pg_temp.pick('finished'));
select pg_temp.check_ok(not pg_temp.has(pg_temp.home(),pg_temp.pick('finished'),null),'terminé masqué');

-- Retrait.
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'),false)->>'going'='false','retrait');
select pg_temp.check_ok(not pg_temp.has(pg_temp.home(),pg_temp.pick('upcoming'),null),'retrait : plus de rappel');
select pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming'),false)->>'ok'='true','retrait répété');

-- Plafond de 50 tournois à venir (seulement si le calendrier en a au moins 51).
do $$ begin
 if pg_temp.pick('upcoming',51) is not null then
   insert into bcr_app.event_plans(user_id,tid) select pg_temp.u(1),tid from pg_temp.ev where state='upcoming' order by starts_on,tid limit 50;
   perform pg_temp.check_ok(public.bcr_event_plan_set_v1(pg_temp.pick('upcoming',51))->>'code'='plans_full','plafond de 50');
 end if;
end $$;

-- Tournoi en cours où une fiche du compte 2 a un match publié : rappel sans action (si le calendrier en a un).
create temporary table playing as
  select p.id_bcr,p.tournoi from bcr_actif.participations p join pg_temp.ev e on e.tid=p.tournoi and e.state='ongoing'
  where p.jour>=(statement_timestamp() at time zone 'America/Toronto')::date-7 limit 1;
insert into bcr_app.player_claims(user_id,id_bcr,status,email_hash)
  select pg_temp.u(2),id_bcr,'linked',bcr_app.mail_key(pg_temp.u(2)) from playing;
select pg_temp.login(2);
select pg_temp.check_ok(not exists(select from playing) or pg_temp.has(pg_temp.home(),(select tournoi from playing),'playing'),'en cours, match publié');

-- Libellés.
select pg_temp.check_ok(bcr_app.event_reminder_label('2026-12-25','2026-12-27','2026-12-20')->>'fr'='Dans 5 jours'
  and bcr_app.event_reminder_label('2026-12-21','2026-12-21','2026-12-20')->>'fr'='Demain'
  and bcr_app.event_reminder_label('2026-12-20','2026-12-21','2026-12-20')->>'fr'='Aujourd''hui'
  and bcr_app.event_reminder_label('2026-12-19','2026-12-21','2026-12-20')->>'fr'='En cours, jour 2'
  and bcr_app.event_reminder_label('2026-12-18','2026-12-20','2026-12-20')->>'fr'='En cours, jour 3'
  and bcr_app.event_reminder_label(null,null,'2026-12-20')->>'en'='Date to be confirmed','libellés');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 46 ÉCHEC : %',f; end if;
end $$;
select 'OK' as result,
  (select count(*) from pg_temp.ev where state='upcoming') a_venir,(select count(*) from playing) en_cours;
rollback;
