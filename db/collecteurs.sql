-- BCR, calendrier Canada et classement individuel ABC. Installation unique.
begin;
create extension if not exists http with schema extensions;
create extension if not exists pg_cron;
create extension if not exists unaccent with schema extensions;
create extension if not exists pg_trgm with schema extensions;
create schema if not exists bcr_sync;
revoke all on schema bcr_sync from public,anon,authenticated;
set local search_path=bcr_sync,pg_catalog,extensions;
create or replace function bcr_sync.cells(html text) returns setof text[] language sql immutable as $f$
 select array(select trim(regexp_replace(c[1],'<[^>]*>','','g')) from regexp_matches(r[1],'<t[dh][^>]*?>(.*?)</t[dh]>','gi') c) from regexp_matches(html,'<tr[^>]*?>(.*?)</tr>','gi') r
$f$;
create or replace function bcr_sync.next_page(html text, page_no int) returns text language plpgsql set search_path=pg_catalog,extensions as $fn$
declare res extensions.http_response; vs text; begin
 if page_no not between 1 and 10 then raise exception 'pagination'; end if;
 vs:=substring(html from 'name="__VIEWSTATE"[^>]*?value="([^"]*)"');
 if vs is null then raise exception 'form absent'; end if;
 res:=extensions.http_post('https://www.badminton.ca/tournaments/',jsonb_build_object('__EVENTTARGET','ClientFunctionHandler','__EVENTARGUMENT','PageSelected;'||page_no||';100','__VIEWSTATE',vs,'_TListNav_PageSize','100'));
 if res.status<>200 then raise exception 'CA HTTP %',res.status; end if; return res.content;end $fn$;
create or replace function bcr_sync.canada(html text) returns table(tid uuid,title text,dates text,organizer text,city text) language sql immutable as $fn$
select substring(t[1] from '(?i)/sport/tournament[.]aspx[?]id=([a-f0-9-]{36})')::uuid,substring(t[1] from '(?i)<h3>.*?>([^<]+)</a>'),substring(t[1] from 'class="dates">([^<]+)'),substring(t[1] from 'class="organization">.*?>([^<]*)</a>'),substring(t[1] from 'class="organization">.*?<br[^>]*>([^<]*)</td>') from regexp_matches(html,'<tr id="row[0-9]+?"[^>]*?>(.*?)</tr>','gi') t
$fn$;
create function clean(s text) returns text language plpgsql immutable strict as $$
declare n text;begin
 for n in select distinct a[1] from regexp_matches(s,'&#([0-9]{1,6});','g') a loop
  s:=replace(s,'&#'||n||';',chr(n::int));
 end loop;
 return trim(replace(replace(replace(s,'&nbsp;',' '),'&amp;','&'),'&quot;','"'));
end $$;
create function norm(s text) returns text language sql stable as $$
 select trim(regexp_replace(lower(extensions.unaccent(s)),'[^a-z0-9]+',' ','g'))
$$;
create table runs(
 id bigint generated always as identity primary key,src text not null check(src in ('ca','qc')),
 at_utc timestamptz default clock_timestamp(),url text not null,
 state text not null default 'pending',n int,reason text,version_id bigint references runs(id));
create index latest on runs(src,id desc) where version_id is not null;
create table abc(
 batch bigint references runs,member_no text,full_name text,class_label text,club text,
 nts int,cote_s int,ntd int,cote_d int,ntm int,cote_dx int,nt23 int,cote23 int,rg23 int,
 search_key text,primary key(batch,member_no,class_label));
create index abc_names on abc using gin(search_key extensions.gin_trgm_ops);
create index abc_rank on abc(batch,class_label,rg23);
create index member_lookup on abc(member_no,batch);
create table tournaments(
 batch bigint references runs,tid uuid,title text not null,organizer text,city text,
 date_raw text not null,starts_on date not null,ends_on date,search_key text,
 primary key(batch,tid), check(ends_on>=starts_on));
create index tournament_names on tournaments using gin(search_key extensions.gin_trgm_ops);
create index tournament_date on tournaments(batch,starts_on);
create view current_versions as select distinct on(src) src,version_id,at_utc,n,url from runs where version_id is not null order by src,id desc;
create view current_abc as select a.* from abc a join current_versions v on a.batch=v.version_id and v.src='qc';
create view current_tournaments as select a.* from tournaments a join current_versions v on a.batch=v.version_id and v.src='ca';
create view review_abc as select * from current_abc where nullif(full_name,'') is null or class_label not in ('A mas','B mas','C mas','A fem','B fem','C fem') or least(cote_s,cote_d,cote_dx,cote23)<0;

create function refresh_feed(feed text) returns bigint language plpgsql
set search_path=pg_catalog,bcr_sync,extensions as $$
declare
 dest text; rec extensions.http_response; html text; rid bigint; prev bigint; old_n int;
 total int; nr int; pg int:=1; cap text[]; cols text[]; yr int; same_data boolean;
begin
 if feed not in ('qc','ca') or feed is null then raise exception 'unknown feed';end if;
 if not pg_try_advisory_xact_lock(41567,hashtext(feed)) then raise exception 'already running';end if;
 yr:=extract(year from (now() at time zone 'America/Toronto')-interval '8 months')::int;
 dest:=case when feed='ca' then 'https://www.badminton.ca/tournaments/'
 else format('https://www.badmintonquebec.com/classement-elite-abc-%s-%s',yr,yr+1) end;
 select version_id,n into prev,old_n from current_versions where src=feed;
 insert into runs(src,url) values(feed,dest) returning id into rid;
 begin
  rec:=extensions.http_get(dest);
  if rec.status is distinct from 200 or rec.content is null then raise exception 'GET HTTP %',rec.status;end if;
  html:=rec.content;
  if feed='qc' then
   select x into cols from cells(html) as a(x) limit 1;
   if cols is distinct from array['No','Nom','Classe','Club','NTS','CoteS','NTD','CoteD','NTM','CoteDX','NT23','Cote23','Rg23'] then raise exception 'ABC header changed';end if;
   total:=regexp_count(html,'<tr[ >]',1,'i')-1;
   insert into abc
   select rid,x[1],clean(x[2]),x[3],clean(x[4]),x[5]::int,x[6]::int,x[7]::int,x[8]::int,x[9]::int,x[10]::int,x[11]::int,x[12]::int,x[13]::int,norm(clean(x[2])||' '||clean(x[4]))
   from cells(html) as a(x) where cardinality(x)=13 and x[1]~'^[A-Za-z]+[0-9]+$' and x[3]<>'';
   get diagnostics nr=row_count;
   if prev is not null then
    select not exists(select 1 from abc a left join abc b on b.batch=prev and b.member_no=a.member_no and b.class_label=a.class_label
      where a.batch=rid and (to_jsonb(a)-'batch') is distinct from (to_jsonb(b)-'batch')) into same_data;
   end if;
  else
   loop
    html:=next_page(html,pg);
    cap:=regexp_match(html,'page_caption">Page ([0-9]+) of ([0-9]+) - ([0-9]+) results');
    if cap is null or cap[1]::int<>pg or cap[2]::int<>ceil(cap[3]::numeric/100) or (total is not null and total<>cap[3]::int) then raise exception 'CA pagination mismatch';end if;
    total:=cap[3]::int;
    insert into tournaments
    select rid,tid,clean(title),clean(organizer),nullif(clean(city),''),dates,
     case when dates like '% to %' then split_part(dates,' to ',1)::date else to_date(dates,'FMMonth DD, YYYY') end,
     case when dates like '% to %' then nullif(split_part(dates,' to ',2),'9999-01-01')::date else to_date(dates,'FMMonth DD, YYYY') end,
     norm(clean(concat_ws(' ',title,organizer,city)))
    from canada(html) where title<>'' and dates~'^([0-9-]{10} to [0-9-]{10}|[A-Za-z]+ [0-9]+, [0-9]{4})$';
    exit when pg=cap[2]::int;
    pg:=pg+1;
   end loop;
   select count(*) into nr from tournaments where batch=rid;
   if prev is not null then
    select not exists(select 1 from tournaments a left join tournaments b on b.batch=prev and b.tid=a.tid
     where a.batch=rid and (to_jsonb(a)-'batch') is distinct from (to_jsonb(b)-'batch')) into same_data;
   end if;
  end if;
  if nr=0 or nr is distinct from total or nr<old_n*0.70 then raise exception 'incomplete feed';end if;
  if same_data and nr=old_n then raise sqlstate 'BCR01';end if;
  update runs set state='published',n=nr,version_id=rid where id=rid;
 exception when sqlstate 'BCR01' then
  update runs set state='unchanged',n=old_n,version_id=prev where id=rid;
 when others then
  update runs set state='rejected',reason=sqlstate||' '||case when sqlstate='P0001' then left(sqlerrm,90) else 'validation or network failure' end where id=rid;
 end;
 return rid;
end $$;
alter table abc enable row level security;
alter table tournaments enable row level security;
alter table runs enable row level security;
revoke all on all tables in schema bcr_sync from public,anon,authenticated;
revoke all on all functions in schema bcr_sync from public,anon,authenticated;
commit;
