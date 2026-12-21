-- Migration 48 • Réveil du traitement des photos déposées (staging).
-- Choix du propriétaire, 2026-12-21 : « Supabase réveille Cloud Run ». Une tâche pg_cron (gratuite, déjà
-- activée sur staging par 36) regarde chaque minute la file bcr_app.media_files. S'il y a au moins une photo
-- déposée à traiter, elle appelle POST <service média>/bcr_media_process_v1, qui vide la file (40 s au plus).
-- File vide : aucun appel réseau, donc aucun réveil de Cloud Run ni coût.
-- L'appel ne transporte ni clé ni donnée : le service relit la file avec sa propre clé serveur.
-- Le service média de staging est https://bcr-media-471983012835.northamerica-northeast1.run.app.

do $$ begin
  if to_regclass('cron.job') is null then raise exception 'pg_cron requis (migration 36)' using errcode='55000'; end if;
  if to_regprocedure('extensions.http_post(character varying,character varying,character varying)') is null
    then raise exception 'Extension http requise' using errcode='55000'; end if;
  if to_regclass('bcr_app.media_process_settings') is not null
    then raise exception 'Migration 48 déjà installée' using errcode='55000'; end if;
end $$;

-- Une seule ligne. Changer d'adresse ou suspendre le réveil se fait ici, sans migration.
create table bcr_app.media_process_settings (
  id boolean primary key default true check (id),
  enabled boolean not null default true,
  service_url text not null check (service_url ~ '^https://[a-z0-9.-]+$'),
  last_wake_at timestamptz,
  last_status text check (last_status is null or last_status ~ '^(http_[0-9]{3}|network_error)$')
);
alter table bcr_app.media_process_settings enable row level security;
revoke all on bcr_app.media_process_settings from public, anon, authenticated;
comment on table bcr_app.media_process_settings is
  'Migration 48 : adresse du service média réveillé par pg_cron quand des photos attendent leur traitement.';
insert into bcr_app.media_process_settings(service_url)
values ('https://bcr-media-471983012835.northamerica-northeast1.run.app');

-- Renvoie idle, disabled, ou le statut de l'appel. Jamais d'exception : la tâche suivante réessaie.
create function bcr_app.media_process_wake() returns text
language plpgsql security definer set search_path=pg_catalog as $$
declare s bcr_app.media_process_settings; r extensions.http_response; code text;
begin
  select * into s from bcr_app.media_process_settings where id;
  if not found or not s.enabled then return 'disabled'; end if;
  -- Même condition que bcr_media_claim_v1, servie par l'index partiel media_processing.
  if not exists(select from bcr_app.media_files f where f.state='uploaded' and f.process_attempts<5
      and (f.process_after is null or f.process_after<=clock_timestamp())) then return 'idle'; end if;
  begin
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','55');
    r:=extensions.http_post(s.service_url||'/bcr_media_process_v1','','application/json');
    code:='http_'||r.status;
  exception when others then
    code:='network_error';
  end;
  update bcr_app.media_process_settings set last_wake_at=clock_timestamp(), last_status=code where id;
  return code;
end $$;
revoke all on function bcr_app.media_process_wake() from public, anon, authenticated;

select cron.schedule('bcr-staging-media-process','* * * * *','select bcr_app.media_process_wake();');
