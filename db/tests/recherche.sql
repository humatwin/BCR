-- Recherche des fiches (bcr_find_profiles_v1, correctif bcr_profiles_v1_search_words). Tourne aussi sur un staging
-- rempli : fiches d'essai aux noms improbables, tout est annulé.
begin;
set local statement_timeout='30s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.names(q text) returns text[] language sql as $$
  select array(select i->>'name' from jsonb_array_elements(public.bcr_find_profiles_v1(q,50,0)->'items') i) $$;
insert into bcr_actif.registre(nom,cle_interne) values
 ('Zébulon-Quentin Xyrandel','member|QC99990001'),('Quentin Xyrandelle','member|QC99990002'),
 ('Xyrandel Ozymandias','member|QC99990003'),('Amélie Zyxwvq','amateur|essai-recherche');
set local role anon;
select pg_temp.check_ok(pg_temp.names('xyrandel')=array['Xyrandel Ozymandias','Quentin Xyrandelle','Zébulon-Quentin Xyrandel'],'nom de famille seul, début de nom en premier');
select pg_temp.check_ok(pg_temp.names('Xyrandel zebulon')=array['Zébulon-Quentin Xyrandel'],'mots dans le désordre, accents ignorés');
select pg_temp.check_ok(pg_temp.names('zébulon-quentin')=array['Zébulon-Quentin Xyrandel'],'trait d''union');
select pg_temp.check_ok(pg_temp.names('QUENTIN XYR')=array['Quentin Xyrandelle','Zébulon-Quentin Xyrandel'],'majuscules et début de mot');
select pg_temp.check_ok(cardinality(pg_temp.names('randel'))=0,'milieu de mot refusé');
select pg_temp.check_ok((public.bcr_find_profiles_v1('zyxwvq',5,0)->'items'->0->>'kind')='amateur','type de fiche');
select pg_temp.check_ok(public.bcr_find_profiles_v1('--',5,0)->>'code'='invalid_input' and public.bcr_find_profiles_v1('a',5,0)->>'code'='invalid_input'
  and public.bcr_find_profiles_v1(null,5,0)->>'code'='invalid_input','recherches refusées');
select pg_temp.check_ok(jsonb_array_length(public.bcr_find_profiles_v1('xyrandel',1,1)->'items')=1
  and public.bcr_find_profiles_v1('xyrandel',1,1)->'items'->0->>'name'='Quentin Xyrandelle','pagination');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_profiles_v1('xyrandel',50,0)->'items') i where i ? 'cle_interne' or i::text like '%QC9999%'),'aucun numéro renvoyé');
reset role;
select 'bcr_recherche = OK' result;
rollback;
