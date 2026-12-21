-- Suite 48, en entier, en une transaction annulée. Le seul appel réseau vise un hôte réservé (.invalid),
-- qui ne peut pas répondre : Cloud Run n'est jamais appelé.
begin;
set local statement_timeout='90s';
do $$ begin
  if to_regclass('bcr_app.media_process_settings') is null then raise exception 'Migration 48 requise'; end if;
  if exists(select from auth.users where id=md5('bcr-48-1')::uuid) then raise exception 'Compte de test 48 présent'; end if;
end $$;
-- Neutraliser les photos réelles en attente le temps du test (annulé au ROLLBACK).
update bcr_app.media_files set process_after=now()+interval '1 day' where state='uploaded';
do $$
declare v text; n int;
begin
  -- Installation.
  if not exists(select from cron.job where jobname='bcr-staging-media-process' and schedule='* * * * *' and active)
    then raise exception 'tâche pg_cron absente'; end if;
  if (select count(*) from bcr_app.media_process_settings)<>1 then raise exception 'réglage unique attendu'; end if;
  -- Droits : aucun rôle client ne lit le réglage ni ne déclenche le réveil.
  if has_table_privilege('authenticated','bcr_app.media_process_settings','select')
    or has_table_privilege('anon','bcr_app.media_process_settings','select')
    or has_function_privilege('authenticated','bcr_app.media_process_wake()','execute')
    or has_function_privilege('anon','bcr_app.media_process_wake()','execute')
    then raise exception 'droits trop larges'; end if;
  -- Contraintes.
  begin insert into bcr_app.media_process_settings(id,service_url) values (true,'https://x.example');
    raise exception 'seconde ligne acceptée'; exception when unique_violation then null; end;
  begin update bcr_app.media_process_settings set service_url='http://insecure.example';
    raise exception 'adresse http acceptée'; exception when check_violation then null; end;
  begin update bcr_app.media_process_settings set service_url='https://x.example/chemin';
    raise exception 'chemin accepté'; exception when check_violation then null; end;

  update bcr_app.media_process_settings set service_url='https://bcr-test.invalid', last_wake_at=null, last_status=null;
  -- Désactivé.
  update bcr_app.media_process_settings set enabled=false;
  if bcr_app.media_process_wake()<>'disabled' then raise exception 'réveil désactivé ignoré'; end if;
  update bcr_app.media_process_settings set enabled=true;
  -- File vide ou photos non dues : aucun appel.
  v:=bcr_app.media_process_wake();
  if v<>'idle' then raise exception 'file vide : % au lieu de idle',v; end if;
  if (select last_wake_at from bcr_app.media_process_settings) is not null then raise exception 'appel sur file vide'; end if;

  -- Une photo déposée et due : un appel, dont l'échec est enregistré sans exception.
  insert into auth.users(id,email,email_confirmed_at,is_anonymous) values(md5('bcr-48-1')::uuid,'bcr48@example.invalid',now(),false);
  insert into bcr_app.users(user_id) values(md5('bcr-48-1')::uuid);
  insert into bcr_app.account_settings(user_id,locale,age_band) values(md5('bcr-48-1')::uuid,'fr','adult');
  insert into bcr_app.user_roles(user_id,role) values(md5('bcr-48-1')::uuid,'athlete');
  insert into bcr_app.media(media_id,author_id,author_role,kind) values(md5('bcr-48-m')::uuid,md5('bcr-48-1')::uuid,'athlete','photo');
  insert into bcr_app.media_files(media_id,use_case,mime,bytes,state,expires_at)
    values(md5('bcr-48-m')::uuid,'avatar','image/jpeg',1000,'uploaded',now()+interval '1 day');
  v:=bcr_app.media_process_wake();
  if v<>'network_error' then raise exception 'photo due : % au lieu de network_error',v; end if;
  if (select last_status from bcr_app.media_process_settings)<>'network_error'
    or (select last_wake_at from bcr_app.media_process_settings) is null then raise exception 'appel non tracé'; end if;
  -- La photo n'est pas réservée par le réveil : le service seul la prend (bcr_media_claim_v1).
  if (select process_attempts from bcr_app.media_files where media_id=md5('bcr-48-m')::uuid)<>0
    then raise exception 'tentative consommée par le réveil'; end if;
  -- Photo en pause (process_after futur) ou à bout d'essais : plus d'appel.
  update bcr_app.media_files set process_after=now()+interval '5 minutes' where media_id=md5('bcr-48-m')::uuid;
  if bcr_app.media_process_wake()<>'idle' then raise exception 'photo en pause réveillée'; end if;
  update bcr_app.media_files set process_after=null, process_attempts=5 where media_id=md5('bcr-48-m')::uuid;
  if bcr_app.media_process_wake()<>'idle' then raise exception 'photo à bout d''essais réveillée'; end if;
  raise notice 'bcr_media_48 = OK';
end $$;
rollback;
