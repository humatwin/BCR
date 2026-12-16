-- Migration 25 : recherche de joueurs mise en avant et tournois par circuit. Tourne sur le staging rempli :
-- fiches d'essai aux noms improbables, tout est annulé. Relancer aussi db/tests/recherche.sql (dev/backend) :
-- des fiches sans cote gardent l'ordre d'avant (début du nom, puis alphabétique).
begin;
set local statement_timeout='30s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;

-- Circuits.
select pg_temp.check_ok(bcr_app.event_circuit('ABC 3 - Sainte-Thérèse 2026 - Yonex','Badminton Québec')='abc','ABC');
select pg_temp.check_ok(bcr_app.event_circuit('Junior 5 - Sherbrooke 2026 - Yonex','Badminton Québec') is null,'circuit junior québécois dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('RSEQ_Badminton_Mars_2026_','RSEQ')='rseq_university','RSEQ universitaire');
select pg_temp.check_ok(bcr_app.event_circuit('Championnat RSEQ universitaire','Université Laval')='rseq_university','RSEQ et universitaire dans le titre');
select pg_temp.check_ok(bcr_app.event_circuit('Granby-08-11-2026','RSEQ Collégial') is null,'RSEQ collégial dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('Rencontre RSEQ Côte-Nord #1','ARBCN') is null,'RSEQ scolaire dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('2026 YONEX Québec Open','Badminton Canada')='canada','Open canadien');
select pg_temp.check_ok(bcr_app.event_circuit('2026 YONEX Canadian Junior U17 and U19 Championships','Badminton Canada')='canada','championnat canadien');
select pg_temp.check_ok(bcr_app.event_circuit('2026 YONEX Canadian International Challenge','Badminton Canada International')='canada','international au Canada');
select pg_temp.check_ok(bcr_app.event_circuit('Hong Kong Open 2026','Badminton Canada International') is null,'international à l''étranger dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('26.27 YONEX AJC BRONZE - The Glencoe Club Junior','Badminton Canada') is null,'série provinciale dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('2026 Classique Scolaire Rouge et Or','Badminton Canada') is null,'scolaire dans autres');
select pg_temp.check_ok(bcr_app.event_circuit('2026 CCAA Nationals - UNBSJ','Canadian Collegiate Athletic Association')='canada','nationaux collégiaux');
select pg_temp.check_ok(bcr_app.event_circuit(null,null) is null,'valeurs nulles');

-- Recherche : fiches d'essai sans cote, ordre d'avant conservé ; nom identique en tête.
insert into bcr_actif.registre(nom,cle_interne) values
 ('Zébulon-Quentin Xyrandel','member|QC99990001'),('Quentin Xyrandelle','member|QC99990002'),
 ('Xyrandel Ozymandias','member|QC99990003'),('Xyrandel','member|QC99990004');
create function pg_temp.names(q text) returns text[] language sql as $$
  select array(select i->>'name' from jsonb_array_elements(public.bcr_find_profiles_v1(q,50,0)->'items') i) $$;
set local role anon;
select pg_temp.check_ok(pg_temp.names('xyrandel')=array['Xyrandel','Xyrandel Ozymandias','Quentin Xyrandelle','Zébulon-Quentin Xyrandel'],'nom identique, puis début de nom');
select pg_temp.check_ok((public.bcr_find_profiles_v1('xyrandel',1,0)->'items'->0) ?& array['best_rating','best_pool','tournaments'],'nouveaux champs présents');
select pg_temp.check_ok((public.bcr_find_profiles_v1('xyrandel',1,0)->'items'->0->>'tournaments')::int=0
  and public.bcr_find_profiles_v1('xyrandel',1,0)->'items'->0->'best_rating'='null'::jsonb,'fiche sans cote ni tournoi');
-- Sur les données de staging : l'indice ne croît jamais en descendant la liste (hors nom identique).
select pg_temp.check_ok(not exists(
  select from (select (i->>'best_rating')::numeric r,lag((i->>'best_rating')::numeric) over(order by n) prev_r, i->>'id_bcr' id, n
    from jsonb_array_elements(public.bcr_find_profiles_v1('ma',50,0)->'items') with ordinality x(i,n)) z
  where r is not null and prev_r is null and n>1),'les fiches cotées passent avant les fiches sans cote');
select pg_temp.check_ok(public.bcr_find_profiles_v1('ma',50,0)->'items'->0->>'best_rating' is not null,'premier résultat coté');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_profiles_v1('xyrandel',50,0)->'items') i
  where i::text like '%QC9999%'),'aucun numéro renvoyé');
select pg_temp.check_ok(public.bcr_find_profiles_v1('a',5,0)->>'code'='invalid_input','recherche trop courte');

-- Tournois v3 (invité).
select pg_temp.check_ok(public.bcr_find_events_v3(null,'main',50,0)->>'ok'='true','v3 ouverte aux invités');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_events_v3(null,'main',50,0)->'items') i
  where i->>'circuit' is null),'principal : que des circuits');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_events_v3(null,'other',50,0)->'items') i
  where i->>'circuit' is not null),'autres : aucun circuit');
select pg_temp.check_ok(jsonb_array_length(public.bcr_find_events_v3(null,'all',50,0)->'items')=50,'tous');
select pg_temp.check_ok(public.bcr_find_events_v3(null,'x',5,0)->>'code'='invalid_input'
  and public.bcr_find_events_v3(null,null,5,0)->>'code'='invalid_input'
  and public.bcr_find_events_v3('a','main',5,0)->>'code'='invalid_input','paramètres refusés');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_events_v3('abc','main',50,0)->'items') i
  where i->>'circuit'<>'abc' and i->>'title' !~* 'abc'),'recherche dans le titre');
reset role;
-- Fonctions internes fermées aux rôles clients.
select pg_temp.check_ok(not has_function_privilege('anon','bcr_app.player_prominence(text,date)','execute')
  and not has_function_privilege('authenticated','bcr_app.event_circuit(text,text)','execute'),'fonctions internes fermées');
select 'bcr_search_circuits = OK' result;
rollback;
