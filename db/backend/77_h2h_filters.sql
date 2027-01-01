-- 77 • Face-à-face de toutes les saisons : recherche, simple ou double, bilan en simple, page du match. Matchs récents ajoutés à
-- bcr_history_v1 et bcr_head_to_head_v2 (recent:true) : l'archive ne les a qu'une semaine après. Après 73 et 75.
-- p_query et p_kind filtrent la liste des adversaires (total et suite compris). p_kind filtre aussi les matchs d'un duel, pas son résumé.
-- career et opponent_career : simples de toutes les saisons, comme bcr_head_to_head_v1. Retrait : db/rollback/77_h2h_filters.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if to_regprocedure('public.bcr_head_to_head_v2(text,text,boolean,integer,integer)') is null then raise exception '73 absente ou 77 déjà installée' using errcode='55000'; end if;
end $$;
-- Matchs déjà publiés par le circuit actuel, d'une journée que l'archive n'a pas encore : elle lit un tournoi une semaine après sa fin.
create function bcr_archive.recent_seats(p_player text) returns setof bcr_stats.seats_v1
language sql stable set search_path=pg_catalog as $$
 select s.* from bcr_stats.seats_v1 s where s.player=p_player and not exists(select from bcr_archive.days d where d.tid=s.tournoi and d.day=s.jour)
$$;
-- Mêmes champs que match_cards. Le circuit actuel ne garde ni l'heure, ni le terrain, ni le tour : null.
create function bcr_archive.recent_cards(p_player text,p_with text,p_season int) returns jsonb
language sql stable set search_path=pg_catalog as $$
 select coalesce(jsonb_agg(jsonb_build_object('tournament',s.tournoi,'title',t.title,'city',t.city,'day',s.jour,'day_exact',true,'hour',null,
   'match',regexp_replace(s.rencontre,'^off-',''),'discipline',s.discipline,'round',null,'place',null,'side',s.side,'won',s.won,'special',false,
   'games',s.games,'together',coalesce(s.partner=p_with,false),
   'sides',(select jsonb_object_agg(z.s,z.p) from (select case when u.n*2<=jsonb_array_length(s.roster) then 'A' else 'B' end s,
      jsonb_agg(case when d.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true) else jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom) end order by u.n) p
      from jsonb_array_elements_text(s.roster) with ordinality u(v,n) left join bcr_app.directory d on d.id_bcr=u.v group by 1) z))
   ||(bcr_app.discipline_v1(s.discipline,jsonb_array_length(s.roster)/2)-'classified_by')),'[]')
 from bcr_archive.recent_seats(p_player) s
 left join lateral (select btrim(x.title) title,x.city from bcr_sync.tournaments x where x.tid=s.tournoi order by x.batch desc limit 1) t on true
 where (p_with is null or p_with=s.partner or p_with=any(s.opponents)) and (p_season is null or bcr_archive.season_of(s.jour)=p_season)
$$;
create function bcr_archive.merge_cards(a jsonb,b jsonb) returns jsonb language sql immutable parallel safe set search_path=pg_catalog as $$
 select case when b='[]' then a else (select jsonb_agg(v order by v->>'day' desc,v->>'tournament',v->>'match') from jsonb_array_elements(a||b) v) end
$$;
-- Bilan en simple, toutes saisons.
create function bcr_archive.singles_career(p_player text,p_ids int[]) returns jsonb language sql stable set search_path=pg_catalog as $$
 select jsonb_build_object('matches',coalesce(sum(m),0),'wins',coalesce(sum(w),0)) from (
  select f.matches m,f.wins w from bcr_archive.faced(p_ids) f where f.singles
  union all select 1,s.won::int from bcr_archive.recent_seats(p_player) s where jsonb_array_length(s.roster)=2) x
$$;
create or replace function public.bcr_history_v1(p_player text,p_season integer default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare ids int[]; seasons jsonb; s int; begin
 if p_player is null or p_season not between 1990 and 2100 then return bcr_app.profile_error('invalid_input'); end if;
 if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.profile_error('unavailable'); end if;
 ids:=bcr_archive.profile_people(p_player);
 select coalesce(jsonb_agg(jsonb_build_object('season',y,'label',y||'-'||(y+1),'tournaments',t) order by y desc),'[]'),max(y) into seasons,s
  from (select bcr_archive.season_of(d.day) y,count(distinct d.tid) t from (
   select tid,day from bcr_archive.days where id in(select unnest(days) from bcr_archive.presence where person=any(ids))
   union all select tournoi,jour from bcr_archive.recent_seats(p_player)) d group by 1) x;
 s:=coalesce(p_season,s);
 return jsonb_build_object('ok',true,'id_bcr',p_player,'seasons',seasons,'season',s,'recent',true,'matches',bcr_archive.merge_cards(bcr_archive.match_cards(ids,null,
  array(select d.id from bcr_archive.days d where d.id in(select unnest(days) from bcr_archive.presence where person=any(ids)) and bcr_archive.season_of(d.day)=s)),bcr_archive.recent_cards(p_player,null,s)));
end $$;
drop function public.bcr_head_to_head_v2(text,text,boolean,integer,integer);
create function public.bcr_head_to_head_v2(p_player text,p_opponent text default null,p_together boolean default false,p_limit integer default 30,p_offset integer default 0,p_query text default null,p_kind text default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare ids int[]; others int[]; items jsonb; career jsonb; words text[]; total int; summary jsonb; begin
 if p_player is null or p_together is null or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000 or p_opponent=p_player or p_kind not in ('singles','doubles')
  or length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'
  then return bcr_app.profile_error('invalid_input'); end if;
 if not exists(select from bcr_app.directory where id_bcr=p_player) or (p_opponent is not null and not exists(select from bcr_app.directory where id_bcr=p_opponent))
  then return bcr_app.profile_error('unavailable'); end if;
 -- Même recherche que bcr_find_profiles_v1 : chaque mot commence un mot du nom, sans accents ni majuscules.
 if p_query is not null then
  words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
  if cardinality(words)=0 then return bcr_app.profile_error('invalid_input'); end if;
 end if;
 ids:=bcr_archive.profile_people(p_player);
 if p_opponent is null then
  with a as materialized (select person,null::text id,singles,together,matches,wins,last_day from bcr_archive.faced(ids)
   union all select null,o.id,jsonb_array_length(s.roster)=2,o.tog,count(*)::int,count(*) filter(where s.won)::int,max(s.jour)
    from bcr_archive.recent_seats(p_player) s cross join lateral (select unnest(s.opponents) id,false tog union all select s.partner,true where s.partner is not null) o group by 2,3,4),
  f as materialized (select * from a where together=p_together and (p_kind is null or singles=(p_kind='singles'))),
  g as materialized (select c.id_bcr,min(c.card->>'name') nom,sum(f.matches)::int m,sum(f.wins)::int w,coalesce(sum(f.matches) filter(where f.singles),0)::int sm,
    coalesce(sum(f.wins) filter(where f.singles),0)::int sw,max(f.last_day) l from f join (
     select person,null::text id,id_bcr,card from bcr_archive.person_cards(array(select person from f))
     union all select null,d.id_bcr,d.id_bcr,jsonb_build_object('name',d.nom) from bcr_app.directory d where d.id_bcr in(select id from f)) c on c.person=f.person or c.id=f.id
    where c.id_bcr is not null and c.id_bcr<>p_player
     and not exists(select from unnest(words) x where position(' '||x in ' '||bcr_sync.norm(c.card->>'name'))=0) group by 1)
  select (select count(*) from g),(select jsonb_build_object('matches',coalesce(sum(matches),0),'wins',coalesce(sum(wins),0)) from a where singles),coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',nom,'matches',m,'wins',w,'losses',m-w,
    'singles',jsonb_build_object('matches',sm,'wins',sw,'losses',sm-sw),'doubles',jsonb_build_object('matches',m-sm,'wins',w-sw,'losses',(m-sm)-(w-sw)),'last_day',l) order by m desc,l desc,id_bcr),'[]')
   into total,career,items from (select * from g order by m desc,l desc,id_bcr limit p_limit offset p_offset) page;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'together',p_together,'recent',true,'career',career,'opponents',items,'total',total,'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
 end if;
 others:=bcr_archive.profile_people(p_opponent);
 items:=bcr_archive.merge_cards(bcr_archive.match_cards(ids,others,null),bcr_archive.recent_cards(p_player,p_opponent,null));
 select jsonb_object_agg(k,v) into summary from (
  select k.k,jsonb_build_object('matches',count(x.v),'wins',count(x.v) filter(where (x.v->>'won')::boolean),'losses',count(x.v) filter(where not (x.v->>'won')::boolean)) v
  from (values('singles'),('doubles'),('together')) k(k) left join lateral (select v from jsonb_array_elements(items) v
   where v->>'won' is not null and v->>'special'='false' and k.k=case when (v->>'together')::boolean then 'together' when jsonb_array_length(v#>'{sides,A}')=1 then 'singles' else 'doubles' end) x on true group by 1) z;
 -- page : bcr_match_v1(tournament, day, 'off-' || match) sait ouvrir ce match. Un match du premier import n'a pas « off- ».
 select coalesce(jsonb_agg(v||jsonb_build_object('page',v->>'special'='false' and exists(select from bcr_stats.seats_v1 s where s.tournoi=(v->>'tournament')::uuid and s.jour=(v->>'day')::date and s.rencontre in ('off-'||(v->>'match'),v->>'match'))) order by n),'[]')
  into items from jsonb_array_elements(items) with ordinality x(v,n) where p_kind is null or (jsonb_array_length(v#>'{sides,A}')=1)=(p_kind='singles');
 return jsonb_build_object('ok',true,'id_bcr',p_player,'opponent',p_opponent,'recent',true,
  'career',bcr_archive.singles_career(p_player,ids),
  'opponent_career',bcr_archive.singles_career(p_opponent,others),
  'summary',summary,'matches',items);
end $$;
revoke all on function bcr_archive.recent_seats(text),bcr_archive.recent_cards(text,text,int),bcr_archive.merge_cards(jsonb,jsonb),
 bcr_archive.singles_career(text,int[]) from public,anon,authenticated,service_role;
revoke all on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer,text,text) from public,anon,authenticated;
grant execute on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer,text,text) to anon,authenticated;
