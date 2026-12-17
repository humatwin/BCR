-- Retrait de 26 : rend bcr_find_events_v3 de la migration 25 (sans horizon) et retire la lecture du calendrier
-- à venir. Les lots « ts » déjà publiés restent (tournois réels, retirables à part si besoin).
drop function bcr_sync.upcoming_refresh(int),bcr_sync.upcoming_apply(bigint,text);
create or replace function public.bcr_find_events_v3(p_query text default null,p_scope text default 'main',
  p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id(); q text:=lower(btrim(p_query)); result jsonb;
  today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  mine text[]:='{}'; favs text[]:='{}'; hot_mine uuid[]:='{}'; hot_fav uuid[]:='{}';
begin
  if (p_query is not null and (length(q) not between 2 and 100 or p_query~'[[:cntrl:]]'))
    or p_scope is null or p_scope not in ('main','other','all')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.favorite_error('invalid_input'); end if;
  if account is not null and bcr_app.favorite_account(account) then
    mine:=bcr_app.my_profiles(account);
    favs:=bcr_app.my_favorites(account);
    select coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(mine)),'{}'),
           coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(favs)),'{}')
      into hot_mine,hot_fav
      from bcr_actif.participations where id_bcr=any(mine||favs) and jour>=today-45;
  end if;
  with t as (
    select distinct on(tid) tid id,btrim(title) title,starts_on,ends_on,bcr_app.event_circuit(title,organizer) circuit
    from bcr_sync.tournaments order by tid,batch desc
  ), ranked as (
    select t.*,
      case when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_mine) then 0
           when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_fav) then 1 else 2 end prio
    from t where (q is null or strpos(lower(t.title),q)>0)
      and (p_scope='all' or (p_scope='main')=(t.circuit is not null))
  ), page as (
    select * from ranked order by prio,starts_on desc nulls last,id limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'starts_on',p.starts_on,'ends_on',p.ends_on,
      'circuit',p.circuit,'relation',case p.prio when 0 then 'mine' when 1 then 'favorite' end,
      'favorites',coalesce(fv.items,'[]'),'favorites_count',coalesce(fv.n,0))
      order by p.prio,p.starts_on desc nulls last,p.id),'[]') into result
  from page p
  left join lateral (
    select count(*) n,jsonb_agg(jsonb_build_object('id_bcr',x.id_bcr,'name',x.nom) order by lower(x.nom),x.id_bcr)
      filter (where x.k<=5) items
    from (select d.id_bcr,d.nom,row_number() over(order by lower(d.nom),d.id_bcr) k
      from (select distinct id_bcr from bcr_actif.participations where tournoi=p.id and id_bcr=any(favs)) pp
      join bcr_app.directory d using(id_bcr)) x
  ) fv on cardinality(favs)>0;
  return jsonb_build_object('ok',true,'items',result,'scope',p_scope,'priority_days',14);
end $$;

revoke all on function public.bcr_find_events_v3(text,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.bcr_find_events_v3(text,text,integer,integer) to anon,authenticated;
