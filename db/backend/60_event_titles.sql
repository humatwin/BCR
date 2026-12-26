-- 60 • Titres de plusieurs tournois, en un appel. Requiert 15. Une transaction. Aucune table ni RPC existante modifiée.
-- Avant : la fiche d'un joueur appelait bcr_event_status_v1 pour chaque tournoi de sa chronologie, seulement pour
-- son titre. Cette RPC recompte aussi toutes les rencontres de chaque journée.
-- Même titre que bcr_app.event_title : celui du lot le plus récent. Un tournoi sans titre n'est pas renvoyé.
-- Retrait : db/rollback/60_event_titles.down.sql.
create function public.bcr_event_titles_v1(p_events uuid[])
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_events is null or cardinality(p_events)>100 then return bcr_app.safety_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((
    select jsonb_agg(jsonb_build_object('id',x.tid,'title',x.title) order by x.tid) from (
      select distinct on(t.tid) t.tid,btrim(t.title) title from bcr_sync.tournaments t
      where t.tid=any(p_events) order by t.tid,t.batch desc) x
    where x.title is not null),'[]'));
end $$;
revoke all on function public.bcr_event_titles_v1(uuid[]) from public,anon,authenticated;
grant execute on function public.bcr_event_titles_v1(uuid[]) to anon,authenticated;
comment on function public.bcr_event_titles_v1(uuid[]) is
  'Migration 60 : titre de chaque tournoi connu, 100 tournois au plus.';
