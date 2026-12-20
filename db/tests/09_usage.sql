-- En entier, sur staging vide seulement. Ni courriel, ni compte persistant.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.activity_days) or exists(select from bcr_app.usage_totals)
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
 select md5('bcr-09-'||i)::uuid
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

-- Horloge simulée uniquement dans cette transaction. Ne jamais dater les mesures côté client.
create or replace function bcr_app.usage_now() returns timestamptz
language sql stable set search_path=pg_catalog as $$
  select current_setting('bcr.fixture_time')::timestamptz
$$;
create function pg_temp.at_time(t text) returns void language plpgsql as $$
begin perform set_config('bcr.fixture_time',t,true); end $$;
create function pg_temp.visitor(i int) returns uuid language sql immutable as $$
 select ('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid
$$;
select pg_temp.at_time('2026-03-08 04:59:00+00');
select pg_temp.check_ok(bcr_app.usage_day(bcr_app.usage_now())=date '2026-03-07','minuit local');
select pg_temp.check_ok(bcr_app.usage_day('2026-03-09 04:01+00')=date '2026-03-09','heure avancée');
select pg_temp.check_ok(bcr_app.usage_day('2026-11-01 05:30+00')=bcr_app.usage_day('2026-11-01 06:30+00'),'heure répétée');

insert into bcr_app.users(user_id,created_at) values
 (pg_temp.u(3),'2026-02-01 12:00+00');
insert into bcr_app.account_settings(user_id,locale,age_band) values(pg_temp.u(3),'fr','adult');
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(3),'admin');
insert into bcr_app.player_settings values(pg_temp.player(1),true),(pg_temp.player(2),false);
select pg_temp.check_ok(not exists(select from pg_proc where pronamespace='public'::regnamespace
  and proname in ('bcr_admin_metrics_v1','bcr_admin_growth_v1','bcr_admin_retention_v1')
  and (not prosecdef or not ('search_path=pg_catalog'=any(proconfig)) or
    has_function_privilege('anon',oid,'execute') or has_function_privilege('service_role',oid,'execute'))),'droits');
set local role authenticated;
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_metrics_v1() @>
  '{"accounts":1,"paid_subscribers":null,"features":[],"performance":[],"activity":{"7":{"member_open":0}}}',
  'aucune mesure, pas de faux abonnement');
select pg_temp.check_ok(public.bcr_admin_growth_v1(91)->>'code'='invalid_input','limite période');
select pg_temp.check_ok(public.bcr_admin_metrics_v1(1,0)->>'code'='invalid_input','pagination');
select pg_temp.check_ok(public.bcr_admin_retention_v1(3,'2026-03-10')->>'code'='invalid_input','date future');
reset role;
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_track_event_v1('open',false,pg_temp.visitor(1))->>'tracked'='false','consentement absent');
select pg_temp.check_ok(public.bcr_track_event_v1('open',true)->>'code'='invalid_input','visiteur requis');
select pg_temp.check_ok(public.bcr_track_event_v1('signup',true,pg_temp.visitor(1))->>'code'='invalid_input','pas de conversion anonyme');
select pg_temp.check_ok(public.bcr_track_event_v1('open',true,pg_temp.visitor(1),p_province=>'QC')->>'code'='invalid_input','pas de province invitée');
select pg_temp.check_ok(public.bcr_track_event_v1('performance',true,p_feature=>'api',p_ms=>12,p_failed=>false)->>'code'='role_denied','pas de métriques techniques invité');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.activity_days),'aucune écriture sans consentement');
set local role anon;
select pg_temp.check_ok(public.bcr_track_event_v1('open',true,pg_temp.visitor(1))->>'ok'='true','première visite');
select pg_temp.check_ok(public.bcr_track_event_v1('open',true,pg_temp.visitor(1))->>'ok'='true','réouverture');
select pg_temp.check_ok(public.bcr_track_event_v1('stats',true,pg_temp.visitor(2))->>'ok'='true','autre visiteur');
reset role;
select pg_temp.check_ok((select count(*)=2 from bcr_app.activity_days),'compactage invités');
select pg_temp.check_ok(not exists(select from bcr_app.activity_days where actor in (pg_temp.visitor(1),pg_temp.visitor(2))),'aucun jeton brut');
insert into bcr_app.users(user_id,created_at) values
 (pg_temp.u(1),'2026-03-07 23:59:20-05'),(pg_temp.u(2),'2026-03-07 23:59:25-05');
insert into bcr_app.account_settings(user_id,locale,age_band)
 values(pg_temp.u(1),'fr','adult'),(pg_temp.u(2),'en','minor');
insert into bcr_app.user_roles(user_id,role)
 values(pg_temp.u(1),'athlete'),(pg_temp.u(1),'coach'),(pg_temp.u(2),'parent');
insert into bcr_app.identity_verifications(verification_id,user_id,id_bcr,purpose,method,evidence_ref,verified_by)
 values(pg_temp.u(99),pg_temp.u(1),pg_temp.player(1),'athlete','manual','fixture',pg_temp.u(3));
insert into bcr_app.player_claims(user_id,id_bcr,status,verification_id)
 values(pg_temp.u(1),pg_temp.player(1),'approved',pg_temp.u(99));
insert into bcr_app.clubs(club_id,name) values(pg_temp.u(98),'Club test');
insert into bcr_app.club_members values(pg_temp.u(98),pg_temp.player(1));
insert into bcr_app.club_coaches(club_id,user_id,verified_by) values(pg_temp.u(98),pg_temp.u(1),pg_temp.u(3));
select pg_temp.at_time('2026-03-08 05:02:00+00');
set local role authenticated;
select pg_temp.login(4,4);
select pg_temp.check_ok(public.bcr_track_event_v1('open',true)->>'code'='session_required','adresse non confirmée');
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_admin_metrics_v1()->>'code'='role_denied','faux admin JWT');
select pg_temp.check_ok(public.bcr_admin_growth_v1()->>'code'='role_denied','pas de croissance');
select pg_temp.check_ok(public.bcr_admin_retention_v1()->>'code'='role_denied','pas de cohortes');
do $$ begin
 begin perform public.bcr_usage_cleanup_v1(); raise exception 'purge exposée'; exception when insufficient_privilege then null; end;
 begin perform * from bcr_app.activity_days; raise exception 'détail exposé'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check_ok(public.bcr_track_event_v1('signup',true,pg_temp.visitor(1))->>'ok'='true','conversion après minuit');
select public.bcr_track_event_v1('signup',true,pg_temp.visitor(1));
select public.bcr_track_event_v1('signup',true,pg_temp.visitor(2));
select pg_temp.check_ok(public.bcr_track_event_v1('open',true,p_province=>'ZZ')->>'code'='invalid_input','province');
select pg_temp.check_ok(public.bcr_track_event_v1('name:person',true)->>'code'='invalid_input','événement libre');
select pg_temp.check_ok(public.bcr_track_event_v1('profile',true,p_player=>pg_temp.player(2))->>'code'='invalid_input','profil privé');
select public.bcr_track_event_v1('open',true,p_province=>'QC');
select pg_temp.login(1,7);
select public.bcr_track_event_v1('open',true,p_province=>'QC');
select public.bcr_track_event_v1('profile',true,p_player=>pg_temp.player(1));
select public.bcr_track_event_v1('rankings',true);
select pg_temp.login(2,2);
select public.bcr_track_event_v1('signup',true,pg_temp.visitor(1));
select public.bcr_track_event_v1('open',true);
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_retention_v1(2)#>'{cohorts,0,returns,1}'='null'::jsonb,'journée incomplète');
reset role;
set local role service_role;
select set_config('request.jwt.claims','{"role":"service_role"}',true);
select public.bcr_track_event_v1('performance',p_feature=>'api',p_ms=>150,p_failed=>false);
select public.bcr_track_event_v1('performance',p_feature=>'api',p_ms=>250,p_failed=>true);
select pg_temp.check_ok(public.bcr_track_event_v1('performance',p_feature=>'api',p_ms=>-1,p_failed=>false)->>'code'='invalid_input','latence invalide');
reset role;
set local role authenticated;
select pg_temp.login(3,3);
do $$ declare result jsonb:=public.bcr_admin_metrics_v1();
begin
 perform pg_temp.check_ok(result @> '{"accounts":3,"profiles":{"claimed":1,"eligible":2,"claimed_pct":50},
   "signups":{"1":0,"7":2,"30":2},"activity":{"1":{"member_open":2,"member_engaged":1},
   "7":{"guest_open":1,"guest_engaged":1}},"guest_cohort":{"visitors":2,"converted":1,"conversion_pct":50},
   "roles":{"admin":1,"athlete":1,"coach":1,"parent":1},"provinces":{"QC":1},
   "clubs":[{"accounts":1}],"performance":[{"feature":"api","samples":2,"errors":1,"mean_ms":200,"error_pct":50}],
   "features":[{"feature":"profile","views":1},{"feature":"rankings","views":1}]}','indicateurs');
 perform pg_temp.check_ok(result#>>'{top_profiles,0,id_bcr}'=pg_temp.player(1),'joueur exact');
 perform pg_temp.check_ok(public.bcr_admin_metrics_v1(30,1,1)->'top_profiles'='[]'::jsonb,'page suivante');
 perform pg_temp.check_ok(public.bcr_admin_growth_v1(2)#>'{days,0}' @>
  '{"day":"2026-03-07","signups":2,"converted":1,"new_guests":2,"guest_open":1}', 'série quotidienne');
end $$;
reset role;
update bcr_app.player_settings set is_public=false;
set local role authenticated;
select pg_temp.check_ok(public.bcr_admin_metrics_v1()->'top_profiles'='[]'::jsonb,'retrait de visibilité');
select pg_temp.login(1,1);
select pg_temp.at_time('2026-03-14 16:00+00');
select public.bcr_track_event_v1('open',true,p_province=>'ON');
select public.bcr_track_event_v1('matches',true);
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_metrics_v1()#>'{activity,7}' @>
  '{"member_open":2,"member_engaged":1,"guest_open":0}','sept jours sans double comptage');
select pg_temp.check_ok(public.bcr_admin_metrics_v1()->'provinces'='{"ON":1}'::jsonb,'province la plus récente');
select pg_temp.at_time('2026-04-06 14:00+00');
select pg_temp.login(2,2);
select public.bcr_track_event_v1('interaction',true);
select pg_temp.at_time('2026-04-07 14:00+00');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_retention_v1(1,'2026-03-07')#>'{cohorts,0,returns}' @>
 '{"1":{"open_pct":100,"engaged_pct":50},"7":{"open_pct":50,"engaged_pct":50},"30":{"open_pct":0,"engaged_pct":50}}',
 'rétention exacte J1 J7 J30');
reset role;
-- Limites et nettoyage. Le 7 mars atteint exactement 90 jours le 5 juin.
select pg_temp.at_time('2026-06-05 12:00+00');
set local role service_role;
select set_config('request.jwt.claims','{"role":"service_role"}',true);
select pg_temp.check_ok(public.bcr_usage_cleanup_v1()=2,'frontière de conservation');
reset role;
select pg_temp.check_ok(exists(select from bcr_app.activity_days where day='2026-03-08'),'jour 89 conservé');
select pg_temp.check_ok(not exists(select from bcr_app.activity_days where day='2026-03-07'),'jour 90 retiré');
select pg_temp.at_time('2026-06-06 12:00+00');
set local role authenticated;
select pg_temp.login(2,2);
select public.bcr_track_event_v1('open',true);
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.usage_totals where metric='profile'),'classement périmé');
select pg_temp.check_ok(not exists(select from bcr_app.activity_days where day<date '2026-03-09'),'purge sur activité');
update bcr_app.activity_days set calls=300 where day='2026-06-06';
set local role authenticated;
select pg_temp.check_ok(public.bcr_track_event_v1('matches',true)->>'code'='rate_limited','plafond individuel');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_growth_v1(1,'2026-03-07')#>>'{days,0,converted}'='1','agrégat conservé');
select pg_temp.check_ok(public.bcr_admin_retention_v1(1,'2026-03-07')#>>'{cohorts,0,returns,7,open_pct}'='50.00','rétention conservée');
reset role;
insert into bcr_app.usage_totals(day,metric,dimension,n) values('2026-06-06','daily','guest_slots',2000);
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
select pg_temp.check_ok(public.bcr_track_event_v1('open',true,pg_temp.visitor(3))->>'code'='rate_limited','plafond visiteurs');
reset role;
delete from auth.sessions where id=pg_temp.u(103);
set local role authenticated;
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_admin_metrics_v1()->>'code'='role_denied','session administrateur révoquée');
reset role;
select 'OK' as bcr_usage_09;
rollback;
