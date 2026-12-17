-- 29 • Carte de partage : libellé du meilleur classement. Une transaction après 23.
-- Demande du propriétaire (2026-12-17, groupe C de TASKS.md) : le texte de la carte doit décrire le vrai
-- meilleur classement de chaque athlète, avec sa portée (« #1 au Québec », « #1 au Canada »), sans confusion.
--  1. Candidats : tous les rangs de `bcr_ranking_position_v1` (BCR : Canada ou province, toutes catégories ou
--     catégorie d'âge) et les rangs officiels de Badminton Canada de l'édition publiée.
--  2. Meilleur = plus petit rang. À rang égal : Canada avant province, toutes catégories avant une catégorie d'âge,
--     Badminton Canada avant BCR, simple puis double, mixte et enfin général.
--  3. `bcr_profile_card_v1` reçoit le champ `headline` (nul sans rang). Les autres champs ne changent pas.
-- Aucune table, aucun cron, fournisseur ni coût.
do $$ begin
  if to_regprocedure('public.bcr_profile_card_v1(text)') is null
  then raise exception 'La migration 23 doit être installée avant 29' using errcode='55000'; end if;
  if to_regprocedure('bcr_app.ranking_headline(jsonb,jsonb)') is not null
  then raise exception '29 est déjà installée' using errcode='55000'; end if;
end $$;

-- Portée géographique en toutes lettres, avec la bonne préposition française.
create function bcr_app.ranking_place(p_area text) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select case upper(coalesce(p_area,''))
    when '' then '{"fr":"au Canada","en":"in Canada"}'
    when 'QC' then '{"fr":"au Québec","en":"in Quebec"}'
    when 'ON' then '{"fr":"en Ontario","en":"in Ontario"}'
    when 'BC' then '{"fr":"en Colombie-Britannique","en":"in British Columbia"}'
    when 'AB' then '{"fr":"en Alberta","en":"in Alberta"}'
    when 'SK' then '{"fr":"en Saskatchewan","en":"in Saskatchewan"}'
    when 'MB' then '{"fr":"au Manitoba","en":"in Manitoba"}'
    when 'NB' then '{"fr":"au Nouveau-Brunswick","en":"in New Brunswick"}'
    when 'NS' then '{"fr":"en Nouvelle-Écosse","en":"in Nova Scotia"}'
    when 'PE' then '{"fr":"à l''Île-du-Prince-Édouard","en":"in Prince Edward Island"}'
    when 'NL' then '{"fr":"à Terre-Neuve-et-Labrador","en":"in Newfoundland and Labrador"}'
    when 'YT' then '{"fr":"au Yukon","en":"in Yukon"}'
    when 'NT' then '{"fr":"aux Territoires du Nord-Ouest","en":"in the Northwest Territories"}'
    when 'NU' then '{"fr":"au Nunavut","en":"in Nunavut"}'
    else jsonb_build_object('fr','· '||p_area,'en','· '||p_area) end::jsonb $$;

create function bcr_app.ranking_board_name(p_board text) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select case p_board
    when 'MS' then '{"fr":"Simple messieurs","en":"Men''s singles"}'
    when 'WS' then '{"fr":"Simple dames","en":"Women''s singles"}'
    when 'MD' then '{"fr":"Double messieurs","en":"Men''s doubles"}'
    when 'WD' then '{"fr":"Double dames","en":"Women''s doubles"}'
    when 'XD' then '{"fr":"Double mixte","en":"Mixed doubles"}'
    when 'OM' then '{"fr":"Général messieurs","en":"Men''s overall"}'
    when 'OW' then '{"fr":"Général dames","en":"Women''s overall"}'
    else jsonb_build_object('fr',p_board,'en',p_board) end::jsonb $$;

-- Meilleur rang parmi les positions BCR et les rangs Badminton Canada, avec ses libellés.
create function bcr_app.ranking_headline(p_positions jsonb, p_national jsonb) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  with c as (
    select 'bcr' source, x->>'board' board, x->>'scope' scope,
           case when x->>'scope'='province' then x->>'area' end area, x->>'age' age,
           (x->>'rank')::int rank, (x->>'of')::int total, null::text week
      from jsonb_array_elements(case jsonb_typeof(p_positions) when 'array' then p_positions else '[]' end) x
     where x->>'scope' in ('canada','province') and jsonb_typeof(x->'rank')='number' and (x->>'rank')::int>0
       and (x->>'scope'='canada' or nullif(x->>'area','') is not null)
    union all
    select 'badminton_canada', x->>'board', 'canada', null, null, (x->>'rank')::int, null, x->>'week'
      from jsonb_array_elements(case jsonb_typeof(p_national) when 'array' then p_national else '[]' end) x
     where jsonb_typeof(x->'rank')='number' and (x->>'rank')::int>0 and x->>'board' is not null
  ), best as (
    select * from c
     order by rank, (scope='province'), (age is not null), (source='bcr'),
              array_position(array['MS','WS','MD','WD','XD','OM','OW'],board) nulls last, age, area
     limit 1
  )
  select jsonb_build_object('rank',rank,'of',total,'board',board,'scope',scope,'area',area,'age',age,
      'source',source,'week',week,
      'label',jsonb_build_object(
        'fr','#'||rank||coalesce(' '||age,'')||' '||(bcr_app.ranking_place(area)->>'fr'),
        'en','#'||rank||coalesce(' '||age,'')||' '||(bcr_app.ranking_place(area)->>'en')),
      'detail',jsonb_build_object(
        'fr',(bcr_app.ranking_board_name(board)->>'fr')||' · '||
             case source when 'bcr' then 'Classement BCR' else 'Classement Badminton Canada' end,
        'en',(bcr_app.ranking_board_name(board)->>'en')||' · '||
             case source when 'bcr' then 'BCR ranking' else 'Badminton Canada ranking' end))
    from best $$;

-- Même carte que 23, plus `headline`. Corps identique à 23 hormis le calcul du libellé.
create or replace function public.bcr_profile_card_v1(p_player text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare prof jsonb; pos jsonb; info jsonb; since date:=(statement_timestamp() at time zone 'America/Toronto')::date-365;
  season jsonb; ratings jsonb;
begin
  if p_player is null or length(p_player) not between 1 and 60 then return bcr_app.favorite_error('invalid_input'); end if;
  prof:=public.bcr_profile_v1(p_player);
  if (prof->>'ok')::boolean is not true then return bcr_app.favorite_error('unavailable'); end if;
  pos:=public.bcr_ranking_position_v1(p_player);
  info:=coalesce(prof->'fields','{}');
  select coalesce(jsonb_agg(r||jsonb_build_object('provisional',coalesce(v.provisional,(r->>'matches')::int<15))
      order by r->>'pool'),'[]') into ratings
    from jsonb_array_elements(coalesce(prof->'ratings','[]')) r
    left join bcr_app.ratings v on v.id_bcr=p_player and v.pool=r->>'pool' and v.version=r->>'version';
  select jsonb_build_object('since',since,'matches',count(*),'wins',count(*) filter (where won),
      'losses',count(*) filter (where not won)) into season
    from bcr_stats.seats_v1 where player=p_player and jour>=since;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'name',prof->>'name','kind',prof->>'kind',
    'avatar',info->'avatar','cover',info->'cover','club',info->'club','city',info->'city','province',info->'province',
    'instagram',info->'instagram','ratings',ratings,
    'rankings',coalesce((select jsonb_agg(x order by x->>'board') from jsonb_array_elements(coalesce(pos->'positions','[]')) x
      where x->>'scope'='canada' and x->>'age' is null),'[]'),
    'national',coalesce(pos->'national','[]'),
    'headline',bcr_app.ranking_headline(pos->'positions',pos->'national'),
    'season',season,'snapshot',pos->'snapshot');
end $$;

revoke all on function bcr_app.ranking_place(text),bcr_app.ranking_board_name(text),
  bcr_app.ranking_headline(jsonb,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bcr_profile_card_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_profile_card_v1(text) to anon,authenticated;
