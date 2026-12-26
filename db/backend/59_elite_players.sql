-- 59 • Joueurs Élite d'une liste, en un appel. Requiert 22. Une transaction. Aucune table ni RPC existante modifiée.
-- Avant : l'app appelait bcr_profile_v1 pour chaque nom affiché, seulement pour savoir si une division vaut 6 (Élite).
-- Même règle que la fiche : palier actuel (dernière semaine) d'au moins une discipline, version active des divisions.
-- Une fiche inconnue ou masquée n'est jamais renvoyée : l'app retire alors sa mise en évidence, comme avant.
-- Retrait : db/rollback/59_elite_players.down.sql.
create function public.bcr_elite_players_v1(p_players text[])
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_players is null or cardinality(p_players)>100 then return bcr_app.profile_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((
    select jsonb_agg(d.id_bcr order by d.id_bcr)
    from bcr_app.directory d
    where d.id_bcr=any(p_players) and exists(
      select from bcr_stats.division_versions v
      cross join lateral (
        select distinct on(s.pool) s.tier from bcr_stats.divisions_v1 s
        where s.version=v.version and s.player=d.id_bcr order by s.pool,s.period_start desc) c
      where v.active and c.tier=6)),'[]'));
end $$;
revoke all on function public.bcr_elite_players_v1(text[]) from public,anon,authenticated;
grant execute on function public.bcr_elite_players_v1(text[]) to anon,authenticated;
comment on function public.bcr_elite_players_v1(text[]) is
  'Migration 59 : parmi 100 fiches au plus, celles qui sont Élite dans au moins une discipline.';
