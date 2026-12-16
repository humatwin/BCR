-- Retrait de 24 : rien à protéger (aucune donnée). Rend à bcr_find_profiles_v1 l'ordre du correctif
-- bcr_profiles_v1_search_words (début du nom, puis alphabétique), sans les trois champs ajoutés.
drop function public.bcr_find_events_v3(text,text,integer,integer),bcr_app.event_circuit(text,text);
create or replace function public.bcr_find_profiles_v1(p_query text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[];
begin
  if p_query is null or length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.profile_error('invalid_input'); end if;
  words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
  if cardinality(words)=0 then return bcr_app.profile_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind) order by first desc,lower(name),id_bcr),'[]') into result from (
    select id_bcr,nom as name,case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end as kind,
      starts_with(bcr_sync.norm(nom),array_to_string(words,' ')) first
    from bcr_app.directory d
    where not exists(select from unnest(words) w where position(' '||w in ' '||bcr_sync.norm(d.nom))=0)
    order by 4 desc,lower(nom),id_bcr limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;
drop function bcr_app.player_prominence(text,date);
