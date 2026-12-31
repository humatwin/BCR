-- Retrait de 72 : apply et step reprennent le corps de 71. Les matchs déjà rangés restent dans l'archive.
do $$ begin
  if to_regprocedure('bcr_archive.read_draw(text,text)') is null then raise exception '72 n''est pas installée' using errcode='55000'; end if;
  if exists(select from bcr_archive.queue where kind='draw' and state in('todo','blocked')) then raise exception 'Lecture en cours : retrait refusé' using errcode='55000'; end if;
end $$;
drop function bcr_archive.close_draws(uuid);
drop function bcr_archive.read_draw(text,text);
delete from bcr_archive.queue where kind in('draws','draw');
alter table bcr_archive.queue drop constraint queue_kind_check, add constraint queue_kind_check check(kind in('search','index','day')),
  drop column name, drop column page, drop column pending;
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
  if c=0 then note:='aucune journée publiée'; end if;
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
  select * into q from bcr_archive.queue where state='todo' order by case kind when 'search' then 0 when 'index' then 1 else 2 end,id limit 1;
  exit when not found;
  if pages>0 then perform pg_sleep(1); end if;
  pages:=pages+1;
  begin
   if q.kind='search' then
    r:=extensions.http(('POST',site||'/find/tournament/DoSearch',array[extensions.http_header('X-Requested-With','XMLHttpRequest')],'application/x-www-form-urlencoded',
     format('Page=3&TournamentExtendedFilter.SportID=2&TournamentFilter.DateFilterType=0&TournamentFilter.StartDate=%s&TournamentFilter.EndDate=%s&TournamentFilter.Q=&TournamentExtendedFilter.StatusFilterID=false',
      to_char(q.day,'YYYY-MM-DD'),to_char(q.day+q.span-1,'YYYY-MM-DD')))::extensions.http_request);
   elsif q.kind='index' then r:=extensions.http_get(site||'/tournament/'||q.tid||'/Matches');
   else r:=extensions.http_get(site||'/tournament/'||q.tid||'/matches/'||to_char(q.day,'YYYYMMDD')); end if;
   if r.status in(401,403,429) then
    update bcr_archive.queue set state='blocked',reason='refus du site : HTTP '||r.status,read_at=clock_timestamp() where id=q.id;
    return jsonb_build_object('blocked',true,'read',pages,'done',ok);
   end if;
   perform bcr_archive.apply(q.id,r.status,r.content); ok:=ok+1;
  exception when others then
   get stacked diagnostics e=message_text;
   update bcr_archive.queue set tries=tries+1,reason=left(e,180),read_at=clock_timestamp(),state=case when tries+1>=3 then 'failed' else 'todo' end where id=q.id;
  end;
 end loop;
 return jsonb_build_object('read',pages,'done',ok,'todo',(select count(*) from bcr_archive.queue where state='todo'));
end $$;

