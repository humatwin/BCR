-- Suite 57, en une transaction annulée : comptes et fiches fictifs. Lancer après installation de 57.
begin;
set local statement_timeout='60s';
create temporary table failures(n serial,label text);
create temporary table checks(n serial);
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin insert into pg_temp.checks default values;
 if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
grant all on pg_temp.failures,pg_temp.checks to authenticated;
grant usage on all sequences in schema pg_temp to authenticated;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-57-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
  'aal','aal1','session_id',pg_temp.u(i+100))::text,true); end $$;

insert into auth.users(id,email,email_confirmed_at,is_anonymous)
 select pg_temp.u(i),'bcr57-'||i||'@example.invalid',now(),false from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
 select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,6) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,6) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,6) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from generate_series(1,6) i;
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values
 ('BCR-test-57-1','Gus Essai Cinquantesept','member|QC990000571'),
 ('BCR-test-57-2','Lou Essai Cinquantesept','member|QC990000572'),
 ('BCR-test-57-3','Max Essai Cinquantesept','member|QC990000573'),
 ('BCR-test-57-4','Noa Essai Cinquantesept','member|QC990000574'),
 ('BCR-test-57-5','Zoe Essai Cinquantesept','member|QC990000575');
insert into bcr_actif.observations(tid,j,ref,version,detail,etat)
 select pg_temp.u(900),current_date,'test-57-'||i,'v1',jsonb_build_object('noms',jsonb_build_array(n),'membres',jsonb_build_array(m)),
  'identités à rapprocher' from (values
  (1,'Gus Essai Cinquantesept [Q]','QC990000571'),
  (2,'Lou ESSAI Cinquantesept [WC] [3/4]','QC990000572'),
  (3,'Max Autre Cinquantesept [Q]','QC990000573'),
  (4,'Noa [Q] Essai Cinquantesept','QC990000574'),
  (5,'Zoe Essai Cinquantesept','QC990000575')) v(i,n,m);
select pg_temp.check_ok((select count(*)=5 from bcr_actif.candidats where tid=pg_temp.u(900)),'cinq candidats');

set local role authenticated;
select pg_temp.login(1);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Gus Essai Mauvais','QC990000571')->>'code'='unavailable','mauvais nom toujours refusé');
select pg_temp.check_ok(public.bcr_claim_profile_v1('Gus Essai Cinquantesept','QC990000571')->>'status'='linked','[Q] accepté');
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Lou Essai Cinquantesept','QC990000572')->>'status'='linked','deux étiquettes acceptées');
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Max Essai Cinquantesept','QC990000573')->>'code'='unavailable','vrai écart de nom refusé malgré [Q]');
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Noa Essai Cinquantesept','QC990000574')->>'code'='unavailable','étiquette au milieu du nom : refusé');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Zoe Essai Cinquantesept','QC990000575')->>'status'='linked','sans étiquette : inchangé');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Gus Essai Cinquantesept','QC990000571')->>'code'='unavailable','fiche déjà détenue');
reset role;
select pg_temp.check_ok((select array_agg(reason order by failure_id) from bcr_app.claim_failures
  where user_id in (select pg_temp.u(i) from generate_series(1,6) i))=array['no_match','name_conflict','name_conflict','held'],'motifs enregistrés');
select pg_temp.check_ok(has_function_privilege('authenticated','public.bcr_claim_profile_v1(text,text)','execute')
  and not has_function_privilege('anon','public.bcr_claim_profile_v1(text,text)','execute'),'droits inchangés');
do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 57 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat,(select count(*) from pg_temp.checks) controles;
rollback;
