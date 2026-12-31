-- 71 • Lecture des anciennes saisons vers l'archive compacte, et recherche des matchs d'une fiche. Une transaction,
-- après 70 et historique.sql. Installée, elle ne lit rien : il faut plan(), puis step().
-- Même source et même rythme que historique.sql : une page à la fois, une seconde entre deux pages. Un refus du site
-- (401, 403, 429) bloque la file jusqu'à ce qu'une personne la débloque ; aucune tentative automatique ensuite.
-- Toutes les provinces et tous les tournois publiés sont gardés. Ce qui compte pour la cote reste décidé ailleurs.
do $$ begin
  if to_regprocedure('bcr_archive.store_day(uuid,date,jsonb)') is null or to_regprocedure('bcr_sync.history_search_items(text)') is null
    or to_regprocedure('bcr_sync.history_days(text,uuid)') is null
  then raise exception '70 et historique.sql doivent être installées avant 71' using errcode='55000'; end if;
  if to_regclass('bcr_archive.queue') is not null then raise exception '71 est déjà installée' using errcode='55000'; end if;
end $$;

create table bcr_archive.tournaments (
  tid uuid primary key, title text not null, organizer text, city text, starts_on date, ends_on date, date_raw text,
  found_at timestamptz not null default now()
);
create table bcr_archive.queue (
  id bigint generated always as identity primary key,
  kind text not null check(kind in('search','index','day')), tid uuid, day date, span int,
  state text not null default 'todo' check(state in('todo','done','failed','blocked')),
  tries int not null default 0, n int, reason text, read_at timestamptz,
  unique nulls not distinct (kind,tid,day,span)
);
create index on bcr_archive.queue(kind,id) where state='todo';
alter table bcr_archive.tournaments enable row level security;
alter table bcr_archive.queue enable row level security;

-- Une recherche par semaine. Seulement des semaines terminées : la saison en cours reste au collecteur en direct.
create function bcr_archive.plan(p_from date,p_to date) returns int
language plpgsql set search_path=pg_catalog as $$
declare c int; begin
 if p_from is null or p_to is null or p_from<date '2000-01-01' or p_from>p_to or p_to>=current_date-7 then raise exception 'période invalide' using errcode='22023'; end if;
 insert into bcr_archive.queue(kind,day,span) select 'search',g::date,least(7,p_to-g::date+1) from generate_series(p_from::timestamp,p_to::timestamp,interval '7 days') g on conflict do nothing;
 get diagnostics c=row_count; return c;
end $$;

-- Range une page lue. Séparée de step() pour être vérifiée sans réseau.
create function bcr_archive.apply(p_item bigint,p_status int,p_html text) returns int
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
create function bcr_archive.step(p_max int default 30,p_seconds int default 50) returns jsonb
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

-- Personnes de l'archive qui sont cette fiche : même numéro de membre et même nom, la règle de bcr_actif.publier.
-- Un même numéro sous un autre nom n'est pas relié : il reste à vérifier.
create function bcr_archive.profile_people(p_bcr text) returns int[]
language sql stable set search_path=pg_catalog as $$
 select coalesce(array_agg(o.id),'{}') from bcr_actif.registre r join bcr_archive.people o on o.num=substr(r.cle_interne,8)
 where r.id_bcr=p_bcr and r.cle_interne like 'member|_%' and replace(bcr_sync.norm(o.nom),' ','')=replace(bcr_sync.norm(r.nom),' ','')
$$;
-- Matchs archivés de personnes ; p_with : seulement ceux où l'une de ces autres personnes est aussi sur le terrain.
-- seat et other : places dans noms (la première moitié est l'équipe A). side : 'A' ou 'B'. together : même équipe.
create function bcr_archive.matches_of(p_ids int[],p_with int[] default null)
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$
 with dd as materialized (
  select distinct x.id,s.person from bcr_archive.presence s cross join lateral unnest(s.days) x(id) where s.person=any(p_ids)
   and (p_with is null or x.id in (select y.id from bcr_archive.presence w cross join lateral unnest(w.days) y(id) where w.person=any(p_with)))),
 k as materialized (
  select dd.id,dd.person,z.i,array(select v::int from jsonb_array_elements(z.p) with ordinality u(v,n) order by n) people
  from dd join bcr_archive.days d on d.id=dd.id cross join lateral jsonb_array_elements(d.data::jsonb->'p') with ordinality z(p,i) where z.p @> to_jsonb(dd.person)),
 j as (
  select k.*,array_position(k.people,k.person) seat,o.other from k
  left join lateral (select min(n)::int other from unnest(k.people) with ordinality u(v,n) where v=any(p_with)) o on true
  where p_with is null or o.other is not null),
 -- Une seule ouverture par journée et par personne, pas une par match.
 m as materialized (select u.id,u.person,z.* from (select distinct j.id,j.person from j) u cross join lateral bcr_archive.day_matches(u.id,u.person) z)
 select d.tid,d.day,m.ref,j.seat,t.side,m.detail->>'gagnant'=t.side,j.other,(j.other*2<=cardinality(j.people))=(j.seat*2<=cardinality(j.people)),j.people,m.detail
 from j join m on m.id=j.id and m.person=j.person and m.i=j.i join bcr_archive.days d on d.id=j.id
 cross join lateral (select case when j.seat*2<=cardinality(j.people) then 'A' else 'B' end side) t
$$;
create function bcr_archive.profile_matches(p_bcr text)
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$ select * from bcr_archive.matches_of(bcr_archive.profile_people(p_bcr)) $$;
-- Tous les matchs archivés entre deux fiches, simple, double et mixte : adversaires, ou partenaires si together.
create function bcr_archive.duel(p_a text,p_b text)
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$ select * from bcr_archive.matches_of(bcr_archive.profile_people(p_a),bcr_archive.profile_people(p_b)) $$;
revoke all on all tables in schema bcr_archive from public,anon,authenticated,service_role;
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
