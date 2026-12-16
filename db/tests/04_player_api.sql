-- Disposable staging only. All fixture changes roll back.
begin;
set local statement_timeout='8s';
set local search_path=pg_catalog,bcr_actif;
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from registre)
    or exists(select from scores_lot1) or exists(select from resultats)
    or exists(select from reception) or exists(select from observations)
    or exists(select from bcr_sync.runs where src<>'bc') then
   raise exception 'Requires an empty, unscheduled staging database';
 end if;
end $$;
-- Avoid advancing the persistent identity sequences during a rollback test.
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
values(-1,md5('fixture')::uuid,'Fixture','test','2024-01-01','2025-12-31');
insert into registre(id_bcr,nom,cle_interne)
select 'BCR-'||md5(i::text)::uuid,case when i<=2 then 'Same Name' else 'Test '||i end,
       'member|QC000'||i from generate_series(1,5) i;
create function pg_temp.pid(i int) returns text language sql immutable as $$
 select 'BCR-'||md5(i::text)::uuid
$$;
create function pg_temp.send(k int, d date, code text, players int[], games jsonb)
returns text language plpgsql as $$
declare status text;
begin
 insert into reception(id,source,tournoi,jour,ref,discipline,joueurs,manches) overriding system value
 values(-(select count(*)+1 from reception),'Tournamentsoftware',md5('fixture')::uuid,d,
 'ts-'||k,code,(select jsonb_agg(pg_temp.pid(p) order by n) from unnest(players) with ordinality a(p,n)),games)
 returning etat into status;
 return status;
end $$;
do $$ begin
 if pg_temp.send(1,'2025-01-01','MS',array[1,2],'[[21,10],[21,18]]')<>'intégré'
 or pg_temp.send(2,'2025-01-02','MD',array[3,1,2,4],'[[18,21],[21,15],[19,21]]')<>'intégré'
 or pg_temp.send(3,'2025-01-03','MS',array[2,1],'[[21,12],[21,13]]')<>'intégré'
 or pg_temp.send(4,'2025-01-03','MS',array[1,3],'[[21,18],[21,15]]')<>'intégré'
 then raise exception 'valid fixtures rejected'; end if;
end $$;
set constraints all immediate;
insert into observations(tid,j,ref,version,detail,etat)
select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,
 'gagnant',vainqueur,'special',false,'membres',
 (select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
 from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join registre on id=id_bcr)),'intégré'
from resultats;
do $$ begin
 if exists(select from pg_proc where pronamespace='public'::regnamespace
    and proname in ('bcr_player_stats_v1','bcr_matches_v1','bcr_ratings_v1')
    -- Depuis 14, les matchs d'un joueur sont ouverts aux invités. Statistiques et cotes restent fermées.
    and ((has_function_privilege('anon',oid,'execute')
          and not (proname='bcr_matches_v1' and to_regclass('bcr_app.match_reports') is not null))
      or not has_function_privilege('authenticated',oid,'execute')
      or not prosecdef or not ('search_path=pg_catalog'=any(proconfig)))) then raise exception 'RPC grants'; end if;
 if bcr_stats.refresh_v1()<>4 then raise exception 'unpublished fixtures'; end if;
 perform set_config('test.player',pg_temp.pid(1),true);
 perform set_config('test.opponent',pg_temp.pid(2),true);
 perform set_config('test.empty',pg_temp.pid(5),true);
end $$;
set local role authenticated;
do $$
declare id text:=current_setting('test.player'); other text:=current_setting('test.opponent');
 blank text:=current_setting('test.empty'); a jsonb; b jsonb; t timestamptz;
begin
 if has_schema_privilege(current_user,'bcr_stats','usage') or has_schema_privilege(current_user,'bcr_actif','usage')
 then raise exception 'schema exposed'; end if;
 begin perform bcr_stats.refresh_v1(); raise exception 'refresh exposed'; exception when insufficient_privilege then null; end;
 a:=public.bcr_player_stats_v1(id,p_opponent=>other);
 if not a->'stats' @> '{"matches":3,"wins":1,"deciders":1}' then raise exception 'H2H %',a; end if;
 t:=(a->>'snapshot')::timestamptz;
 a:=public.bcr_matches_v1(id,2);
 b:=public.bcr_matches_v1(id,2,2,t);
 if t is null or a->>'next_offset'<>'2' or b->>'next_offset' is not null
 or jsonb_array_length(a->'items')<>2 or jsonb_array_length(b->'items')<>2
 or a#>>'{items,0,match_key}'<>'off-ts-4' or b#>>'{items,0,match_key}'<>'off-ts-2'
 or b#>>'{items,0,roster,1}'<>id or b#>>'{items,0,position_in_side}'<>'2'
 or b#>>'{items,0,side}'<>'A' or b#>>'{items,0,games,2,1}'<>'21'
 then raise exception 'paging or ordered scores'; end if;
 if jsonb_array_length(public.bcr_matches_v1(id,p_discipline=>'MD')->'items')<>1
 or public.bcr_matches_v1(blank)->'items'<>'[]'::jsonb
 or public.bcr_ratings_v1(blank,'singles')->'items'<>'[]'::jsonb
 or public.bcr_player_stats_v1(blank)#>>'{stats,matches}'<>'0' then raise exception 'empty/filter'; end if;
 a:=public.bcr_ratings_v1(id,'singles',1,0,t);
 if a->>'version'<>'bcr-glicko2-v1' or a#>>'{items,0,played}'<>'3'
 or (a#>>'{items,0,rating}')::numeric<=1500 or (a#>>'{items,0,rd}')::numeric>=350
 or (public.bcr_ratings_v1(id,'doubles')#>>'{items,0,rating}')::numeric>=1500
 then raise exception 'rating response'; end if;
 begin perform public.bcr_matches_v1(id,101); raise exception 'limit'; exception when invalid_parameter_value then null; end;
 begin perform public.bcr_matches_v1(id,1,1); raise exception 'missing snapshot'; exception when invalid_parameter_value then null; end;
 begin perform public.bcr_matches_v1(id,1,1,t-interval '1 second'); raise exception 'stale'; exception when sqlstate 'PT409' then null; end;
 begin perform public.bcr_player_stats_v1('invalid'); raise exception 'id'; exception when invalid_parameter_value then null; end;
 begin perform public.bcr_player_stats_v1(id,p_from=>'2025-02-01',p_to=>'2025-01-01'); raise exception 'range'; exception when invalid_parameter_value then null; end;
 begin perform public.bcr_ratings_v1(id,'bogus'); raise exception 'pool'; exception when invalid_parameter_value then null; end;
end $$;
set local role anon;
do $$ begin
 begin perform public.bcr_player_stats_v1(current_setting('test.player')); raise exception 'anonymous access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'authenticated, anon, private access, response and pagination checks passed' result;
rollback;
