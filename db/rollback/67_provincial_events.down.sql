-- Retrait de 67 : règle d'historique.sql et choix d'organismes de 16 rétablis. Refusé si une décision utilise « provincial ».
set local search_path=pg_catalog;
do $$ begin
  if (select prosrc from pg_proc where oid='bcr_app.rating_body_rule(text,text)'::regprocedure) !~ 'provincial'
  then raise exception 'Migration 67 absente.' using errcode='55000'; end if;
  if exists(select from bcr_app.rating_events where body='provincial')
  then raise exception 'Des décisions utilisent « provincial ». Les revoir avant le retrait.' using errcode='55000'; end if;
end $$;
create or replace function bcr_app.rating_body_rule(title text,organizer text) returns text
language sql stable set search_path=pg_catalog as $$
  select case
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada international\M'
      then case when bcr_sync.norm(coalesce(title,''))~'\mcanad' then 'canada' end
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada\M' then 'canada'
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton quebec\M'
      or bcr_sync.norm(coalesce(title,''))~'\mabc\M' then 'quebec'
    when bcr_sync.norm(coalesce(organizer,'')||' '||coalesce(title,''))~'\mrseq\M' then 'rseq'
  end
$$;
alter table bcr_app.rating_events drop constraint rating_events_body_check,
  add constraint rating_events_body_check check(body in ('canada','quebec','rseq'));
do $$
declare f constant regprocedure:='public.bcr_admin_set_rating_event_v1(uuid,text,text,text)'; def text:=pg_get_functiondef(f);
  o constant text:='p_body not in (''canada'',''quebec'',''rseq'',''provincial'')';
  n constant text:='p_body not in (''canada'',''quebec'',''rseq'')';
begin
  if length(def)-length(replace(def,o,''))<>length(o)
  then raise exception 'Repère introuvable ou répété dans bcr_admin_set_rating_event_v1().' using errcode='55000'; end if;
  execute replace(def,o,n);
end $$;
