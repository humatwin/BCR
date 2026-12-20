-- Stockage • En entier, sur staging vide seulement. Ni courriel, ni compte persistant.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.photographer_contracts) or exists(select from storage.objects)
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
 select md5('bcr-08-'||i)::uuid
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

insert into bcr_app.users(user_id) select id from auth.users;
insert into bcr_app.account_settings(user_id,locale,age_band) select id,'fr','adult' from auth.users;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'athlete'),(pg_temp.u(2),'parent'),
 (pg_temp.u(2),'coach'),(pg_temp.u(3),'athlete');
insert into bcr_app.photographer_contracts(version,body) values('v1','Texte de test');
insert into bcr_app.player_settings values(pg_temp.player(1),true),(pg_temp.player(2),false);
-- Tester la politique INSERT dans une table transactionnelle, sans modifier storage.objects.
create table public.bcr_upload_probe(bucket_id text,name text);
alter table public.bcr_upload_probe enable row level security;
grant insert on public.bcr_upload_probe to authenticated;
do $$ declare expr text;
begin
 select with_check into strict expr from pg_policies
    where schemaname='storage' and tablename='objects' and policyname='bcr_insert_original';
 execute format('create policy probe on public.bcr_upload_probe for insert to authenticated with check (%s)',expr);
end $$;
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='storage.objects'::regclass),'RLS Storage');
select pg_temp.check_ok(not exists(
 select from pg_proc where pronamespace='public'::regnamespace and proname like 'bcr_media_%'
 and (has_function_privilege('anon',oid,'execute') or not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))
),'accès invité ou contexte SQL');
set local role authenticated;
select pg_temp.login(2,2);
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',123)->>'code'='role_denied','coach et parent');
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','image/jpeg',123)->>'code'='role_denied','avatar autre rôle');
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','video/mp4',123)->>'code'='invalid_input','vidéo interdite');
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','image/svg+xml',123)->>'code'='invalid_input','SVG interdit');
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','image/jpeg',20971521)->>'code'='invalid_input','volume');
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','image/jpeg',123,pg_temp.player(1))->>'code'='invalid_input','avatar tiers');
select pg_temp.check_ok(public.bcr_media_upload_v1('player','image/jpeg',123,pg_temp.player(1))->>'code'='role_denied','athlète galerie');
select set_config('bcr.avatar',public.bcr_media_upload_v1('avatar','image/png',123)->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_upload_v1('avatar','image/jpeg',123)->>'code'='storage_quota','un avatar');
insert into public.bcr_upload_probe values('bcr-originals',current_setting('bcr.avatar')||'/source');
do $$ declare id uuid:=current_setting('bcr.avatar')::uuid;
begin
 begin insert into public.bcr_upload_probe values('bcr-previews',id||'/source'); raise exception 'Aperçu écrit';
 exception when insufficient_privilege then null; end;
 begin insert into public.bcr_upload_probe values('bcr-originals',id||'/source/extra'); raise exception 'Clé libre';
 exception when insufficient_privilege then null; end;
 begin perform public.bcr_media_ready_v1(id,'avatar'); raise exception 'Fausse validation';
 exception when insufficient_privilege then null; end;
 begin perform public.bcr_media_purge_v1(id); raise exception 'Purge par client';
 exception when insufficient_privilege then null; end;
 begin perform public.bcr_media_cleanup_v1(); raise exception 'Liste par client';
 exception when insufficient_privilege then null; end;
 perform pg_temp.check_ok(public.bcr_media_confirm_v1(id)->>'code'='upload_mismatch','objet absent réel');
 perform pg_temp.check_ok(public.bcr_media_access_v1(id)->>'code'='role_denied','pas encore prêt');
 perform pg_temp.login(3,3);
 begin insert into public.bcr_upload_probe values('bcr-originals',id||'/source'); raise exception 'Dépôt tiers';
 exception when insufficient_privilege then null; end;
 perform pg_temp.check_ok(public.bcr_media_delete_v1(id,true)->>'code'='role_denied','retrait tiers');
 perform pg_temp.check_ok(public.bcr_media_confirm_v1(id)->>'code'='role_denied','confirmation tierce');
end $$;
select pg_temp.check_ok(public.bcr_accept_contract_v1('v1',true)->>'ok'='true','signature');
-- Depuis 12, le photographe choisit son nom de crédit avant de déposer.
do $$ begin
 if to_regprocedure('public.bcr_photographer_credit_v1(text)') is not null then
  execute 'select public.bcr_photographer_credit_v1($1)' using 'Essai';
 end if;
end $$;
select pg_temp.check_ok(public.bcr_media_upload_v1('player','image/webp',654,pg_temp.player(2))->>'code'='role_denied','cible privée');
select set_config('bcr.photo',public.bcr_media_upload_v1('player','image/jpeg',654,pg_temp.player(1))->>'media_id',true);
select set_config('bcr.portfolio',public.bcr_media_upload_v1('portfolio','image/webp',777)->>'media_id',true);
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/webp',777,pg_temp.player(2))->>'code'='invalid_input','cible interdite');
reset role;
update bcr_app.storage_limits set photographer_files=2;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',1)->>'code'='storage_quota','quota photographe');
reset role;
update bcr_app.storage_limits set photographer_files=10,max_files=3;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',1)->>'code'='storage_quota','quota staging');
reset role;
-- Simuler uniquement les réponses positives de Storage. Le ROLLBACK restaure la lecture réelle.
create temporary table facts (bucket_id text,name text,info jsonb);
create or replace function bcr_app.object_info(bucket text,object_name text) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select x.info from pg_temp.facts x where x.bucket_id=bucket and x.name=object_name
$$;
insert into facts values
 ('bcr-originals',current_setting('bcr.avatar')||'/source',jsonb_build_object('owner_id',pg_temp.u(1),'mime','image/png','bytes',123)),
 ('bcr-originals',current_setting('bcr.photo')||'/source',jsonb_build_object('owner_id',pg_temp.u(1),'mime','image/jpeg','bytes',654));
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.photo')::uuid)->>'code'='upload_mismatch','propriétaire différent');
reset role;
update facts set info=jsonb_build_object('owner_id',pg_temp.u(3),'mime','image/jpeg','bytes',655) where name like current_setting('bcr.photo')||'%';
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.photo')::uuid)->>'code'='upload_mismatch','taille différente');
reset role;
update facts set info=jsonb_set(info,'{bytes}','654') where name like current_setting('bcr.photo')||'%';
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.photo')::uuid)->>'state'='uploaded','confirmation');
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.photo')::uuid)->>'state'='uploaded','rejeu');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid,true)->>'code'='role_denied','aucun original');
select pg_temp.login(1,1);
select pg_temp.check_ok(public.bcr_media_confirm_v1(current_setting('bcr.avatar')::uuid)->>'state'='uploaded','avatar');
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.photo')::uuid,'watermarked')->>'ok'='false','pas de filigrane');
reset role;
insert into facts values
 ('bcr-previews',current_setting('bcr.avatar')||'/avatar','{"mime":"image/webp","bytes":70}'),
 ('bcr-previews',current_setting('bcr.photo')||'/watermarked','{"mime":"image/jpeg","bytes":123}'),
 -- Vignette exigée depuis 12, sans effet avant.
 ('bcr-previews',current_setting('bcr.photo')||'/thumb','{"mime":"image/webp","bytes":40}');
set local role service_role;
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.photo')::uuid,'avatar')->>'ok'='false','mauvaise variante');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.photo')::uuid,'watermarked')->>'state'='ready','filigrane');
select pg_temp.check_ok(public.bcr_media_ready_v1(current_setting('bcr.avatar')::uuid,'avatar')->>'state'='ready','aperçu');
reset role;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.avatar')::uuid)->>'path'=current_setting('bcr.avatar')||'/avatar','avatar propriétaire');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.avatar')::uuid,true)->>'ok'='false','pas de téléchargement avatar');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid,true)->>'ok'='false','aucune publication implicite');
reset role;
update bcr_app.media_files set published_at=now() where media_id=current_setting('bcr.photo')::uuid;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid,true)->>'path'=current_setting('bcr.photo')||'/watermarked','téléchargement marqué');
reset role;
update bcr_app.player_settings set is_public=false;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid,true)->>'ok'='false','retrait visibilité');
select pg_temp.login(3,3);
select pg_temp.check_ok(public.bcr_media_delete_v1(current_setting('bcr.photo')::uuid)->>'code'='confirm_deletion','avertissement');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid)->>'ok'='true','aucun effet avant accord');
select pg_temp.check_ok(public.bcr_media_delete_v1(current_setting('bcr.photo')::uuid,true)->>'state'='deleting','début retrait');
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.photo')::uuid)->>'ok'='false','accès retiré');
reset role;
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.photo')::uuid)->>'code'='cleanup_pending','retrait incomplet');
reset role;
delete from facts where name like current_setting('bcr.photo')||'%';
set local role service_role;
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.photo')::uuid)->>'state'='deleted','suppression définitive');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.media_players),'association effacée');
insert into bcr_app.photographer_contracts(version,body) values('v2','Révision');
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_upload_v1('portfolio','image/jpeg',123)->>'code'='role_denied','ancien contrat');
do $$ begin
 begin insert into public.bcr_upload_probe values('bcr-originals',current_setting('bcr.portfolio')||'/source');
 raise exception 'Transfert après changement de contrat'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update bcr_app.media_files set expires_at=now()-interval '1 second';
set local role service_role;
select pg_temp.check_ok(jsonb_array_length(public.bcr_media_cleanup_v1())=1,'une réservation expirée');
select pg_temp.check_ok(public.bcr_media_purge_v1(current_setting('bcr.portfolio')::uuid)->>'ok'='true','nettoyage expiré');
reset role;
select pg_temp.check_ok((select count(*)=1 from bcr_app.media_files where state='ready'),'avatar conservé');
update bcr_app.storage_limits set requests_per_minute=1;
set local role authenticated;
select pg_temp.check_ok(public.bcr_media_access_v1(current_setting('bcr.avatar')::uuid)->>'code'='rate_limited','limitation');
reset role;
select 'OK' as bcr_storage_08;
rollback;
