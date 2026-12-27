-- En entier, en une transaction annulée. Aucune donnée créée. Exige la migration 41.
begin;
set local statement_timeout='30s';
create temporary table failures(n serial,label text);
create function pg_temp.ok(c boolean, label text) returns void language plpgsql as $$
begin if c is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.v(p text) returns boolean language sql as $$ select bcr_app.valid_profile_patch(p::jsonb) $$;
select pg_temp.ok(pg_temp.v('{"birth_year":1998,"playing_since":2010,"idol":"Viktor Axelsen","play_style":"Offensif, gros smash","city":"Sherbrooke"}'),'questionnaire complet');
select pg_temp.ok(pg_temp.v('{"birth_year":null,"idol":null}'),'effacement');
select pg_temp.ok(pg_temp.v('{"bio":"Joueur de double"}'),'anciennes clés');
select pg_temp.ok(not pg_temp.v('{"birth_year":"1998"}'),'année en texte');
select pg_temp.ok(not pg_temp.v('{"birth_year":1998.5}'),'année décimale');
select pg_temp.ok(not pg_temp.v('{"birth_year":1900}'),'naissance trop ancienne');
select pg_temp.ok(not pg_temp.v(format('{"birth_year":%s}',extract(year from now())::int)),'naissance cette année');
select pg_temp.ok(pg_temp.v(format('{"playing_since":%s}',extract(year from now())::int)),'commence cette année');
select pg_temp.ok(not pg_temp.v(format('{"playing_since":%s}',extract(year from now())::int+1)),'année future');
select pg_temp.ok(not pg_temp.v('{"playing_since":1949}'),'début trop ancien');
select pg_temp.ok(not pg_temp.v(format('{"idol":"%s"}',repeat('a',81))),'idole trop longue');
select pg_temp.ok(pg_temp.v(format('{"play_style":"%s"}',repeat('a',120))),'style 120');
select pg_temp.ok(not pg_temp.v(format('{"play_style":"%s"}',repeat('a',121))),'style trop long');
select pg_temp.ok(not pg_temp.v('{"idol":"<b>x</b>"}'),'balises');
select pg_temp.ok(not pg_temp.v('{"idol":" Lin Dan"}'),'espaces');
select pg_temp.ok(not pg_temp.v('{"age":28}'),'clé inconnue');
select pg_temp.ok(not pg_temp.v('{"idol":12}'),'idole non texte');
-- Droits inchangés : aucun client n'appelle le validateur ; l'écriture reste réservée au titulaire.
select pg_temp.ok(not has_function_privilege('anon','bcr_app.valid_profile_patch(jsonb)','execute'),'validateur fermé');
select pg_temp.ok(not has_function_privilege('anon','public.bcr_update_profile_v1(text,jsonb,bigint)','execute'),'écriture fermée aux invités');
select pg_temp.ok(public.bcr_update_profile_v1('x','{"idol":"Lin Dan"}',0)->>'code'='role_denied','sans session');
do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 41 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat;
rollback;
