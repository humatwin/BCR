-- En entier, en une transaction annulée. Lecture seule : aucune donnée créée. Exige la migration 29.
begin;
set local statement_timeout='30s';
do $$ begin
 if to_regprocedure('bcr_app.ranking_headline(jsonb,jsonb)') is null then raise exception 'Migration 29 requise'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to anon,authenticated;
grant usage on sequence failures_n_seq to anon,authenticated;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.h(p jsonb, n jsonb default '[]') returns jsonb language sql as $$
  select bcr_app.ranking_headline(p,n) $$;
create function pg_temp.pos(board text, scope text, area text, age text, rank int, total int default 100) returns jsonb
language sql as $$ select jsonb_build_object('board',board,'scope',scope,'area',area,'age',age,'rank',rank,'of',total,
  'previous_rank',null,'movement','new') $$;

-- Exemple du propriétaire : #1 au Québec doit dire « au Québec », pas un club ou une ville.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('MD','canada',null,null,14),
  pg_temp.pos('MD','province','QC',null,1)))->'label' = '{"fr":"#1 au Québec","en":"#1 in Quebec"}','province QC');
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('MD','province','QC',null,1)))->'detail'
  = '{"fr":"Double messieurs · Classement BCR","en":"Men''s doubles · BCR ranking"}','détail double BCR');
-- À rang égal, le Canada l'emporte sur la province.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('MS','province','QC',null,1),
  pg_temp.pos('MS','canada',null,null,1,308)))->'label' = '{"fr":"#1 au Canada","en":"#1 in Canada"}','égalité Canada');
select pg_temp.check_ok((pg_temp.h(jsonb_build_array(pg_temp.pos('MS','canada',null,null,1,308)))->>'of')::int=308,'total');
-- Canada avant province même en catégorie d'âge ; à portée égale, toutes catégories avant l'âge.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('WS','canada',null,'U17',2),
  pg_temp.pos('WS','province','ON',null,2)))->'label'->>'fr' = '#2 U17 au Canada','Canada U17 avant province');
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('WS','canada',null,'U17',2),
  pg_temp.pos('WS','canada',null,null,2)))->'label'->>'fr' = '#2 au Canada','âge après toutes catégories');
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('WS','province','ON','U15',1),
  pg_temp.pos('WS','canada',null,null,4)))->'label' = '{"fr":"#1 U15 en Ontario","en":"#1 U15 in Ontario"}','catégorie d''âge');
-- Rang plus petit gagne quelle que soit la portée.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('XD','canada',null,null,3),
  pg_temp.pos('XD','province','BC',null,2)))->'label'->>'fr' = '#2 en Colombie-Britannique','plus petit rang');
-- Badminton Canada : source et total nul ; avant BCR à rang égal ; doubles répétés gardent le meilleur.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('MS','canada',null,null,2)),
  '[{"board":"MD","rank":20,"week":"51-2026"},{"board":"MD","rank":2,"week":"51-2026"}]')
  @> '{"source":"badminton_canada","board":"MD","of":null,"week":"51-2026"}','BC avant BCR à égalité');
select pg_temp.check_ok(pg_temp.h('[]','[{"board":"MS","rank":5}]')->'detail'->>'fr'
  = 'Simple messieurs · Classement Badminton Canada','détail BC');
-- Discipline : simple avant double, mixte puis général.
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('OM','canada',null,null,1),pg_temp.pos('XD','canada',null,null,1),
  pg_temp.pos('MS','canada',null,null,1)))->>'board'='MS','ordre des disciplines');
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('OW','canada',null,null,1)))->'detail'->>'en'
  ='Women''s overall · BCR ranking','général');
-- Entrées vides ou invalides : nul, jamais d'erreur.
select pg_temp.check_ok(pg_temp.h('[]','[]') is null,'vide');
select pg_temp.check_ok(pg_temp.h(null,null) is null,'nul');
select pg_temp.check_ok(pg_temp.h('{}','"x"') is null,'types invalides');
select pg_temp.check_ok(pg_temp.h(jsonb_build_array(pg_temp.pos('MS','canada',null,null,0),
  pg_temp.pos('MS','city',null,null,1),pg_temp.pos('MS','province',null,null,1),
  '{"board":"MS","scope":"canada","rank":"1"}'::jsonb)) is null,'rangs refusés');
select pg_temp.check_ok(bcr_app.ranking_place('NT')->>'fr'='aux Territoires du Nord-Ouest','territoires');
select pg_temp.check_ok(bcr_app.ranking_place('PE')->>'fr'='à l''Île-du-Prince-Édouard','IPE');

-- Carte : champ présent sur une fiche réelle, nul ou objet ; erreurs inchangées.
select pg_temp.check_ok(public.bcr_profile_card_v1(null)->>'code'='invalid_input','carte nulle');
select pg_temp.check_ok(public.bcr_profile_card_v1('BCR-inconnu')->>'code'='unavailable','carte inconnue');
select pg_temp.check_ok(jsonb_typeof(c->'headline') in ('object','null') and c ? 'headline' and c ? 'rankings',
  'carte réelle') from (select public.bcr_profile_card_v1(id_bcr) c
  from bcr_app.directory order by id_bcr limit 1) s;
-- La carte suit la position publiée (JSON null sans rang).
select pg_temp.check_ok(c->'headline' = coalesce(bcr_app.ranking_headline(p->'positions',p->'national'),'null'),
  'carte = position') from (select public.bcr_profile_card_v1(d.id_bcr) c, public.bcr_ranking_position_v1(d.id_bcr) p
  from bcr_app.directory d order by id_bcr limit 20) s;

-- Droits : fonctions internes fermées, carte ouverte aux invités.
select pg_temp.check_ok(not has_function_privilege(r,'bcr_app.ranking_headline(jsonb,jsonb)','execute')
  and not has_function_privilege(r,'bcr_app.ranking_place(text)','execute')
  and not has_function_privilege(r,'bcr_app.ranking_board_name(text)','execute'),'interne fermé '||r)
  from unnest(array['anon','authenticated']) r;
select pg_temp.check_ok(has_function_privilege(r,'public.bcr_profile_card_v1(text)','execute'),'carte ouverte '||r)
  from unnest(array['anon','authenticated']) r;
set local role anon;
set local request.jwt.claims='{"role":"anon"}';
select pg_temp.check_ok(public.bcr_profile_card_v1('BCR-inconnu')->>'code'='unavailable','invité');
reset role;

do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 29 ÉCHEC : %',f; end if;
end $$;
select 'OK' as result;
rollback;
