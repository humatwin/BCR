-- Retrait de 77 : bcr_head_to_head_v2 telle qu'en 73. Une transaction.
set local search_path=pg_catalog;
drop function public.bcr_head_to_head_v2(text,text,boolean,integer,integer,text,text);
create function public.bcr_head_to_head_v2(p_player text,p_opponent text default null,p_together boolean default false,p_limit integer default 30,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare ids int[]; items jsonb; total int; summary jsonb; begin
 if p_player is null or p_together is null or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000 or p_opponent=p_player
  then return bcr_app.profile_error('invalid_input'); end if;
 if not exists(select from bcr_app.directory where id_bcr=p_player) or (p_opponent is not null and not exists(select from bcr_app.directory where id_bcr=p_opponent))
  then return bcr_app.profile_error('unavailable'); end if;
 ids:=bcr_archive.profile_people(p_player);
 if p_opponent is null then
  with f as materialized (select * from bcr_archive.faced(ids) where together=p_together),
  g as materialized (select c.id_bcr,min(c.card->>'name') nom,sum(f.matches)::int m,sum(f.wins)::int w,coalesce(sum(f.matches) filter(where f.singles),0)::int sm,
    coalesce(sum(f.wins) filter(where f.singles),0)::int sw,max(f.last_day) l from f join bcr_archive.person_cards(array(select person from f)) c on c.person=f.person
    where c.id_bcr is not null and c.id_bcr<>p_player group by 1)
  select (select count(*) from g),coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',nom,'matches',m,'wins',w,'losses',m-w,
    'singles',jsonb_build_object('matches',sm,'wins',sw,'losses',sm-sw),'doubles',jsonb_build_object('matches',m-sm,'wins',w-sw,'losses',(m-sm)-(w-sw)),'last_day',l) order by m desc,l desc,id_bcr),'[]')
   into total,items from (select * from g order by m desc,l desc,id_bcr limit p_limit offset p_offset) page;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'together',p_together,'opponents',items,'total',total,'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
 end if;
 items:=bcr_archive.match_cards(ids,bcr_archive.profile_people(p_opponent),null);
 select jsonb_object_agg(k,v) into summary from (
  select k.k,jsonb_build_object('matches',count(x.v),'wins',count(x.v) filter(where (x.v->>'won')::boolean),'losses',count(x.v) filter(where not (x.v->>'won')::boolean)) v
  from (values('singles'),('doubles'),('together')) k(k) left join lateral (select v from jsonb_array_elements(items) v
   where v->>'won' is not null and v->>'special'='false' and k.k=case when (v->>'together')::boolean then 'together' when jsonb_array_length(v#>'{sides,A}')=1 then 'singles' else 'doubles' end) x on true group by 1) z;
 return jsonb_build_object('ok',true,'id_bcr',p_player,'opponent',p_opponent,'summary',summary,'matches',items);
end $$;
revoke all on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer) from public,anon,authenticated;
grant execute on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer) to anon,authenticated;
create or replace function public.bcr_history_v1(p_player text,p_season integer default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare ids int[]; seasons jsonb; s int; begin
 if p_player is null or p_season not between 1990 and 2100 then return bcr_app.profile_error('invalid_input'); end if;
 if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.profile_error('unavailable'); end if;
 ids:=bcr_archive.profile_people(p_player);
 select coalesce(jsonb_agg(jsonb_build_object('season',y,'label',y||'-'||(y+1),'tournaments',t) order by y desc),'[]'),max(y) into seasons,s
  from (select bcr_archive.season_of(d.day) y,count(distinct d.tid) t from bcr_archive.days d where d.id in(select unnest(days) from bcr_archive.presence where person=any(ids)) group by 1) x;
 s:=coalesce(p_season,s);
 return jsonb_build_object('ok',true,'id_bcr',p_player,'seasons',seasons,'season',s,'matches',bcr_archive.match_cards(ids,null,
  array(select d.id from bcr_archive.days d where d.id in(select unnest(days) from bcr_archive.presence where person=any(ids)) and bcr_archive.season_of(d.day)=s)));
end $$;
drop function bcr_archive.singles_career(text,int[]);
drop function bcr_archive.merge_cards(jsonb,jsonb);
drop function bcr_archive.recent_cards(text,text,int);
drop function bcr_archive.recent_seats(text);
