-- 72 • Matchs publiés seulement dans les tableaux. Une transaction, après 71.
-- Mesuré sur 2018-2019 : 127 tournois sur 313 n'ont aucune page de matchs par jour ; plus de la moitié publient quand
-- même leurs tableaux. Quand un tournoi a ses pages par jour, elles contiennent déjà tous les matchs avec un score.
-- Même forme que les pages par jour : les neuf champs de bcr_actif.lire_matchs. Si le jour du match n'est pas publié,
-- le match est rangé au premier jour du tournoi et bloc vaut null (il vaut '' quand seule l'heure manque).
do $$ begin
  if to_regprocedure('bcr_archive.step(int,int)') is null then raise exception '71 doit être installée avant 72' using errcode='55000'; end if;
  if to_regprocedure('bcr_archive.read_draw(text,text)') is not null then raise exception '72 est déjà installée' using errcode='55000'; end if;
end $$;
-- draws : liste des tableaux d'un tournoi. draw : un tableau, span est alors son numéro.
alter table bcr_archive.queue drop constraint queue_kind_check,
  add constraint queue_kind_check check(kind in('search','index','day','draws','draw')),
  add column name text, add column page int not null default 1, add column pending jsonb;

-- Matchs d'un tableau. day est null si le jour n'est pas publié. Le terrain n'y est pas publié : lieu donne la durée seule. Les exemptions et les matchs jamais joués sont laissés.
create function bcr_archive.read_draw(p_html text,p_name text) returns table(day date,detail jsonb)
language sql stable set search_path=pg_catalog as $$
 with g as (select split_part(split_part(x,'nav-link__value">',2),'<',1) titre,x from regexp_split_to_table(p_html,'module-divider__body') with ordinality s(x,i) where i>1),
 f as (select titre,split_part(m,'match__body',1) entete,split_part(split_part(m,'match__body',2),'match__result',1) corps,
   split_part(m,'match__footer',1) v,substring(m from 'match__footer.*') pied from g cross join lateral regexp_split_to_table(x,'class="match-group__item"') with ordinality s(m,i) where i>1),
 c as (select f.*,coalesce(substring(pied from '([0-9]{4}-[0-9]{2}-[0-9]{2})')::date,case when titre ~ '^[A-Z][a-z]+ [0-9]{1,2}, [0-9]{4}$' then to_date(titre,'FMMonth FMDD, YYYY') end) jour,
   (select jsonb_agg(jsonb_build_array(a[1]::int,a[2]::int)) from regexp_matches(v,'<ul class="points">[[:space:]]*<li[^>]*>[[:space:]]*([0-9]+)[[:space:]]*</li>[[:space:]]*<li[^>]*>[[:space:]]*([0-9]+)','g') a) score,
   case when corps like '%match__row has-won%' then case when split_part(corps,'match__row has-won',1) like '%data-player-id%' then 'B' else 'A' end end gagnant,
   (select count(*) from regexp_split_to_table(corps,'class="match__row[ "]') with ordinality s(r,i) where i>1 and r like '%data-player-id%') equipes from f)
 select jour,jsonb_build_object('bloc',case when jour is not null then coalesce(substring(pied from '[0-9]{4}-[0-9]{2}-[0-9]{2} +([0-9]{1,2}:[0-9]{2} [AP]M)'),'') end,
  'tableau',p_name,'tour',substring(entete from '<span title="([^"]+)" class="nav-link"'),'lieu',substring(entete from 'title="Duration: ([^"]+)"'),
  'noms',array(select bcr_sync.clean(a[1]) from regexp_matches(corps,'data-player-id="[0-9]+"[^>]*><span class="nav-link__value">([^<]+)','g') a),
  'membres',array(select a[1] from regexp_matches(v,'T[12]P[12]MemberID=([A-Za-z0-9_-]+)','g') a),'score',score,'gagnant',gagnant,
  'special',v ~* '(walkover|retired|cancelled|>Bye<)')
 from c where equipes=2 and (gagnant is not null or score is not null or jour is not null)
$$;

-- Une fois tous les tableaux d'un tournoi lus, range ses matchs par jour. Une journée lue à sa propre page n'est pas touchée.
create function bcr_archive.close_draws(p_tid uuid) returns int
language plpgsql set search_path=pg_catalog as $$
declare r record; c int:=0; begin
 if exists(select from bcr_archive.queue where tid=p_tid and kind in('draws','draw') and state in('todo','blocked')) then return 0; end if;
 for r in select coalesce((m->>0)::date,t.starts_on) d,jsonb_agg(m->1) j from bcr_archive.queue q join bcr_archive.tournaments t using(tid) cross join lateral jsonb_array_elements(q.pending) m
   where q.tid=p_tid and q.kind='draw' group by 1 loop
  if not exists(select from bcr_archive.queue where tid=p_tid and kind='day' and day=r.d) then c:=c+bcr_archive.store_day(p_tid,r.d,r.j); end if;
 end loop;
 update bcr_archive.queue set pending=null where tid=p_tid and kind='draw' and pending is not null;
 return c;
end $$;

-- Range une page lue. Séparée de step() pour être vérifiée sans réseau.
create or replace function bcr_archive.apply(p_item bigint,p_status int,p_html text) returns int
language plpgsql set search_path=pg_catalog as $$
declare q bcr_archive.queue; c int:=0; note text; begin
 select * into q from bcr_archive.queue where id=p_item for update;
 if not found then raise exception 'élément inconnu'; end if;
 if p_status is distinct from 200 or p_html is null then raise exception 'HTTP %',p_status; end if;
 if q.kind='search' then
  insert into bcr_archive.tournaments(tid,title,organizer,city,starts_on,ends_on,date_raw)
   select distinct on(1) t.tid,t.title,t.organizer,t.city,t.starts_on,t.ends_on,t.date_raw from bcr_sync.history_search_items(p_html) t order by 1 on conflict do nothing;
  select count(*) into c from bcr_sync.history_search_items(p_html);
  insert into bcr_archive.queue(kind,tid) select distinct 'index',t.tid from bcr_sync.history_search_items(p_html) t
   where t.ends_on<current_date-7 and t.title !~* 'cancel+ed|annul' on conflict do nothing;
  -- 50 résultats au plus par recherche : une semaine pleine est relue jour par jour.
  if c>=50 and q.span>1 then insert into bcr_archive.queue(kind,day,span) select 'search',q.day+g,1 from generate_series(0,q.span-1) g on conflict do nothing;
  elsif c>=50 then note:='plafond de 50 résultats atteint sur une journée'; end if;
 elsif q.kind='index' then
  if position(lower(q.tid::text) in lower(p_html))=0 then raise exception 'tournoi non confirmé'; end if;
  insert into bcr_archive.queue(kind,tid,day) select 'day',q.tid,x from bcr_sync.history_days(p_html,q.tid) x where x<current_date-7 on conflict do nothing;
  select count(*) into c from bcr_sync.history_days(p_html,q.tid);
  -- Sans page par jour, les matchs peuvent être publiés dans les tableaux seulement.
  if c=0 then note:='aucune journée publiée'; insert into bcr_archive.queue(kind,tid) values('draws',q.tid) on conflict do nothing; end if;
 elsif q.kind='draws' then
  if position(lower(q.tid::text) in lower(p_html))=0 or position('<h3>Draws</h3>' in p_html)=0 then raise exception 'liste de tableaux non confirmée'; end if;
  insert into bcr_archive.queue(kind,tid,span,name) select distinct on(3) 'draw',q.tid,m[1]::int,bcr_sync.clean(m[2])
   from regexp_matches(p_html,'draw\.aspx\?id=[0-9A-Fa-f-]{36}&(?:amp;)?draw=([0-9]+)"[^>]*>([^<]*)<','g') m order by 3 on conflict do nothing;
  select count(distinct m[1]) into c from regexp_matches(p_html,'draw\.aspx\?id=[0-9A-Fa-f-]{36}&(?:amp;)?draw=([0-9]+)"','g') m;
  if c=0 then note:='aucun tableau publié'; end if;
 elsif q.kind='draw' then
  -- Le site répond 200 avec une page complète quand le tableau n'existe pas.
  if p_html ~* '<!doctype' then raise exception 'tableau non confirmé'; end if;
  select coalesce(q.pending,'[]')||coalesce(jsonb_agg(jsonb_build_array(m.day,m.detail)),'[]') into q.pending from bcr_archive.read_draw(p_html,q.name) m;
  c:=jsonb_array_length(q.pending);
  if p_html ~ ('pageNum='||(q.page+1)||'&') then
   update bcr_archive.queue set pending=q.pending,page=q.page+1,n=c,read_at=clock_timestamp() where id=p_item; return c; end if;
  update bcr_archive.queue set state='done',pending=q.pending,n=c,tries=tries+1,read_at=clock_timestamp(),reason=null where id=p_item;
  perform bcr_archive.close_draws(q.tid); return c;
 else
  if position(lower(q.tid::text) in lower(p_html))=0 or position(to_char(q.day,'FMMonth FMDD, YYYY') in p_html)=0 then raise exception 'page ou date non confirmée'; end if;
  c:=bcr_archive.store_day(q.tid,q.day,(select coalesce(jsonb_agg(to_jsonb(m)),'[]') from bcr_actif.lire_matchs(p_html) m));
 end if;
 update bcr_archive.queue set state='done',n=c,tries=tries+1,read_at=clock_timestamp(),reason=note where id=p_item;
 return c;
end $$;

-- Lit au plus p_max pages, pendant au plus p_seconds secondes.
create or replace function bcr_archive.step(p_max int default 30,p_seconds int default 50) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare q bcr_archive.queue; r extensions.http_response; site text:='https://badmintoncanada.tournamentsoftware.com'; t0 timestamptz:=clock_timestamp();
 pages int:=0; ok int:=0; e text; begin
 if p_max not between 1 and 60 or p_seconds not between 1 and 90 then raise exception 'limites invalides' using errcode='22023'; end if;
 -- Même verrou que historique.sql : jamais deux lectures à la fois.
 if not pg_try_advisory_xact_lock(63982573) then return jsonb_build_object('busy',true); end if;
 if exists(select from bcr_archive.queue where state='blocked') then return jsonb_build_object('blocked',true); end if;
 perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','25');
 while pages<p_max and clock_timestamp()-t0<make_interval(secs=>p_seconds) loop
  select * into q from bcr_archive.queue where state='todo' order by case kind when 'search' then 0 when 'index' then 1 when 'draws' then 2 when 'day' then 3 else 4 end,tid,id limit 1;
  exit when not found;
  if pages>0 then perform pg_sleep(1); end if;
  pages:=pages+1;
  begin
   if q.kind='search' then
    r:=extensions.http(('POST',site||'/find/tournament/DoSearch',array[extensions.http_header('X-Requested-With','XMLHttpRequest')],'application/x-www-form-urlencoded',
     format('Page=3&TournamentExtendedFilter.SportID=2&TournamentFilter.DateFilterType=0&TournamentFilter.StartDate=%s&TournamentFilter.EndDate=%s&TournamentFilter.Q=&TournamentExtendedFilter.StatusFilterID=false',
      to_char(q.day,'YYYY-MM-DD'),to_char(q.day+q.span-1,'YYYY-MM-DD')))::extensions.http_request);
   elsif q.kind='index' then r:=extensions.http_get(site||'/tournament/'||q.tid||'/Matches');
   elsif q.kind='draws' then r:=extensions.http_get(site||'/sport/draws.aspx?id='||q.tid);
   elsif q.kind='draw' then
    -- Onglet « Matches » du tableau, demandé comme le fait la page elle-même.
    r:=extensions.http(('GET',site||'/tournament/'||q.tid||'/Draw/'||q.span||'/GetMatchesContent?tabindex=1'||case when q.page>1 then '&pageNum='||q.page||'&drawid='||q.span else '' end,
     array[extensions.http_header('X-Requested-With','XMLHttpRequest')],null,null)::extensions.http_request);
   else r:=extensions.http_get(site||'/tournament/'||q.tid||'/matches/'||to_char(q.day,'YYYYMMDD')); end if;
   if r.status in(401,403,429) then
    update bcr_archive.queue set state='blocked',reason='refus du site : HTTP '||r.status,read_at=clock_timestamp() where id=q.id;
    return jsonb_build_object('blocked',true,'read',pages,'done',ok);
   end if;
   perform bcr_archive.apply(q.id,r.status,r.content); ok:=ok+1;
  exception when others then
   get stacked diagnostics e=message_text;
   update bcr_archive.queue set tries=tries+1,reason=left(e,180),read_at=clock_timestamp(),state=case when tries+1>=3 then 'failed' else 'todo' end where id=q.id;
   if q.kind='draw' then perform bcr_archive.close_draws(q.tid); end if;
  end;
 end loop;
 return jsonb_build_object('read',pages,'done',ok,'todo',(select count(*) from bcr_archive.queue where state='todo'));
end $$;

-- Tournois déjà lus sans page par jour : leurs tableaux sont à lire.
insert into bcr_archive.queue(kind,tid) select 'draws',tid from bcr_archive.queue where kind='index' and state='done' and n=0 on conflict do nothing;
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
