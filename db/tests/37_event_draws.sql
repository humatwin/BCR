-- En entier, en une transaction annulée. Lecture seule sur les données réelles de staging (aucune ligne créée).
-- Exige la migration 37, au moins un tournoi avec des matchs validés et un tournoi à venir sans match.
begin;
set local statement_timeout='120s';
do $$ begin
 if to_regprocedure('public.bcr_event_v1(uuid)') is null then raise exception 'Migration 37 requise'; end if;
 if not exists(select from bcr_stats.seats_v1) then raise exception 'Aucun match validé sur staging'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to anon,authenticated;
grant usage on sequence failures_n_seq to anon,authenticated;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
-- Le tournoi validé le plus fourni et un tournoi sans match validé (à venir de préférence).
create temporary table pick as
select (select tournoi from bcr_stats.seats_v1 group by tournoi order by count(distinct (jour,rencontre)) desc limit 1) big,
       (select t.tid from bcr_sync.tournaments t where not exists(select from bcr_stats.seats_v1 s where s.tournoi=t.tid)
          order by (t.starts_on>current_date) desc,t.starts_on desc nulls last limit 1) empty;
grant select on pick to anon;

-- Tours : ordre et libellés.
select pg_temp.check_ok(bcr_app.round_info('Final')@>'{"stage":"main","order":370,"label":{"fr":"Finale","en":"Final"}}','finale');
select pg_temp.check_ok(bcr_app.round_info('Semi final')->'label'->>'fr'='Demi-finales','demi');
select pg_temp.check_ok(bcr_app.round_info('Round of 32')->'label'->>'fr'='16es de finale','seizièmes');
select pg_temp.check_ok(bcr_app.round_info('Round 2')@>'{"stage":"group","order":102,"label":{"fr":"Tour 2"}}','poule');
select pg_temp.check_ok(bcr_app.round_info('Consolation semi final')@>'{"stage":"consolation","order":460}','consolante');
select pg_temp.check_ok(bcr_app.round_info('Qualification round of 16')@>'{"stage":"qualification","order":240}','qualif');
select pg_temp.check_ok(bcr_app.round_info('3rd/4th place')->>'order'='380','3e place');
select pg_temp.check_ok(bcr_app.round_info('Plate final')@>'{"stage":"other","order":900,"label":{"fr":"Plate final"}}','inconnu');
select pg_temp.check_ok(bcr_app.round_info(null)->'label'->>'fr'='Tour inconnu','nul');
select pg_temp.check_ok((select bool_and((bcr_app.round_info(a)->>'order')::int<(bcr_app.round_info(b)->>'order')::int)
  from (values ('Round 3','Qualification semi final'),('Qualification final','Round of 128'),('Round of 64','Round of 32'),
    ('Quarter final','Semi final'),('Semi final','Final'),('Final','3rd/4th place'),('3rd/4th place','Consolation round of 32'),
    ('Consolation final','Something')) v(a,b)),'ordre des tours');

-- Refus.
select pg_temp.check_ok(public.bcr_event_v1(null)->>'code'='invalid_input','tournoi nul');
select pg_temp.check_ok(public.bcr_event_v1(gen_random_uuid())->>'code'='event_unavailable','tournoi inconnu');
select pg_temp.check_ok(public.bcr_event_draw_v1(big,null)->>'code'='invalid_input','tableau nul') from pick;
select pg_temp.check_ok(public.bcr_event_draw_v1(big,repeat('x',201))->>'code'='invalid_input','tableau long') from pick;
select pg_temp.check_ok(public.bcr_event_draw_v1(big,E'MS\n')->>'code'='invalid_input','contrôle') from pick;
select pg_temp.check_ok(public.bcr_event_draw_v1(big,'Tableau qui n''existe pas')->>'code'='draw_unavailable','tableau inconnu') from pick;
select pg_temp.check_ok(public.bcr_event_draw_v1(gen_random_uuid(),'MS')->>'code'='event_unavailable','tableau d''un tournoi inconnu');

-- Tournoi sans match validé : infos, liens, aucun tableau.
select pg_temp.check_ok(e->>'ok'='true' and e->>'has_draws'='false' and e->'draws'='[]'
  and e->'event'->'links'->>'draws'='https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id='||empty
  and e->'event'->'links'->>'tournament' like 'https://badmintoncanada.tournamentsoftware.com/sport/tournament.aspx?id=%'
  and e->'event'->>'state' in ('upcoming','ongoing','finished'),'tournoi sans tableau')
  from pick, lateral (select public.bcr_event_v1(empty) e) x;

-- Tournoi validé : chaque tableau et chaque match comptés une fois, comme la source.
create temporary table ev as select public.bcr_event_v1(big) e from pick;
grant select on ev to anon;
select pg_temp.check_ok(e->>'ok'='true' and e->>'has_draws'='true' and e->'event'->>'title' is not null,'tournoi validé') from ev;
select pg_temp.check_ok(jsonb_array_length(e->'draws')=(select count(distinct discipline) from bcr_stats.seats_v1, pick where tournoi=big),
  'nombre de tableaux') from ev;
select pg_temp.check_ok((select sum((d->>'matches')::int) from jsonb_array_elements(e->'draws') d)
  =(select count(distinct (jour,rencontre)) from bcr_stats.seats_v1, pick where tournoi=big),'nombre de matchs') from ev;
select pg_temp.check_ok(bool_and(d ? 'kind' and d ? 'gender' and d ? 'age' and not d ? 'classified_by'
  and jsonb_array_length(d->'rounds')>0 and d->>'event_label'<>''),'champs des tableaux')
  from ev, jsonb_array_elements(e->'draws') d;
-- Rangée de chaque tableau : mêmes matchs, tours triés, joueurs en ordre A puis B, aucun numéro de membre.
create temporary table dr as select d->>'draw' draw,(d->>'matches')::int n, d->'champions' champions,
  public.bcr_event_draw_v1(big,d->>'draw') r from ev, pick, jsonb_array_elements(e->'draws') d;
select pg_temp.check_ok(bool_and(r->>'ok'='true'),'tableaux lisibles') from dr;
select pg_temp.check_ok(bool_and((select sum(jsonb_array_length(x->'matches')) from jsonb_array_elements(r->'rounds') x)=n),
  'matchs par tableau') from dr;
select pg_temp.check_ok(bool_and(not exists(select from jsonb_array_elements(r->'rounds') with ordinality a(x,i),
  jsonb_array_elements(r->'rounds') with ordinality b(y,j) where j=i+1 and (x->>'order')::int>=(y->>'order')::int)),'tours triés') from dr;
select pg_temp.check_ok(bool_and(r::text !~ '"(QC|ON|BC|AB|MB|SK|NB|NS|PE|NL|YT|NT|NU)[0-9]{3,}"'),'aucun numéro de membre') from dr;
select pg_temp.check_ok(bool_and(jsonb_array_length(m->'sides'->'A')=jsonb_array_length(m->'sides'->'B')
  and m->>'winner' in ('A','B') and jsonb_typeof(m->'games')='array'),'forme des matchs')
  from dr, jsonb_array_elements(r->'rounds') x, jsonb_array_elements(x->'matches') m;
-- Joueur absent du répertoire public : masqué ; présent : nom du répertoire.
select pg_temp.check_ok(bool_and(case when p->>'hidden'='true' then p->'id_bcr'='null' and p->'name'='null'
  else exists(select from bcr_app.directory d where d.id_bcr=p->>'id_bcr' and d.nom=p->>'name') end),'masquage')
  from dr, jsonb_array_elements(r->'rounds') x, jsonb_array_elements(x->'matches') m,
  lateral (select * from jsonb_array_elements(m->'sides'->'A') union all select * from jsonb_array_elements(m->'sides'->'B')) s(p);
-- Vainqueurs : ceux de la finale du tableau principal, sinon nul.
select pg_temp.check_ok(bool_and(champions = coalesce((select m->'sides'->(m->>'winner')
  from jsonb_array_elements(r->'rounds') x, jsonb_array_elements(x->'matches') m where x->>'round'='Final'
  order by m->>'day' desc,m->>'match' limit 1),'null')),'vainqueurs') from dr;
select pg_temp.check_ok(count(*) filter (where champions<>'null')>0,'au moins un vainqueur') from dr;

-- Droits : lectures ouvertes aux invités, fonctions internes fermées.
select pg_temp.check_ok(has_function_privilege(r,'public.bcr_event_v1(uuid)','execute')
  and has_function_privilege(r,'public.bcr_event_draw_v1(uuid,text)','execute')
  and not has_function_privilege(r,'bcr_app.event_draw_matches(uuid)','execute')
  and not has_function_privilege(r,'bcr_app.event_info(uuid)','execute')
  and not has_function_privilege(r,'bcr_app.round_info(text)','execute')
  and not has_function_privilege(r,'bcr_app.event_page_error(text)','execute'),'droits '||r)
  from unnest(array['anon','authenticated']) r;
set local role anon;
set local request.jwt.claims='{"role":"anon"}';
select pg_temp.check_ok(public.bcr_event_v1(big)->>'has_draws'='true','invité') from pick;
reset role;

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 37 ÉCHEC : %',f; end if;
end $$;
select 'OK' as result;
rollback;
