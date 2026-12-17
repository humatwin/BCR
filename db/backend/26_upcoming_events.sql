-- Migration 26 : tournois des deux prochaines semaines dans l'onglet Tournois (demande de JN, 2026-12-16).
-- Dépend de la migration 25 (bcr_find_events_v3) et de la reprise de l'historique (db/historique.sql :
-- source « ts », bcr_sync.history_search_items). Aucune table nouvelle, aucun coût.
--
-- 1. bcr_sync.upcoming_apply : range dans un lot les tournois d'une page de recherche tournamentsoftware
--    (lecteur pur, testé sans réseau).
-- 2. bcr_sync.upcoming_refresh(p_days) : lit le calendrier de tournamentsoftware d'aujourd'hui à
--    aujourd'hui + p_days (14 par défaut), par plages de 7 jours (au plus 50 résultats par recherche :
--    une plage pleine est relue jour par jour). Mêmes règles que la reprise : une seconde de pause entre
--    deux lectures, arrêt sur toute réponse autre que 200 (dont 401, 403 et 429). Un lot « ts » n'est
--    publié que s'il est complet ; sinon il est rejeté et ses tournois ne sont pas gardés. Aucun match
--    lu : un tournoi à venir n'en a pas. Le staging n'a pas pg_cron : la relance quotidienne reste à
--    planifier avec l'accord du propriétaire.
-- 3. bcr_find_events_v3 (remplacée, même signature, même ordre) : les tournois qui commencent plus de
--    14 jours après aujourd'hui (Montréal) n'apparaissent pas. Champ horizon_days ajouté.

create or replace function bcr_sync.upcoming_apply(p_run bigint,html text) returns int
language plpgsql set search_path=pg_catalog,bcr_sync as $$
declare nr int:=0; t record;
begin
  if not exists(select from runs where id=p_run and src='ts' and state='pending') then raise exception 'lot inconnu'; end if;
  for t in select * from history_search_items(html) loop
    insert into tournaments(batch,tid,title,organizer,city,date_raw,starts_on,ends_on,search_key)
    values(p_run,t.tid,t.title,t.organizer,t.city,t.date_raw,t.starts_on,t.ends_on,norm(concat_ws(' ',t.title,t.organizer,t.city)))
    on conflict do nothing;
    nr:=nr+1;
  end loop;
  return nr;
end $$;

create or replace function bcr_sync.upcoming_refresh(p_days int default 14) returns jsonb
language plpgsql set search_path=pg_catalog,bcr_sync,extensions as $$
declare
  today date:=(now() at time zone 'America/Montreal')::date; rid bigint; w date; d date; nr int;
  windows date[]:='{}'; spans int[]:='{}'; i int:=1; reads int:=0; r extensions.http_response; e text;
begin
  if p_days is null or p_days not between 1 and 31 then raise exception 'p_days entre 1 et 31'; end if;
  if not pg_try_advisory_xact_lock(63982574) then return jsonb_build_object('busy',true); end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','45');
  insert into runs(src,url,state) values('ts','https://badmintoncanada.tournamentsoftware.com/find/tournament','pending')
    returning id into rid;
  for w in select generate_series(today,today+p_days,interval '7 days')::date loop
    windows:=windows||w; spans:=spans||least(7,today+p_days-w+1);
  end loop;
  begin
    while i<=cardinality(windows) loop
      if reads>0 then perform pg_sleep(1); end if;
      reads:=reads+1;
      if reads>40 then raise exception 'trop de lectures'; end if;
      r:=extensions.http(('POST','https://badmintoncanada.tournamentsoftware.com/find/tournament/DoSearch',
        array[extensions.http_header('X-Requested-With','XMLHttpRequest')],'application/x-www-form-urlencoded',
        format('Page=3&TournamentExtendedFilter.SportID=2&TournamentFilter.DateFilterType=0&TournamentFilter.StartDate=%s&TournamentFilter.EndDate=%s&TournamentFilter.Q=&TournamentExtendedFilter.StatusFilterID=false',
          to_char(windows[i],'YYYY-MM-DD'),to_char(windows[i]+spans[i]-1,'YYYY-MM-DD')))::extensions.http_request);
      if r.status is distinct from 200 or r.content is null then raise exception 'HTTP %',r.status; end if;
      nr:=upcoming_apply(rid,r.content);
      -- Au plus 50 résultats par recherche : une plage pleine est relue jour par jour.
      if nr>=50 and spans[i]>1 then
        for d in select generate_series(windows[i],windows[i]+spans[i]-1,interval '1 day')::date loop
          windows:=windows||d; spans:=spans||1;
        end loop;
      elsif nr>=50 then raise exception 'plafond de 50 résultats atteint sur une journée';
      end if;
      i:=i+1;
    end loop;
  exception when others then
    -- Les tournois du lot sont annulés avec ce bloc : un lot rejeté ne laisse rien dans le calendrier.
    get stacked diagnostics e=message_text;
    update runs set state='rejected',reason=left(e,180) where id=rid;
    return jsonb_build_object('ok',false,'run',rid,'reason',left(e,180),'read',reads);
  end;
  update runs set state='published',version_id=id,n=(select count(*) from tournaments where batch=rid) where id=rid;
  return jsonb_build_object('ok',true,'run',rid,'read',reads,'tournaments',(select n from runs where id=rid),
    'from',today,'to',today+p_days);
end $$;

revoke all on function bcr_sync.upcoming_apply(bigint,text),bcr_sync.upcoming_refresh(int)
  from public,anon,authenticated,service_role;

create or replace function public.bcr_find_events_v3(p_query text default null,p_scope text default 'main',
  p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id(); q text:=lower(btrim(p_query)); result jsonb;
  today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  horizon constant int:=14; mine text[]:='{}'; favs text[]:='{}'; hot_mine uuid[]:='{}'; hot_fav uuid[]:='{}';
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
      -- Migration 26 : rien au-delà de l'horizon (14 jours) ; les tournois sans date restent.
      and (t.starts_on is null or t.starts_on<=today+horizon)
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
  return jsonb_build_object('ok',true,'items',result,'scope',p_scope,'priority_days',14,'horizon_days',horizon);
end $$;

revoke all on function public.bcr_find_events_v3(text,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.bcr_find_events_v3(text,text,integer,integer) to anon,authenticated;
