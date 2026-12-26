-- 61 • Rapprochement des identités : ne rien refaire quand rien n'a changé. Requiert 49. Une transaction.
-- Avant : toutes les 5 minutes, bcr_actif.rapprocher() réessayait tous les matchs en attente des 14 derniers jours
-- (1 438 en production le 2026-12-26, 2,8 s en moyenne), presque toujours avec les mêmes données et le même refus.
-- Maintenant : une empreinte des données lues est comparée à celle du dernier passage complet.
--   • Empreinte différente : passage complet, corps de 49 inchangé.
--   • Empreinte égale : rien à refaire, réponse {"inchange":true}.
--   • Filet de sécurité : passage complet au moins une fois par heure, pour une correction manuelle que l'empreinte
--     ne couvre pas (participations de l'import historique, règle modifiée).
-- L'empreinte est prise AVANT le passage : ce que le passage change lui-même (nouvelle fiche, match intégré)
-- la rend différente, et le passage suivant réessaie les autres matchs, comme avant.
-- Verrou, tâche planifiée, signature et droits inchangés. Retrait : db/rollback/61_identity_skip.down.sql.
-- L'empreinte lit les matchs en attente dans cet index, sans relire toute la table (2 s quand elle n'est plus en mémoire vive).
create index observations_a_rapprocher on bcr_actif.observations(tid,j,ref,version)
  where etat='identités à rapprocher';

create table bcr_actif.rapprochement_etat (
  singleton boolean primary key default true check (singleton),
  empreinte text not null,
  complet_le timestamptz not null
);
alter table bcr_actif.rapprochement_etat enable row level security;
revoke all on bcr_actif.rapprochement_etat from public,anon,authenticated;
comment on table bcr_actif.rapprochement_etat is
  'Migration 61 : empreinte des données au début du dernier passage complet de rapprocher().';

create function bcr_actif.rapprocher_empreinte() returns text
language sql stable set search_path=pg_catalog,bcr_actif as $$
  select concat_ws('/',
    current_date,(now() at time zone 'America/Toronto')::date,
    -- Liste exacte des matchs en attente (le détail d'une version ne change pas). Les autres observations ne
    -- peuvent que retirer un match de la liste à traiter, jamais en rendre un traitable.
    (select concat_ws('|',count(*),sum(hashtextextended(concat_ws('|',tid,j,ref,version),0)))
       from observations where etat='identités à rapprocher'),
    -- Fiches et liste ABC courante : noms et numéros.
    (select concat_ws('|',count(*),sum(hashtextextended(concat_ws('|',id_bcr,nom,cle_interne),0))) from registre),
    (select concat_ws('|',count(*),sum(hashtextextended(concat_ws('|',member_no,full_name),0))) from bcr_sync.current_abc),
    -- Résultats déjà reçus et lectures du calendrier (dates des tournois).
    coalesce((select max(id) from reception),0),coalesce((select max(id) from bcr_sync.runs),0))
$$;
revoke all on function bcr_actif.rapprocher_empreinte() from public,anon,authenticated;

do $$
declare f constant regprocedure:='bcr_actif.rapprocher()'; def text:=pg_get_functiondef(f);
  d constant text:='declare m record;';
  g constant text:='j>=current_date-14) then return ''{}''::jsonb;end if;';
begin
  if md5(def)<>'ade06e3735b01b4b25dce0c42e239317' then
    raise exception 'rapprocher() a changé. Vérifier la version avant migration.'; end if;
  if length(def)-length(replace(def,d,''))<>length(d) or length(def)-length(replace(def,g,''))<>length(g) then
    raise exception 'Repère introuvable ou répété dans rapprocher().'; end if;
  def:=replace(def,d,'declare vue text; m record;');
  def:=replace(def,g,g||'
-- Migration 61 : mêmes données que le dernier passage complet, depuis moins d''une heure : même résultat.
vue:=rapprocher_empreinte();
if exists(select from rapprochement_etat where empreinte=vue and complet_le>now()-interval ''1 hour'') then return ''{"inchange":true}''::jsonb;end if;
insert into rapprochement_etat(empreinte,complet_le) values(vue,now()) on conflict(singleton) do update set empreinte=excluded.empreinte,complet_le=excluded.complet_le;');
  execute def;
end $$;
