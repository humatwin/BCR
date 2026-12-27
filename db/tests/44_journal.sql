-- En entier, en une transaction annulée. Comptes fictifs, disparus au ROLLBACK ; données sportives réelles en lecture.
-- Exige la migration 44, aucune édition existante et des matchs validés en novembre 2026.
begin;
set local statement_timeout='180s';
do $$ begin
 if to_regclass('bcr_app.journal_editions') is null then raise exception 'Migration 44 requise'; end if;
 if exists(select from bcr_app.journal_editions) then raise exception 'Aucune édition requise'; end if;
 if not exists(select from bcr_stats.seats_v1 where jour between '2026-11-01' and '2026-11-30') then raise exception 'Matchs de novembre requis'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-44-'||i)::uuid from generate_series(1,2) i)))
 then raise exception 'Comptes de test 44 déjà présents'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,anon;
grant usage on sequence failures_n_seq to authenticated,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-44-'||i)::uuid $$;
create function pg_temp.login(i int, aal text) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
   'aal',aal,'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;
create temporary table k(name text primary key,v jsonb);
grant select,insert,update on k to authenticated,anon;
create function pg_temp.keep(n text,v jsonb) returns jsonb language sql as $$
  insert into pg_temp.k values(n,v) on conflict(name) do update set v=excluded.v returning v $$;
create function pg_temp.g(n text) returns jsonb language sql stable as $$ select v from pg_temp.k where name=n $$;

-- Comptes : 1 administrateur, 2 athlète.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr44-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete');

-- Droits : tables fermées, fonctions internes fermées, administration réservée à la 2FA.
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.journal_editions','select')
  and not has_table_privilege(r,'bcr_app.journal_log','select')
  and not has_function_privilege(r,'bcr_app.journal_mentions(date)','execute')
  and not has_function_privilege(r,'bcr_app.journal_visible(bcr_app.journal_editions)','execute'),'fermé '||r)
  from unnest(array['anon','authenticated']) r;
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_admin_journal_generate_v1(date,integer)','execute'),'admin fermé à anon');
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_journal_home_v1()','execute')
  and has_function_privilege('anon','public.bcr_journal_personal_v1(date,text)','execute'),'lectures ouvertes à anon');
select pg_temp.login(2,'aal2');
select pg_temp.check_ok(public.bcr_admin_journal_v1(10,0)->>'code'='role_denied','athlète refusé');
select pg_temp.login(1,'aal1');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2026-11-01')->>'code'='role_denied','admin sans 2FA refusé');

-- Génération de novembre 2026.
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2026-11-15')->>'field'='month','mois pas au 1er');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2027-02-01')->>'field'='month','mois futur');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1(null)->>'field'='month','mois nul');
select pg_temp.keep('t0',to_jsonb(clock_timestamp()));
select pg_temp.keep('gen',public.bcr_admin_journal_generate_v1('2026-11-01'));
select pg_temp.keep('gen_ms',to_jsonb(round(extract(epoch from clock_timestamp()-(pg_temp.g('t0')#>>'{}')::timestamptz)*1000)));
select pg_temp.check_ok(pg_temp.g('gen')->>'ok'='true' and pg_temp.g('gen')->'edition'->>'state'='draft'
  and pg_temp.g('gen')->'edition'->>'revision'='1'
  and pg_temp.g('gen')->'edition'->>'title_fr'='Le Journal BCR · novembre 2026'
  and (pg_temp.g('gen')->'edition'->>'publish_at')::timestamptz='2026-12-01 19:00:00-05','brouillon créé');
select pg_temp.keep('id',pg_temp.g('gen')->'edition'->'id');
create function pg_temp.id() returns uuid language sql stable as $$ select (pg_temp.g('id')#>>'{}')::uuid $$;
create function pg_temp.rev() returns int language sql stable as $$
  select revision from bcr_app.journal_editions where edition_id=pg_temp.id() $$;
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2026-11-01')->>'code'='conflict','régénérer sans révision');
create temporary table c as select content from bcr_app.journal_editions;
grant select on c to authenticated,anon;
select pg_temp.check_ok(jsonb_array_length(content->'rankings'->'elite')=5
  and (select bool_and(jsonb_array_length(l->'items') between 1 and 10 and l->>'scope'='canada')
       from jsonb_array_elements(content->'rankings'->'elite') l)
  and jsonb_array_length(content->'rankings'->'provinces')>0 and jsonb_array_length(content->'rankings'->'ages')>0
  and (content->>'matches')::int=(select count(distinct (tournoi,jour,rencontre)) from bcr_stats.seats_v1
        where jour between '2026-11-01' and '2026-11-30'),'classements et matchs') from c;
select pg_temp.check_ok((select count(distinct m->>'type') from jsonb_array_elements(content->'mentions') m)>=4
  and (select bool_and(m ? 'id' and m ? 'title' and jsonb_array_length(m->'players')>0
       and not exists(select from jsonb_array_elements(m->'players') p where p='null'))
       from jsonb_array_elements(content->'mentions') m),'mentions') from c;
-- Le joueur le plus actif a bien le plus grand nombre de matchs validés du mois parmi les fiches publiques.
select pg_temp.check_ok((select (m->>'value')::int from jsonb_array_elements(content->'mentions') m where m->>'id'='mention:most_active:1')
  =(select max(n) from (select s.player,count(*) n from bcr_stats.seats_v1 s
     where s.jour between '2026-11-01' and '2026-11-30' and exists(select from bcr_app.directory d where d.id_bcr=s.player)
     group by s.player) x),'plus actif exact') from c;
-- Aucune donnée privée : ni numéro de membre ni courriel.
select pg_temp.check_ok(content::text !~ '"(QC|ON|BC|AB|MB|SK|NB|NS|PE|NL|YT|NT|NU)[0-9]{3,}"' and content::text !~ '@','aucune donnée privée') from c;

-- Régénération d'un brouillon : contenu neuf, titre conservé.
select public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"title_fr":"Novembre en feu"}');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2026-11-01',pg_temp.rev())->'edition'->>'title_fr'='Novembre en feu','régénéré, titre gardé');
select pg_temp.check_ok(exists(select from bcr_app.journal_log where edition_id=pg_temp.id() and action='regenerate'),'journal : régénération');

-- Modifications.
create temporary table pick as select
  (select m->>'id' from c, jsonb_array_elements(content->'mentions') m where m->>'type'='most_active' limit 1) hide_id,
  (select m->>'id' from c, jsonb_array_elements(content->'mentions') m where m->>'type'<>'most_active' order by m->>'id' limit 1) cap_id,
  (select m->'players'->0->>'id_bcr' from c, jsonb_array_elements(content->'mentions') m where m->>'id'='mention:most_active:2') player,
  (select l->>'id' from c, jsonb_array_elements(content->'rankings'->'elite') l limit 1) rank_id;
grant select on pick to authenticated,anon;
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev()-1,'{"title_fr":"x"}')->>'code'='conflict','conflit de révision');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"color":"red"}')->>'field'='color','clé inconnue');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"title_fr":""}')->>'field'='title_fr','titre vide');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),jsonb_build_object('title_fr',repeat('a',81)))->>'field'='title_fr','titre long');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"cover_player":"BCR-inconnu"}')->>'code'='player_unavailable','couverture inconnue');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),jsonb_build_object('cover_clip',gen_random_uuid()))->>'code'='clip_unavailable','moment inconnu');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"publish_at":"2026-11-20T19:00:00-05:00"}')->>'field'='publish_at','parution avant la fin du mois');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"publish_at":"demain"}')->>'field'='publish_at','date illisible');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"hidden":[1]}')->>'field'='hidden','masqués invalides');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"captions":{"x":{"en":"only"}}}')->>'field'='captions','légende sans français');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),jsonb_build_object(
  'intro_fr',E'Un mois record.\nBravo à tous.','cover_player',player,'cover_caption_fr','Le joueur du mois',
  'hidden',jsonb_build_array(hide_id,rank_id),'captions',jsonb_build_object(cap_id,jsonb_build_object('fr','Quel mois !'))))
  ->'edition'->'cover'->>'player'=player,'enregistrement complet') from pick p;
create temporary table pv as select public.bcr_admin_journal_get_v1(pg_temp.id()) r;
grant select on pv to authenticated,anon;
select pg_temp.check_ok(not exists(select from jsonb_array_elements(r->'preview'->'mentions') m where m->>'id'=p.hide_id)
  and not exists(select from jsonb_array_elements(r->'preview'->'rankings'->'elite') l where l->>'id'=p.rank_id)
  and exists(select from jsonb_array_elements(r->'preview'->'mentions') m where m->>'id'=p.cap_id and m->'caption'->>'fr'='Quel mois !')
  and r->'preview'->'cover'->'player'->>'id_bcr'=p.player and r->'preview'->'intro'->>'en'=E'Un mois record.\nBravo à tous.'
  and jsonb_array_length(r->'content'->'mentions')>jsonb_array_length(r->'preview'->'mentions'),'aperçu : masqués, légendes, couverture') from pv, pick p;

-- Programmation avec parution future : compte à rebours, rien de public encore.
select public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),jsonb_build_object('publish_at',
  (((statement_timestamp() at time zone 'America/Toronto')::date+3)+time '19:00') at time zone 'America/Toronto'));
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'schedule')->'edition'->>'state'='scheduled','programmée');
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_journal_home_v1()->'next'->>'days_left'='3'
  and public.bcr_journal_home_v1()->'next'->'countdown'->>'fr'='Le Journal de novembre paraît dans 3 jours'
  and public.bcr_journal_home_v1()->'latest'='null','compte à rebours');
select pg_temp.check_ok(public.bcr_journal_edition_v1('2026-11-01')->>'code'='not_found','pas encore parue');
select pg_temp.check_ok(public.bcr_journal_archive_v1(10,0)->'items'='[]','archive vide');
select pg_temp.check_ok(public.bcr_journal_personal_v1('2026-11-01',p.player)->>'code'='not_found','page perso avant parution') from pick p;
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'schedule')->>'code'='state_denied','double programmation');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"title_en":"November"}')->'edition'->>'title_en'='November','modifiable avant parution');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'unschedule')->'edition'->>'state'='draft','déprogrammée');

-- Parution (heure passée) : lectures publiques.
select public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"publish_at":"2026-12-01T19:00:00-05:00"}');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'schedule')->'edition'->>'published'='true','parue');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1(pg_temp.id(),pg_temp.rev(),'{"title_fr":"Trop tard"}')->>'code'='state_denied','figée après parution');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'unschedule')->>'code'='state_denied','pas de déprogrammation après parution');
select pg_temp.check_ok(public.bcr_admin_journal_generate_v1('2026-11-01',pg_temp.rev())->>'code'='state_denied','pas de régénération après parution');
select pg_temp.guest();
select pg_temp.keep('ed',public.bcr_journal_edition_v1('2026-11-01'));
select pg_temp.check_ok(pg_temp.g('ed')->>'ok'='true' and pg_temp.g('ed')->'edition'->'title'->>'fr'='Novembre en feu'
  and pg_temp.g('ed')->'edition'->'title'->>'en'='November'
  and not exists(select from jsonb_array_elements(pg_temp.g('ed')->'edition'->'mentions') m where m->>'id'=p.hide_id),'édition publique') from pick p;
select pg_temp.check_ok(public.bcr_journal_edition_v1('2026-11-15')->>'code'='invalid_input','mois invalide');
select pg_temp.check_ok(public.bcr_journal_edition_v1('2026-10-01')->>'code'='not_found','mois sans édition');
select pg_temp.check_ok(public.bcr_journal_home_v1()->'latest'->>'month'='2026-11-01' and public.bcr_journal_home_v1()->'next'='null'
  and public.bcr_journal_home_v1()->'latest'->'cover'->'player'->>'id_bcr'=p.player,'accueil : dernière parution') from pick p;
select pg_temp.check_ok(jsonb_array_length(public.bcr_journal_archive_v1(10,0)->'items')=1,'archive');
select pg_temp.check_ok(public.bcr_journal_player_v1(p.player)->'items'->0->>'cover'='true'
  and public.bcr_journal_player_v1(p.player)->'items'->0->'badge'->>'fr'='Dans le Journal de novembre 2026','trophée du profil') from pick p;
select pg_temp.check_ok(public.bcr_journal_player_v1('BCR-inconnu')->>'code'='player_unavailable','trophée : fiche inconnue');
select pg_temp.keep('me',public.bcr_journal_personal_v1('2026-11-01',p.player)) from pick p;
select pg_temp.check_ok(pg_temp.g('me')->>'in_journal'='true' and (pg_temp.g('me')->'stats'->>'matches')::int
  =(select count(*) from bcr_stats.seats_v1 s, pick p where s.player=p.player and s.jour between '2026-11-01' and '2026-11-30'),'mon mois en chiffres');
select pg_temp.check_ok(r->>'ok'='true' and r->>'in_journal'='false','page perso hors journal')
  from (select public.bcr_journal_personal_v1('2026-11-01',d.id_bcr) r from bcr_app.directory d
        where not exists(select from bcr_stats.seats_v1 s where s.player=d.id_bcr and s.jour>='2026-11-01')
          and not exists(select from bcr_stats.rankings_v1 r where d.id_bcr in (r.player,r.partner)) limit 1) x;
select pg_temp.check_ok(public.bcr_journal_archive_v1(0,0)->>'code'='invalid_input','archive : bornes');

-- Retrait d'urgence puis retour en brouillon.
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'withdraw')->'edition'->>'state'='withdrawn','retirée');
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_journal_edition_v1('2026-11-01')->>'code'='not_found'
  and public.bcr_journal_player_v1(p.player)->'items'='[]','retirée invisible') from pick p;
select pg_temp.login(1,'aal2');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'restore')->'edition'->>'state'='draft','restaurée');
select pg_temp.check_ok(public.bcr_admin_journal_state_v1(pg_temp.id(),pg_temp.rev(),'oops')->>'code'='invalid_input','action inconnue');
select pg_temp.check_ok(jsonb_array_length(public.bcr_admin_journal_log_v1(pg_temp.id())->'items')
  =(select count(*) from bcr_app.journal_log where edition_id=pg_temp.id()) and
  (select array_agg(distinct action order by action) from bcr_app.journal_log where edition_id=pg_temp.id())
  =array['generate','regenerate','restore','save','schedule','unschedule','withdraw'],'historique');
select pg_temp.check_ok(public.bcr_admin_journal_v1(10,0)->>'total'='1','liste admin');

-- Mois courant : génération permise, programmation refusée avant la fin du mois.
select pg_temp.keep('cur',public.bcr_admin_journal_generate_v1(date_trunc('month',statement_timestamp() at time zone 'America/Toronto')::date));
select pg_temp.check_ok(pg_temp.g('cur')->>'ok'='true','mois courant généré');
select pg_temp.check_ok(public.bcr_admin_journal_save_v1((pg_temp.g('cur')->'edition'->>'id')::uuid,1,
  jsonb_build_object('publish_at',statement_timestamp()+interval '1 hour'))->>'field'='publish_at','mois courant : parution avant la fin refusée');

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 44 ÉCHEC : %',f; end if;
end $$;
select 'OK · génération '||(pg_temp.g('gen_ms')#>>'{}')||' ms' as result;
rollback;
