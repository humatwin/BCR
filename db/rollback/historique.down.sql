-- Retrait de la reprise de l'historique. Refusé tant que des données de reprise existent : lancer d'abord
-- select bcr_sync.history_purge(); (staging seulement, sans compte).
begin;
do $$ begin
  if to_regclass('bcr_sync.history_queue') is null then raise exception 'La reprise n''est pas installée' using errcode='55000'; end if;
  if exists(select from bcr_sync.history_queue) or exists(select from bcr_sync.runs where src='ts')
  then raise exception 'Retrait refusé : des données de reprise existent (history_purge d''abord)' using errcode='55000'; end if;
end $$;
drop function bcr_sync.history_purge(), bcr_sync.history_report(), bcr_actif.rapprocher_historique(date),
  bcr_sync.history_step(int), bcr_sync.history_start(date,date), bcr_sync.history_apply(bigint,int,text),
  bcr_sync.history_days(text,uuid), bcr_sync.history_search_items(text);
drop table bcr_sync.history_queue;
alter table bcr_sync.runs drop constraint runs_src_check, add constraint runs_src_check check(src in ('ca','qc','bc'));
-- Règle de la migration 16, inchangée.
create or replace function bcr_app.rating_body_rule(title text,organizer text) returns text
language sql stable set search_path=pg_catalog as $$
  select case
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada\M' then 'canada'
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton quebec\M'
      or bcr_sync.norm(coalesce(title,''))~'\mabc\M' then 'quebec'
    when bcr_sync.norm(coalesce(organizer,'')||' '||coalesce(title,''))~'\mrseq\M' then 'rseq'
  end
$$;
commit;
