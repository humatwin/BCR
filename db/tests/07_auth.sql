-- En entier, sur staging vide seulement. Ni courriel, ni compte persistant.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from pg_trigger where tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass)
      and not tgisinternal)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$
 select md5('bcr-07-'||i)::uuid
$$;
create function pg_temp.player(i int) returns text language sql immutable as $$
 select 'BCR-'||pg_temp.u(i+200)
$$;
-- JWT simulés après le passage de la passerelle. Les métadonnées mensongères sont volontaires.
create function pg_temp.login(i int,device int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object(
    'sub',pg_temp.u(i),'role','authenticated','aal','aal2','session_id',pg_temp.u(device+100),
    'user_metadata',jsonb_build_object('admin',true,'name','Même Nom','member_no','QC0001',
        'id_bcr',pg_temp.player(1),'email','bcr1@example.invalid'))::text,true);
end $$;
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr'||i||'@example.invalid',case when i<>4 then now() end,false
  from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(case when i=7 then 1 else i end),now(),now()
  from generate_series(1,7) i;
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.player(i),'Même Nom','member|QC000'||i from generate_series(1,2) i;

set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_me_v1()='{"ok":true,"state":"guest","roles":[]}'::jsonb,'invité');
do $$ begin
 begin perform public.bcr_roles_v1(); raise exception 'Accès invité'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.users),'invité sans compte');
select pg_temp.check_ok(not exists(
  select from pg_proc where pronamespace='public'::regnamespace and proname in
    ('bcr_roles_v1','bcr_contract_v1','bcr_onboard_v1','bcr_add_role_v1','bcr_switch_role_v1','bcr_accept_contract_v1')
    and (has_function_privilege('anon',oid,'execute') or not has_function_privilege('authenticated',oid,'execute')
     or has_function_privilege('service_role',oid,'execute') or not prosecdef)
),'permissions RPC');
set local role authenticated;
select pg_temp.login(1,2);
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','session tierce');
select pg_temp.login(4,4);
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','courriel non confirmé');
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_me_v1()->>'state'='onboarding','début');
select pg_temp.check_ok(public.bcr_add_role_v1('coach')->>'code'='onboarding_required','ordre');
select pg_temp.check_ok(public.bcr_onboard_v1('{admin}','fr',25,'QC',true)->>'code'='role_denied','admin');
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete,athlete}','fr',25,'QC',true)->>'code'='role_denied','doublon');
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete}','fr',25,'ZZ',true)->>'code'='invalid_input','province');
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete}','fr',13,'QC',true)->>'code'='guardian_required','13 ans');
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete}','fr',15,'QC',null)->>'code'='guardian_required','compréhension');
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete,parent}','fr',18,'QC',true) @>
  '{"ok":true,"roles":["athlete","parent"],"active_role":"athlete","athlete_id":null,"has_guardianship":false}',
  'inscription multiple sans droit');
select pg_temp.check_ok(public.bcr_add_role_v1('coach')->>'has_club'='false','club non vérifié');
select pg_temp.check_ok(public.bcr_add_role_v1('coach')->>'ok'='true','ajout idempotent');
select pg_temp.check_ok(public.bcr_switch_role_v1('parent')->>'active_role'='parent','mode parent');
select pg_temp.login(1,7);
select pg_temp.check_ok(public.bcr_roles_v1()='{"ok":true,"roles":["athlete","coach","parent"],"active_role":"parent"}'::jsonb,
  'dernier mode sur autre appareil');
select pg_temp.check_ok(public.bcr_switch_role_v1('admin')->>'code'='role_denied','pas admin');
select pg_temp.check_ok(public.bcr_add_role_v1('photographer')->>'code'='role_denied','pas de contournement');
select pg_temp.check_ok(public.bcr_contract_v1()->>'code'='contract_unavailable','aucun contrat commercial');
do $$ begin
  begin perform bcr_app.assign_owner(pg_temp.u(1),'bcr1@example.invalid'); raise exception 'Élévation';
  exception when insufficient_privilege then null; end;
  begin insert into bcr_app.player_claims(user_id,id_bcr) values(pg_temp.u(1),pg_temp.player(1));
  raise exception 'Accès aux demandes'; exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into bcr_app.photographer_contracts(version,body) values('test-1','FR / EN');
set local role authenticated;
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_onboard_v1('{athlete}','en',14,'QC',true)->>'locale'='en','14 ans');
select pg_temp.check_ok(public.bcr_onboard_v1('{}','en',25,'QC',true)->>'code'='already_registered','âge verrouillé');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',true)->>'code'='guardian_required','mineur');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_onboard_v1('{}','en',19,'BC',true)->>'ok'='true','photographe seul');
select pg_temp.check_ok(public.bcr_contract_v1()->>'body'='FR / EN','texte');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',false)->>'code'='contract_required','case refusée');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',null)->'message' ?& array['fr','en'],'case absente');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',true)->>'active_role'='photographer','case cochée');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',true)->>'contract_accepted'='true','rejeu');
select pg_temp.login(5,5);
select pg_temp.check_ok(public.bcr_onboard_v1('{}','en',18,'BC',true)->>'ok'='true','18 BC');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',true)->>'code'='guardian_required','majorité BC');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.photographer_acceptances)=1,'une preuve');
insert into bcr_app.photographer_contracts(version,body) values('test-2','FR2 / EN2');
set local role authenticated;
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_roles_v1() @> '{"active_role":null,"roles":[]}','renouvellement');
select pg_temp.check_ok(public.bcr_switch_role_v1('photographer')->>'code'='role_denied','version dépassée');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-1',true)->>'code'='contract_changed','version obsolète');
select pg_temp.check_ok(public.bcr_accept_contract_v1('test-2',true)->>'contract_accepted'='true','nouvelle preuve');
reset role;
select pg_temp.check_ok((select count(*) from bcr_app.photographer_acceptances)=2,'historique');
do $$ begin
 begin perform bcr_app.assign_owner(pg_temp.u(3),'bcr1@example.invalid'); raise exception 'Autre courriel';
 exception when insufficient_privilege then null; end;
 perform bcr_app.assign_owner(pg_temp.u(3),'bcr3@example.invalid');
 begin perform bcr_app.assign_owner(pg_temp.u(1),'bcr1@example.invalid'); raise exception 'Deux admins';
 exception when unique_violation then null; end;
end $$;
-- Deux homonymes, deux demandeurs, un seul bénéficiaire prouvé.
insert into bcr_app.player_claims(user_id,id_bcr)
  values(pg_temp.u(1),pg_temp.player(1)),(pg_temp.u(2),pg_temp.player(1));
set local role authenticated;
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_me_v1() @> '{"athlete_id":null}','demande en attente');
reset role;
insert into bcr_app.identity_verifications(verification_id,user_id,id_bcr,purpose,method,verified_by,evidence_ref)
  values(pg_temp.u(50),pg_temp.u(1),pg_temp.player(1),'athlete','manual',pg_temp.u(3),'preuve-test'),
        (pg_temp.u(51),pg_temp.u(1),pg_temp.player(2),'guardian','manual',pg_temp.u(3),'parent-test');
update bcr_app.player_claims set status='approved',verification_id=pg_temp.u(50) where user_id=pg_temp.u(1);
insert into bcr_app.guardians(user_id,id_bcr,verification_id) values(pg_temp.u(1),pg_temp.player(2),pg_temp.u(51));
insert into bcr_app.clubs(club_id,name) values(pg_temp.u(52),'Club test');
insert into bcr_app.club_coaches(club_id,user_id,verified_by) values(pg_temp.u(52),pg_temp.u(1),pg_temp.u(3));
set local role authenticated;
select pg_temp.check_ok(public.bcr_me_v1()->>'athlete_id'=pg_temp.player(1),'profil exact');
select pg_temp.check_ok(public.bcr_me_v1() @> '{"has_guardianship":true,"has_club":true}','liens vérifiés');
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_me_v1() @> '{"athlete_id":null,"has_guardianship":false,"has_club":false}',
 'numéro, courriel et métadonnées usurpés');
reset role;
update bcr_app.player_claims set status='revoked' where user_id=pg_temp.u(1);
delete from auth.sessions where id=pg_temp.u(101);
set local role authenticated;
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','appareil retiré');
select pg_temp.login(1,7);
select pg_temp.check_ok(public.bcr_me_v1() @> '{"athlete_id":null,"state":"ready"}','profil révoqué et autre appareil valide');
reset role;
update auth.sessions set not_after=now()-interval '1 hour' where id=pg_temp.u(107);
update auth.users set banned_until=now()+interval '1 day' where id=pg_temp.u(2);
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(3);
set local role authenticated;
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','expiration');
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_me_v1()->>'code'='session_required','suspension Auth');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_roles_v1()->>'code'='session_required','suspension BCR');
select pg_temp.login(6,6);
do $$ begin
 for i in 1..20 loop
   perform pg_temp.check_ok(public.bcr_add_role_v1('admin')->>'code'='onboarding_required','tentative');
 end loop;
 perform pg_temp.check_ok(public.bcr_add_role_v1('admin')->>'code'='rate_limited','limite');
end $$;
reset role;
update bcr_app.auth_limits set since=now()-interval '2 minutes' where user_id=pg_temp.u(6);
set local role authenticated;
select pg_temp.check_ok(public.bcr_add_role_v1('admin')->>'code'='onboarding_required','fin de limite');
reset role;
select 'OK' as bcr_auth_07;
rollback;
