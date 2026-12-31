-- Après 67. Règle pure et contraintes, sans dépendre du contenu de la base. Annulée à la fin.
begin;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
select pg_temp.check_ok((select bool_and(bcr_app.rating_body_rule('Series #3',o)='provincial') from unnest(array[
  'Badminton Ontario','Badminton BC','Badminton Alberta','Badminton Manitoba','Badminton Saskatchewan','Badminton New Brunswick',
  'Badminton Nova Scotia','Badminton PEI','Badminton Newfoundland and Labrador','Badminton Newfoundland & Labrador','Badminton NT','Badminton Yukon',
  ' BADMINTON ONTARIO ']) o),'chaque fédération provinciale');
select pg_temp.check_ok((select bool_and(bcr_app.rating_body_rule('Open',o) is null) from unnest(array[
  'K.C. Badminton Club','Badminton Ontario Club','Circuit de badminton Yonex - Fradette Sport','Winnipeg Winter Club',
  'Association régionale de badminton de l''Outaouais','Atlantic Collegiate Athletic Association','Ontario','']) o),'clubs et circuits privés en attente');
select pg_temp.check_ok(bcr_app.rating_body_rule('Badminton BC Box Ladder','Badminton BC') is null,'échelle exclue');
select pg_temp.check_ok(bcr_app.rating_body_rule('ABC 4 - Québec','Badminton Québec')='quebec'
  and bcr_app.rating_body_rule('Junior Elite','Badminton Canada')='canada'
  and bcr_app.rating_body_rule('Hong Kong Open','Badminton Canada International') is null
  and bcr_app.rating_body_rule('Canadian International','Badminton Canada International')='canada'
  and bcr_app.rating_body_rule('Escale','RSEQ-Mauricie')='rseq' and bcr_app.rating_body_rule(null,null) is null,'règles antérieures inchangées');
select pg_temp.check_ok(pg_get_constraintdef(oid) ~ 'provincial','organisme accepté à la main')
  from pg_constraint where conrelid='bcr_app.rating_events'::regclass and conname='rating_events_body_check';
select pg_temp.check_ok(prosrc ~ '''rseq'',''provincial''' and prosecdef
  and not has_function_privilege('anon',oid,'execute') and has_function_privilege('authenticated',oid,'execute'),'RPC administrateur et droits')
  from pg_proc where oid='public.bcr_admin_set_rating_event_v1(uuid,text,text,text)'::regprocedure;
select pg_temp.check_ok(not has_function_privilege(r,'bcr_app.rating_body_rule(text,text)','execute'),'règle privée pour '||r)
  from unnest(array['anon','authenticated','service_role']) r;
rollback;
