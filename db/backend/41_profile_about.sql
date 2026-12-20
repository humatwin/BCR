-- 41 • Fiche joueur : « À propos » rempli par l'athlète. Une transaction après 10 (et 40 sur staging).
-- Demande du propriétaire (2026-12-20) : chaque athlète renseigne son âge, sa ville, depuis quand il joue,
-- son idole et son style de jeu ; tout le monde les voit en bas de sa fiche.
--  1. `bcr_app.valid_profile_patch` accepte quatre clés de plus dans `profile_details.fields` :
--     `birth_year` (entier, 1920 à l'année en cours moins 4), `playing_since` (entier, 1950 à l'année en cours),
--     `idol` (texte, 80 caractères) et `play_style` (texte, 120 caractères). `city` existait déjà.
--     L'âge est conservé par l'année de naissance pour rester juste d'une année à l'autre.
--  2. Rien d'autre ne change : `bcr_update_profile_v1` écrit, `bcr_profile_v1` lit. La règle de l'étape 5
--     reste : les champs d'un compte mineur, suspendu ou sans titulaire ne sont montrés qu'au titulaire.
-- La fonction passe de IMMUTABLE à STABLE car elle lit la date du jour. Aucune table, aucun cron, aucun coût.
do $$ begin
  if to_regprocedure('public.bcr_update_profile_v1(text,jsonb,bigint)') is null
  then raise exception 'La migration 10 doit être installée avant 41' using errcode='55000'; end if;
  if position('playing_since' in pg_get_functiondef('bcr_app.valid_profile_patch(jsonb)'::regprocedure))>0
  then raise exception '41 est déjà installée' using errcode='55000'; end if;
end $$;

create or replace function bcr_app.valid_profile_patch(patch jsonb) returns boolean
language plpgsql stable set search_path=pg_catalog as $$
declare k text; v jsonb; s text; n numeric;
  this_year int:=extract(year from statement_timestamp() at time zone 'America/Toronto')::int;
begin
  if patch is null or jsonb_typeof(patch)<>'object' or patch='{}' or octet_length(patch::text)>5000 then return false; end if;
  for k,v in select * from jsonb_each(patch) loop
    if k not in ('avatar','cover','bio','city','province','club','hand','disciplines','racket_brand',
      'racket_model','sponsors','instagram','tiktok','youtube',
      'birth_year','playing_since','idol','play_style') then return false; end if;
    if v='null'::jsonb then continue; end if;
    -- Années : entiers seulement, jamais une chaîne ni une décimale.
    if k in ('birth_year','playing_since') then
      if jsonb_typeof(v)<>'number' then return false; end if;
      n:=(v#>>'{}')::numeric;
      if n<>trunc(n) or (k='birth_year' and n not between 1920 and this_year-4)
        or (k='playing_since' and n not between 1950 and this_year) then return false; end if;
      continue;
    end if;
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
    if s<>btrim(s) or s='' or s~'[<>[:cntrl:]]'
      or length(s)>(case when k='bio' then 500 when k='idol' then 80 else 120 end)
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
