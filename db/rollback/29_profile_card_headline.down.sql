-- Retrait de 29 : rétablit la carte de 23 (sans `headline`) et retire les fonctions du libellé. Aucune donnée.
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
    'national',coalesce(pos->'national','[]'),'season',season,'snapshot',pos->'snapshot');
end $$;
revoke all on function public.bcr_profile_card_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_profile_card_v1(text) to anon,authenticated;
drop function bcr_app.ranking_headline(jsonb,jsonb),bcr_app.ranking_board_name(text),bcr_app.ranking_place(text);
