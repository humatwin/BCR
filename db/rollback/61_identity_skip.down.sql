-- Retrait de 61 : rétablit exactement rapprocher() de 49, qui refait tout à chaque passage. Aucun match touché.
do $$
declare f constant regprocedure:='bcr_actif.rapprocher()'; def text:=pg_get_functiondef(f); a int; b int;
  fin constant text:='empreinte=excluded.empreinte,complet_le=excluded.complet_le;';
begin
  a:=strpos(def,E'\n-- Migration 61 :'); b:=strpos(def,fin);
  if a=0 or b<a then raise exception 'Migration 61 absente ou fonction modifiée depuis.'; end if;
  def:=overlay(def placing '' from a for b+length(fin)-a);
  execute replace(def,'declare vue text; m record;','declare m record;');
  if md5(pg_get_functiondef(f))<>'ade06e3735b01b4b25dce0c42e239317' then
    raise exception 'La fonction rétablie diffère de celle de 49.'; end if;
end $$;
drop function bcr_actif.rapprocher_empreinte();
drop table bcr_actif.rapprochement_etat;
drop index bcr_actif.observations_a_rapprocher;
