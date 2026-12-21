-- Migration 51 • BCR Photos : attribuer des joueurs différents à chaque photo d'un lot, en un seul appel (staging).
-- Demande du propriétaire, 2026-12-21 : dans un lot, le photographe doit pouvoir dire quelle photo appartient à quel
-- joueur ; chaque photo va ensuite sur le profil de ses joueurs seulement. bcr_media_attribute_many_v1 (28) donne la
-- même attribution à toute la sélection : elle reste inchangée. La nouvelle fonction reçoit une attribution par photo
-- et réutilise exactement les règles de bcr_app.media_attribute (1 à 4 joueurs, fiche existante, retrait d'un nom
-- respecté, rencontre validée facultative, journal des corrections). Un appel du quota par lot.

do $$ begin
  if to_regprocedure('bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text)') is null
    then raise exception 'Migration 28 requise' using errcode='55000'; end if;
  if to_regprocedure('public.bcr_media_attribute_each_v1(jsonb,uuid)') is not null
    then raise exception 'Migration 51 déjà installée' using errcode='55000'; end if;
end $$;

-- p_items : [{"media":"<uuid>","players":["<id_bcr>",…],"day":"AAAA-MM-JJ","match":"…"}, …]
-- "day" et "match" sont facultatifs (ensemble). p_event : tournoi commun au lot, facultatif.
create function public.bcr_media_attribute_each_v1(p_items jsonb,p_event uuid default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); item jsonb; id uuid; players text[]; d date; results jsonb:='[]';
  r jsonb; max_items int;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select bulk_size into strict max_items from bcr_app.photo_tool_limits where singleton;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items) not between 1 and max_items
    or exists(select from jsonb_array_elements(p_items) x where jsonb_typeof(x)<>'object'
      or not (x ? 'media') or jsonb_typeof(x->'media')<>'string' or (x->>'media') !~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$'
      or (x ? 'players' and (jsonb_typeof(x->'players')<>'array'
        or exists(select from jsonb_array_elements(x->'players') p where jsonb_typeof(p)<>'string')))
      or (x ? 'day' and (jsonb_typeof(x->'day')<>'string' or (x->>'day') !~ '^\d{4}-\d{2}-\d{2}$'))
      or (x ? 'match' and jsonb_typeof(x->'match')<>'string')
      or exists(select from jsonb_object_keys(x) k where k not in ('media','players','day','match')))
    or (select count(distinct x->>'media') from jsonb_array_elements(p_items) x)<>jsonb_array_length(p_items)
    then return bcr_app.media_error('invalid_input'); end if;
  for item in select x from jsonb_array_elements(p_items) x loop
    id:=(item->>'media')::uuid;
    players:=coalesce(array(select jsonb_array_elements_text(item->'players')),'{}');
    d:=null; r:=null;
    if item ? 'day' then
      begin d:=(item->>'day')::date; exception when others then r:=bcr_app.media_error('invalid_input'); end;
    end if;
    if r is null then r:=bcr_app.media_attribute(account,id,players,p_event,d,item->>'match'); end if;
    results:=results||jsonb_build_array(case when (r->>'ok')::boolean
      then jsonb_build_object('media_id',id,'ok',true,'players',to_jsonb(players))
      else jsonb_build_object('media_id',id)||r end);
  end loop;
  return jsonb_build_object('ok',true,'items',results,
    'attributed',(select count(*) from jsonb_array_elements(results) x where (x->>'ok')::boolean));
end $$;
revoke all on function public.bcr_media_attribute_each_v1(jsonb,uuid) from public,anon,authenticated,service_role;
grant execute on function public.bcr_media_attribute_each_v1(jsonb,uuid) to authenticated;
