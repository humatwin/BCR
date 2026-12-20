-- Retrait de 41 : rétablit le validateur de l'étape 10. Les clés déjà écrites restent dans `fields`
-- (lecture tolérante) ; les effacer exige l'accord du propriétaire.
create or replace function bcr_app.valid_profile_patch(patch jsonb) returns boolean
language plpgsql immutable set search_path=pg_catalog as $$
declare k text; v jsonb; s text;
begin
  if patch is null or jsonb_typeof(patch)<>'object' or patch='{}' or octet_length(patch::text)>5000 then return false; end if;
  for k,v in select * from jsonb_each(patch) loop
    if k not in ('avatar','cover','bio','city','province','club','hand','disciplines','racket_brand',
      'racket_model','sponsors','instagram','tiktok','youtube') then return false; end if;
    if v='null'::jsonb then continue; end if;
    if k in ('disciplines','sponsors') then
      if jsonb_typeof(v)<>'array' then return false; end if;
      if jsonb_array_length(v)>10 or jsonb_array_length(v)<>(select count(distinct value) from jsonb_array_elements(v))
         or exists(select from jsonb_array_elements(v) x where jsonb_typeof(x)<>'string'
           or length(btrim(x#>>'{}')) not between 1 and 80 or (x#>>'{}')~'[<>[:cntrl:]]'
           or (k='disciplines' and x#>>'{}' not in ('singles','doubles','mixed')))
         then return false; end if;
      continue;
    end if;
    if jsonb_typeof(v)<>'string' then return false; end if;
    s:=v#>>'{}';
    if s<>btrim(s) or s='' or s~'[<>[:cntrl:]]' or length(s)>(case when k='bio' then 500 else 120 end)
      or (k='province' and s not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT'))
      or (k='hand' and s not in ('left','right','both'))
      or (k in ('avatar','cover') and s !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
      or (k='instagram' and s !~ '^https://(www[.])?instagram[.]com/[a-zA-Z0-9_.]+/?$')
      or (k='tiktok' and s !~ '^https://(www[.])?tiktok[.]com/@[a-zA-Z0-9_.]+/?$')
      or (k='youtube' and s !~ '^https://(www[.])?youtube[.]com/(@|channel/)[a-zA-Z0-9_.-]+/?$')
    then return false; end if;
  end loop;
  return true;
end $$;
revoke all on function bcr_app.valid_profile_patch(jsonb) from public,anon,authenticated,service_role;
