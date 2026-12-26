-- Suite 60 : titres de plusieurs tournois. Transaction annulée. Demande un calendrier déjà lu.
begin;
set local statement_timeout='50s';
do $$ begin
  if not has_function_privilege('anon','public.bcr_event_titles_v1(uuid[])','execute')
    or not has_function_privilege('authenticated','public.bcr_event_titles_v1(uuid[])','execute')
    then raise exception 'droits'; end if;
end $$;

-- Même titre que bcr_app.event_title, source de bcr_event_status_v1, pour chaque tournoi, par lots de 100.
create temporary table t60 on commit drop as
  select tid,(row_number() over(order by tid)-1)/100 lot from (select distinct tid from bcr_sync.tournaments) x;
create temporary table t60_new on commit drop as
  select (i->>'id')::uuid tid,i->>'title' title
  from (select array_agg(tid) ids from t60 group by lot) l,
    lateral jsonb_array_elements(public.bcr_event_titles_v1(l.ids)->'items') i;
do $$ begin
  if not exists(select from t60_new) then raise exception 'aucun tournoi pour le test'; end if;
  if (select count(*) from t60_new)<>(select count(distinct tid) from t60_new) then raise exception 'doublons'; end if;
  if exists(select from t60 left join t60_new n using(tid) where bcr_app.event_title(t60.tid) is distinct from n.title)
    then raise exception 'titre différent'; end if;
end $$;
select set_config('t.event',(select min(tid::text) from t60_new),true);

set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $$ declare e uuid:=current_setting('t.event')::uuid; r jsonb; begin
  if public.bcr_event_titles_v1(null)->>'code'<>'invalid_input'
    or public.bcr_event_titles_v1(array_fill(e,array[101]))->>'code'<>'invalid_input' then raise exception 'limites'; end if;
  if public.bcr_event_titles_v1('{}')<>'{"ok":true,"items":[]}'::jsonb
    or public.bcr_event_titles_v1(array[md5('bcr-60')::uuid,null])->'items'<>'[]'::jsonb then raise exception 'liste vide ou inconnue'; end if;
  r:=public.bcr_event_titles_v1(array[e,e]);
  if jsonb_array_length(r->'items')<>1
    or r#>>'{items,0,title}' is distinct from public.bcr_event_status_v1(e)#>>'{event,title}' then raise exception 'titre servi %',r; end if;
end $$;
reset role;
select 'suite 60 réussie' as result,(select count(*) from t60) tournois,(select count(*) from t60_new) titres;
rollback;
