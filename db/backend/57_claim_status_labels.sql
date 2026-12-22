-- 57 • Liaison d'une fiche : une étiquette de statut du site ([Q] qualifié, [WC], [PFR]…) ne fait pas partie du nom.
-- Requiert 52. Une transaction. Signature, droits, verrous et autres contrôles d'identité inchangés.
-- Avant : « Gus Essai [Q] » et « Gus Essai » pour un même numéro donnaient name_conflict, même avec le bon nom.
-- Même règle que bcr_actif.rapprocher_historique(). Un vrai écart de nom reste refusé.
-- Retrait : db/rollback/57_claim_status_labels.down.sql.
do $$
declare f constant regprocedure:='public.bcr_claim_profile_v1(text,text)'; def text:=pg_get_functiondef(f);
  before constant text:='where num=code and bcr_actif.nom_cle(nom)<>canonical)';
  after constant text:='where num=code and bcr_actif.nom_cle(regexp_replace(nom,''( *\[[^]]*\])+$'',''''))<>canonical)';
begin
  if md5(def)<>'b2927fa68b9035d3fe79b0807c235c47' then
    raise exception 'La fonction de liaison a changé. Vérifier la version avant migration.'; end if;
  if (length(def)-length(replace(def,before,'')))<>length(before) then
    raise exception 'Comparaison des candidats introuvable ou répétée.'; end if;
  execute replace(def,before,after);
end $$;
