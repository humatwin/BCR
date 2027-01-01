-- Suite 70, en une transaction annulée, après 70. Noms fictifs ; ne lit ni ne modifie rien d'autre.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select '00000000-0000-4000-8000-000000000070'::uuid $$;
create temp table lu(n int,m jsonb);
insert into lu values
 (1,'{"bloc":"9:00 AM","lieu":"43m | Gym - 4","noms":["Ana Un [1]","Bo Deux [3/4] [Q]"],"tour":"Round 1","score":[[21,19],[18,21],[30,29]],"gagnant":"A","membres":["ZZ7001","ZZ7002"],"special":false,"tableau":"SD \"A\""}'),
 (2,'{"bloc":"9:00 AM","lieu":null,"noms":["Ana Un","Cé Trois","Bo Deux","Dé Quatre  [WC]"],"tour":"Final","score":[[21,0],[21,3]],"gagnant":"A","membres":["ZZ7001","ZZ7003","ZZ7002","ZZ7004"],"special":false,"tableau":"DD A"}'),
 -- Numéro manquant, noms seuls, forfait, sans gagnant, personne, mêmes noms à deux numéros.
 (3,'{"bloc":"","lieu":"x","noms":["Ana Un","Eve Cinq"],"tour":"Round 2","score":[[21,11],[21,16]],"gagnant":"B","membres":["ZZ7001"],"special":false,"tableau":"SD A"}'),
 (4,'{"bloc":"1:00 PM","lieu":null,"noms":["Eve Cinq","Fa Six"],"tour":null,"score":null,"gagnant":"A","membres":[],"special":true,"tableau":"SD A"}'),
 (5,'{"bloc":"2:00 PM","lieu":null,"noms":["Ana Un","Bo Deux"],"tour":"Round 3","score":null,"gagnant":null,"membres":["ZZ7001","ZZ7002"],"special":false,"tableau":"SD A"}'),
 (6,'{"bloc":"3:00 PM","lieu":null,"noms":[],"tour":null,"score":null,"gagnant":null,"membres":[],"special":true,"tableau":null}'),
 (7,'{"bloc":"4:00 PM","lieu":null,"noms":["Ana Un","Ana Un"],"tour":"Round 4","score":[[11,2]],"gagnant":"A","membres":["ZZ7001","ZZ7009"],"special":false,"tableau":"SD A"}');
select pg_temp.check_ok(bcr_archive.store_day(pg_temp.t(),'2010-02-14',(select jsonb_agg(m order by n) from lu))=7,'journée rangée');
create temp view rendu as select a.* from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) a where d.tid=pg_temp.t() and d.day='2010-02-14';
select pg_temp.check_ok(not exists((select m from lu) except all (select detail from rendu)) and (select count(*) from rendu)=7,'rendu identique');
-- Même référence que bcr_actif.publier.
select pg_temp.check_ok(not exists(select 'ts-'||md5(jsonb_build_array(date '2010-02-14',m->>'tableau',m->>'tour',
    array(select u from jsonb_array_elements_text(m->'membres') u order by u),case when jsonb_array_length(m->'membres')<2 then array(select jsonb_array_elements_text(m->'noms')) end)::text) from lu
  except select ref from rendu),'références');
-- Personnes : ZZ7001 une fois ; sans numéro, le nom seul est gardé à part.
select pg_temp.check_ok((select count(*) from bcr_archive.people where nom='Ana Un')=3 and (select count(*) from bcr_archive.people where num='ZZ7001')=1
  and not exists(select from bcr_archive.people where nom like '%[%'),'personnes');
select pg_temp.check_ok((select count(*) from bcr_archive.people o join bcr_archive.presence s on s.person=o.id cross join lateral unnest(s.days) d(id)
  cross join lateral bcr_archive.day_matches(d.id,o.id) where o.num='ZZ7001')=4,'matchs d''une personne');
select pg_temp.check_ok(not exists((select a.i,a.ref,a.detail from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) a join bcr_archive.day_rows(d.data::jsonb) r on r.i=a.i cross join lateral jsonb_array_elements(r.p) v join bcr_archive.people o on o.id=v::int where d.tid=pg_temp.t() and o.num='ZZ7002')
  except (select a.* from bcr_archive.days d cross join lateral (select id from bcr_archive.people where num='ZZ7002') o cross join lateral bcr_archive.day_matches(d.id,o.id) a where d.tid=pg_temp.t())),'une personne ou la journée : mêmes lignes');
-- Relecture : la journée est remplacée, sans doublon ; une personne partie n'y est plus.
select pg_temp.check_ok(bcr_archive.store_day(pg_temp.t(),'2010-02-14',(select jsonb_agg(m) from lu where n in(1,3)))=2,'relecture');
select pg_temp.check_ok((select count(*) from bcr_archive.days where tid=pg_temp.t())=1 and (select count(*) from rendu)=2
  and (select days='{}' from bcr_archive.presence join bcr_archive.people on id=person where num='ZZ7004')
  and (select cardinality(days)=1 from bcr_archive.presence join bcr_archive.people on id=person where num='ZZ7001'),'remplacement');
select pg_temp.check_ok(bcr_archive.store_day(pg_temp.t(),'2010-02-15','[]')=0,'journée vide');
do $$ begin
  begin perform bcr_archive.store_day(pg_temp.t(),'2010-02-16','{}'); raise exception 'Échec refus'; exception when invalid_parameter_value then null; end;
  -- Un champ de plus que les neuf connus ne serait pas gardé : refus.
  begin perform bcr_archive.store_day(pg_temp.t(),'2010-02-16',(select jsonb_agg(m||'{"nouveau":1}') from lu)); raise exception 'Échec champ inconnu';
  exception when raise_exception then if sqlerrm not like 'archive infidèle%' then raise; end if; end;
end $$;
select pg_temp.check_ok(not has_schema_privilege('anon','bcr_archive','usage') and not has_schema_privilege('authenticated','bcr_archive','usage')
  and not has_table_privilege('service_role','bcr_archive.days','select') and not has_function_privilege('authenticated','bcr_archive.store_day(uuid,date,jsonb)','execute'),'privé');
rollback;
