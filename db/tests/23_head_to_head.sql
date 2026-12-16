-- Suite 23 : face-à-face, simple seulement. Lecture seule, sur les données du staging, dans une transaction annulée.
-- Contrôles : droits, entrées refusées, cohérence avec bcr_stats.summary_v1 et seats_v1, ordre, pagination.
begin;
do $$
declare p text; o text; a jsonb; b jsonb; c jsonb; n int; s jsonb;
begin
  if not has_function_privilege('anon','public.bcr_head_to_head_v1(text,text,integer,integer)','execute')
    or not has_function_privilege('authenticated','public.bcr_head_to_head_v1(text,text,integer,integer)','execute')
    or not (select prosecdef and 'search_path=pg_catalog'=any(proconfig) from pg_proc
            where oid='public.bcr_head_to_head_v1(text,text,integer,integer)'::regprocedure)
    then raise exception 'droits ou search_path'; end if;

  select player into p from bcr_stats.seats_v1 s join bcr_app.directory d on d.id_bcr=s.player
    where jsonb_array_length(s.roster)=2 group by player order by count(*) desc,player limit 1;
  if p is null then raise notice 'aucun match publié : suite ignorée'; return; end if;

  -- Entrées refusées.
  if public.bcr_head_to_head_v1(p,p)->>'code'<>'invalid_input'
    or public.bcr_head_to_head_v1(p,null,0)->>'code'<>'invalid_input'
    or public.bcr_head_to_head_v1(p,null,51)->>'code'<>'invalid_input'
    or public.bcr_head_to_head_v1(p,null,10,-1)->>'code'<>'invalid_input'
    or public.bcr_head_to_head_v1('BCR-00000000-0000-0000-0000-000000000000')->>'code'<>'unavailable'
    or public.bcr_head_to_head_v1(p,'BCR-00000000-0000-0000-0000-000000000000')->>'code'<>'unavailable'
    then raise exception 'entrées invalides acceptées'; end if;

  -- Liste : carrière juste, total juste, ordre par nombre de matchs décroissant, pagination.
  a:=public.bcr_head_to_head_v1(p,null,5);
  if (a->'career'->>'matches')::int<>(select count(*) from bcr_stats.seats_v1 where player=p and jsonb_array_length(roster)=2)
    or (a->'career'->>'wins')::int<>(select count(*) from bcr_stats.seats_v1 where player=p and won and jsonb_array_length(roster)=2)
    then raise exception 'carrière %',a->'career'; end if;
  select count(distinct x) into n from bcr_stats.seats_v1 s, unnest(s.opponents) x
    join bcr_app.directory d on d.id_bcr=x where s.player=p and jsonb_array_length(s.roster)=2;
  if (a->>'total')::int<>n then raise exception 'total % <> %',a->>'total',n; end if;
  if jsonb_array_length(a->'opponents')<>least(5,n)
    or (n>5 and (a->>'next_offset')::int<>5) or (n<=5 and a->>'next_offset' is not null)
    then raise exception 'pagination %',a; end if;
  if exists(select from jsonb_array_elements(a->'opponents') with ordinality e(v,i)
            join jsonb_array_elements(a->'opponents') with ordinality f(w,j) on j=i+1
            where (v->>'matches')::int<(w->>'matches')::int)
    then raise exception 'ordre'; end if;
  if exists(select from jsonb_array_elements(a->'opponents') e(v)
            where (v->>'wins')::int+(v->>'losses')::int<>(v->>'matches')::int or v->>'name' is null)
    then raise exception 'bilan par adversaire'; end if;
  b:=public.bcr_head_to_head_v1(p,null,5,5);
  if n>5 and b#>>'{opponents,0,id_bcr}'=a#>>'{opponents,0,id_bcr}' then raise exception 'page 2'; end if;

  -- Détail : même bilan que les places de simple et que la ligne de la liste.
  o:=a#>>'{opponents,0,id_bcr}';
  c:=public.bcr_head_to_head_v1(p,o);
  select jsonb_build_object('matches',count(*),'wins',count(*) filter(where won)) into s
    from bcr_stats.seats_v1 where player=p and o=any(opponents) and jsonb_array_length(roster)=2;
  if (c->'summary'->>'matches')::int<>(s->>'matches')::int or (c->'summary'->>'wins')::int<>(s->>'wins')::int
    or (c->'summary'->>'matches')::int<>(a#>>'{opponents,0,matches}')::int
    or jsonb_array_length(c->'matches')<>(c->'summary'->>'matches')::int
    then raise exception 'détail % / %',c->'summary',s; end if;
  if (c->'opponent_career'->>'matches')::int<>(select count(*) from bcr_stats.seats_v1 where player=o and jsonb_array_length(roster)=2)
    then raise exception 'carrière adversaire'; end if;
  -- Chaque match nomme les deux joueurs, du bon côté, et le plus récent vient d'abord.
  if exists(select from jsonb_array_elements(c->'matches') m(v)
            where not (v->'sides'->(v->>'side')) @> jsonb_build_array(jsonb_build_object('id_bcr',p))
               or (v->'sides'->(case when v->>'side'='A' then 'B' else 'A' end))
                  @> jsonb_build_array(jsonb_build_object('id_bcr',o)) is not true
               or jsonb_array_length(v->'games')<1
               or jsonb_array_length(v->'sides'->'A')<>1 or jsonb_array_length(v->'sides'->'B')<>1)
    then raise exception 'côtés'; end if;
  if exists(select from jsonb_array_elements(c->'matches') with ordinality e(v,i)
            join jsonb_array_elements(c->'matches') with ordinality f(w,j) on j=i+1
            where v->>'day'<w->>'day')
    then raise exception 'ordre des matchs'; end if;
  raise notice 'suite 23 réussie : % adversaires, % face-à-face', n, c->'summary'->>'matches';
end $$;
rollback;
