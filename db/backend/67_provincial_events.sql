-- 67 • Cote BCR : les tournois de toutes les fédérations provinciales et territoriales comptent. Requiert 16 et historique.sql.
-- Demande de JN (2026-12-31) : une cote juste partout. La règle reconnaissait Badminton Québec, mais aucune autre
-- fédération : seuls les joueurs du Québec voyaient leur circuit provincial compter.
-- L'organisateur doit porter exactement le nom d'une fédération. Clubs, circuits privés, ligues régionales et échelles
-- (« ladder ») restent en attente de l'administrateur, au Québec comme ailleurs. Aucune décision existante n'est modifiée.
-- L'effet s'applique à la prochaine actualisation des statistiques. Retrait : db/rollback/67_provincial_events.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if to_regprocedure('bcr_app.rating_body_rule(text,text)') is null
    or (select prosrc from pg_proc where oid='bcr_app.rating_body_rule(text,text)'::regprocedure) !~ 'badminton canada international'
  then raise exception '67 exige 16 et historique.sql' using errcode='55000'; end if;
  if (select prosrc from pg_proc where oid='bcr_app.rating_body_rule(text,text)'::regprocedure) ~ 'provincial'
  then raise exception '67 est déjà installée' using errcode='55000'; end if;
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
    when btrim(bcr_sync.norm(coalesce(organizer,'')))~('^badminton (ontario|bc|british columbia|alberta|manitoba|saskatchewan'
      ||'|new brunswick|nouveau brunswick|nova scotia|pei|prince edward island|newfoundland (and )?labrador|nl'
      ||'|nt|nwt|northwest territories|yukon|nunavut)$')
      and bcr_sync.norm(coalesce(title,''))!~'\mladder\M' then 'provincial'
  end
$$;

-- L'administrateur peut choisir le même organisme à la main.
alter table bcr_app.rating_events drop constraint rating_events_body_check,
  add constraint rating_events_body_check check(body in ('canada','quebec','rseq','provincial'));
do $$
declare f constant regprocedure:='public.bcr_admin_set_rating_event_v1(uuid,text,text,text)'; def text:=pg_get_functiondef(f);
  o constant text:='p_body not in (''canada'',''quebec'',''rseq'')';
  n constant text:='p_body not in (''canada'',''quebec'',''rseq'',''provincial'')';
begin
  if length(def)-length(replace(def,o,''))<>length(o)
  then raise exception 'Repère introuvable ou répété dans bcr_admin_set_rating_event_v1().' using errcode='55000'; end if;
  execute replace(def,o,n);
end $$;
