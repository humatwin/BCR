-- 73 • Historique complet d'une fiche et face-à-face sur toutes les saisons (simple, double, mixte). Une transaction, après 72.
-- Deux fonctions publiques nouvelles ; aucune fonction existante de l'app n'est modifiée. Lecture seule de l'archive.
-- Une fiche cachée le reste : ni nom ni identifiant, même sous une autre orthographe du même numéro.
-- Une personne sans fiche BCR garde le nom publié par la source, sans lien.
do $$ begin
  if to_regprocedure('bcr_archive.close_draws(uuid)') is null or to_regclass('bcr_app.directory') is null
    or to_regprocedure('bcr_app.discipline_v1(text,integer)') is null then raise exception '72, 10 et 14 doivent être installées avant 73' using errcode='55000'; end if;
  if to_regprocedure('public.bcr_history_v1(text,integer)') is not null then raise exception '73 est déjà installée' using errcode='55000'; end if;
end $$;

-- Saison : du 1er septembre au 31 août, nommée par son année de départ.
create function bcr_archive.season_of(p_day date) returns int
language sql immutable parallel safe set search_path=pg_catalog as $$ select extract(year from p_day-interval '8 months')::int $$;

-- Même lecture que matches_of (71), limitée à certaines journées (p_days null : toutes).
create function bcr_archive.matches_on(p_ids int[],p_with int[],p_days int[])
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$
 with dd as materialized (
  select distinct x.id,s.person from bcr_archive.presence s cross join lateral unnest(s.days) x(id) where s.person=any(p_ids)
   and (p_days is null or x.id=any(p_days))
   and (p_with is null or x.id in (select y.id from bcr_archive.presence w cross join lateral unnest(w.days) y(id) where w.person=any(p_with)))),
 k as materialized (
  select dd.id,dd.person,z.i,array(select v::int from jsonb_array_elements(z.p) with ordinality u(v,n) order by n) people
  from dd join bcr_archive.days d on d.id=dd.id cross join lateral jsonb_array_elements(d.data::jsonb->'p') with ordinality z(p,i) where z.p @> to_jsonb(dd.person)),
 j as (
  select k.*,array_position(k.people,k.person) seat,o.other from k
  left join lateral (select min(n)::int other from unnest(k.people) with ordinality u(v,n) where v=any(p_with)) o on true
  where p_with is null or o.other is not null),
 m as materialized (select u.id,u.person,z.* from (select distinct j.id,j.person from j) u cross join lateral bcr_archive.day_matches(u.id,u.person) z)
 select d.tid,d.day,m.ref,j.seat,t.side,m.detail->>'gagnant'=t.side,j.other,(j.other*2<=cardinality(j.people))=(j.seat*2<=cardinality(j.people)),j.people,m.detail
 from j join m on m.id=j.id and m.person=j.person and m.i=j.i join bcr_archive.days d on d.id=j.id
 cross join lateral (select case when j.seat*2<=cardinality(j.people) then 'A' else 'B' end side) t
$$;
create or replace function bcr_archive.matches_of(p_ids int[],p_with int[] default null)
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$ select * from bcr_archive.matches_on(p_ids,p_with,null) $$;

-- Joueurs croisés, sans ouvrir les noms ni les scores. Seuls les matchs joués avec un gagnant comptent, pas les forfaits.
create function bcr_archive.faced(p_ids int[])
returns table(person int,singles boolean,together boolean,matches int,wins int,last_day date)
language sql stable set search_path=pg_catalog as $$
 with dd as materialized (select distinct x.id,s.person from bcr_archive.presence s cross join lateral unnest(s.days) x(id) where s.person=any(p_ids)),
 -- Chaque journée est décompressée une seule fois.
 j as materialized (select d.id,d.day,d.data::jsonb j from bcr_archive.days d where d.id in(select id from dd)),
 l as materialized (select id,day,j->'p' p,j->>'g' g,j->>'x' x from j),
 k as materialized (
  select l.day,substr(l.g,z.i::int,1) g,dd.person me,z.p,jsonb_array_length(z.p) c
  from dd join l using(id) cross join lateral jsonb_array_elements(l.p) with ordinality z(p,i)
  where z.p @> to_jsonb(dd.person) and substr(l.g,z.i::int,1)<>'-' and substr(l.x,z.i::int,1)='0' and jsonb_array_length(z.p) in(2,4)),
 s as (select k.*,(select min(n) from jsonb_array_elements(k.p) with ordinality u(v,n) where v=to_jsonb(k.me)) seat from k)
 select o.v::int,s.c=2,(o.n*2<=s.c)=(s.seat*2<=s.c),count(*)::int,count(*) filter(where (s.g='A')=(s.seat*2<=s.c))::int,max(s.day)
 from s cross join lateral jsonb_array_elements(s.p) with ordinality o(v,n) where o.n<>s.seat group by 1,2,3
$$;

-- Personne de l'archive telle que l'app peut la montrer.
create function bcr_archive.person_cards(p_ids int[]) returns table(person int,id_bcr text,card jsonb)
language sql stable set search_path=pg_catalog as $$
 with hidden as materialized (select replace(bcr_sync.norm(r.nom),' ','') k from bcr_actif.registre r where not exists(select from bcr_app.directory d where d.id_bcr=r.id_bcr))
 select o.id,d.id_bcr,
  case when d.id_bcr is not null then jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom)
   when r.id_bcr is not null and not exists(select from bcr_app.directory x where x.id_bcr=r.id_bcr) or (o.num='' and n.k in(select k from hidden))
    then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
   else jsonb_build_object('id_bcr',null,'name',o.nom) end
 from bcr_archive.people o cross join lateral (select replace(bcr_sync.norm(o.nom),' ','') k) n
 left join bcr_actif.registre r on o.num<>'' and r.cle_interne='member|'||o.num
 left join bcr_app.directory d on d.id_bcr=r.id_bcr and replace(bcr_sync.norm(d.nom),' ','')=n.k
 where o.id=any(p_ids)
$$;

-- Un match prêt pour l'app. day_exact est faux quand la source ne publie que les dates du tournoi.
create function bcr_archive.match_cards(p_ids int[],p_with int[],p_days int[]) returns jsonb
language sql stable set search_path=pg_catalog as $$
 with m as materialized (select * from bcr_archive.matches_on(p_ids,p_with,p_days)),
 c as materialized (select * from bcr_archive.person_cards(array(select distinct u from m cross join lateral unnest(m.people) u))),
 e as materialized (select t.tid,coalesce(a.title,s.title) title,coalesce(a.city,s.city) city from (select distinct tid from m) t left join bcr_archive.tournaments a using(tid)
  left join lateral (select btrim(x.title) title,x.city from bcr_sync.tournaments x where x.tid=t.tid order by x.batch desc limit 1) s on true)
 select coalesce(jsonb_agg(jsonb_build_object('tournament',m.tid,'title',e.title,'city',e.city,'day',m.day,'day_exact',jsonb_typeof(m.detail->'bloc')='string',
   'hour',nullif(m.detail->>'bloc',''),'match',m.ref,'discipline',m.detail->'tableau','round',m.detail->'tour','place',m.detail->'lieu',
   'side',m.side,'won',m.won,'special',m.detail->'special','games',coalesce(m.detail->'score','[]'),'together',m.together,
   'sides',(select jsonb_object_agg(z.s,z.p) from (select case when u.n*2<=cardinality(m.people) then 'A' else 'B' end s,
      jsonb_agg(c.card||case when c.card ? 'hidden' then '{}' else jsonb_strip_nulls(jsonb_build_object('mark',nullif(btrim(substring(m.detail->'noms'->>(u.n::int-1) from '(( *\[[^]]*\])+)$')),''))) end order by u.n) p
      from unnest(m.people) with ordinality u(id,n) join c on c.person=u.id group by 1) z))
   ||(bcr_app.discipline_v1(m.detail->>'tableau',cardinality(m.people)/2)-'classified_by')
  order by m.day desc,m.tid,m.ref),'[]')
 from m join e using(tid)
$$;

-- Historique d'une fiche. Sans p_season : la liste des saisons et les matchs de la plus récente.
create function public.bcr_history_v1(p_player text,p_season integer default null) returns jsonb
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

-- Face-à-face sur toutes les saisons. Sans p_opponent : les adversaires, et les partenaires avec p_together.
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
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
revoke all on function public.bcr_history_v1(text,integer) from public,anon,authenticated;
revoke all on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer) from public,anon,authenticated;
grant execute on function public.bcr_history_v1(text,integer) to anon,authenticated;
grant execute on function public.bcr_head_to_head_v2(text,text,boolean,integer,integer) to anon,authenticated;
