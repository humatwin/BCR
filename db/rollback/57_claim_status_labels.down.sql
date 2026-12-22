-- Retrait de 57 : rétablit exactement bcr_claim_profile_v1 de 52. Les associations déjà faites sont conservées.
do $$
declare f constant regprocedure:='public.bcr_claim_profile_v1(text,text)'; def text:=pg_get_functiondef(f);
  before constant text:='where num=code and bcr_actif.nom_cle(nom)<>canonical)';
  after constant text:='where num=code and bcr_actif.nom_cle(regexp_replace(nom,''( *\[[^]]*\])+$'',''''))<>canonical)';
begin
  if strpos(def,after)=0 then raise exception 'Migration 57 absente ou fonction modifiée depuis.'; end if;
  execute replace(def,after,before);
  if md5(pg_get_functiondef(f))<>'b2927fa68b9035d3fe79b0807c235c47' then
    raise exception 'La fonction rétablie diffère de celle de 52.'; end if;
end $$;
