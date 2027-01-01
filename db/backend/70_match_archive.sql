-- 70 • Archive compacte des matchs publiés. Une transaction, sans dépendance hors bcr_actif.lire_matchs (forme des lectures).
-- Choix de JN (2026-12-31) : tout l'historique publié, sans plan payant et sans perdre une seule information.
-- Une ligne par journée de tournoi, rangée par colonnes puis compressée par PostgreSQL (moins de 40 octets par match,
-- contre environ 10 Ko dans le circuit actuel). Les neuf champs lus sont rendus à l'identique : bloc, tableau, tour,
-- lieu, noms, membres, score, gagnant, special. La référence du match est recalculée comme dans bcr_actif.publier.
-- Rien n'est lu, relié ni publié ici : schéma privé, aucune fonction ouverte aux clients.
do $$ begin
  if to_regprocedure('bcr_actif.lire_matchs(text)') is null
  then raise exception 'bcr_actif.lire_matchs doit exister avant 70' using errcode='55000'; end if;
  if to_regnamespace('bcr_archive') is not null then raise exception '70 est déjà installée' using errcode='55000'; end if;
end $$;
create schema bcr_archive;
revoke all on schema bcr_archive from public;

-- Une personne telle que publiée : numéro de membre ('' s'il manque) et nom sans étiquette finale ([1], [Q]…).
-- Aucun lien vers une fiche BCR n'est déduit ici.
create table bcr_archive.people (
  id int generated always as identity primary key,
  num text not null, nom text not null, unique(num,nom)
);
create table bcr_archive.days (
  id int generated always as identity primary key,
  tid uuid not null, day date not null, n int not null check(n>=0),
  read_at timestamptz not null default clock_timestamp(),
  data text not null, unique(tid,day)
);
alter table bcr_archive.days alter data set compression pglz;
-- Journées où une personne a joué : trouve les matchs d'un joueur sans ouvrir toute l'archive.
create table bcr_archive.presence (person int primary key references bcr_archive.people, days int[] not null);
alter table bcr_archive.people enable row level security;
alter table bcr_archive.days enable row level security;
alter table bcr_archive.presence enable row level security;

-- Lignes d'une journée, sans les noms. p : identifiants des personnes, e : étiquettes, m : numéros bruts s'ils ne
-- correspondent pas un pour un aux noms.
create function bcr_archive.day_rows(p_data jsonb)
returns table(i bigint,t jsonb,r jsonb,h jsonb,l jsonb,s jsonb,e jsonb,m jsonb,p jsonb,g text,x boolean)
language sql immutable set search_path=pg_catalog as $$
 select u.i,u.t,u.r,u.h,u.l,u.s,u.e,u.m,u.p,nullif(substr(p_data->>'g',u.i::int,1),'-'),substr(p_data->>'x',u.i::int,1)='1'
 from rows from (jsonb_array_elements(p_data->'t'),jsonb_array_elements(p_data->'r'),jsonb_array_elements(p_data->'h'),
   jsonb_array_elements(p_data->'l'),jsonb_array_elements(p_data->'s'),jsonb_array_elements(p_data->'e'),
   jsonb_array_elements(p_data->'m'),jsonb_array_elements(p_data->'p')) with ordinality u(t,r,h,l,s,e,m,p,i)
$$;

-- Matchs d'une journée, dans la forme exacte de bcr_actif.lire_matchs, avec leur référence. p_person : une seule personne.
create function bcr_archive.day_matches(p_day_id int,p_person int default null)
returns table(i bigint,ref text,detail jsonb)
language sql stable set search_path=pg_catalog as $$
 with d as materialized (select day,data::jsonb j from bcr_archive.days where id=p_day_id),
 -- Journée entière : toutes les colonnes. Une seule personne : seulement ses lignes, sans déplier le reste.
 w as materialized (
  select d.day,z.* from d cross join lateral bcr_archive.day_rows(d.j) z where p_person is null
  union all
  select d.day,z.i,d.j#>array['t',k],d.j#>array['r',k],d.j#>array['h',k],d.j#>array['l',k],d.j#>array['s',k],d.j#>array['e',k],d.j#>array['m',k],z.p,
   nullif(substr(d.j->>'g',z.i::int,1),'-'),substr(d.j->>'x',z.i::int,1)='1'
  from d cross join lateral jsonb_array_elements(d.j->'p') with ordinality z(p,i) cross join lateral (select (z.i-1)::text k) y
  where p_person is not null and z.p @> to_jsonb(p_person)),
 q as (
  select w.*,coalesce(a.noms,'[]') noms,case when jsonb_typeof(w.m)='array' then w.m else coalesce(a.membres,'[]') end membres
  from w left join lateral (
   select jsonb_agg(o.nom||coalesce(w.e->>(k.n::int-1),'') order by k.n) noms,jsonb_agg(o.num order by k.n) membres
   from jsonb_array_elements(w.p) with ordinality k(v,n) join bcr_archive.people o on o.id=(k.v)::int) a on true
 )
 select q.i,'ts-'||md5(jsonb_build_array(q.day,q.t,q.r,
    array(select u from jsonb_array_elements_text(q.membres) u order by u),
    case when jsonb_array_length(q.membres)<2 then q.noms end)::text),
  jsonb_build_object('bloc',q.h,'tableau',q.t,'tour',q.r,'lieu',q.l,'noms',q.noms,'membres',q.membres,
   'score',case when jsonb_typeof(q.s)='string' then (select jsonb_agg(jsonb_build_array(split_part(c,'-',1)::int,split_part(c,'-',2)::int) order by n)
      from unnest(string_to_array(q.s#>>'{}',' ')) with ordinality y(c,n)) end,
   'gagnant',q.g,'special',q.x)
 from q order by q.i
$$;

-- Places d'une journée à ranger : k le match (dans l'ordre d'archive), i la place, num et nom la personne, e l'étiquette.
create function bcr_archive.day_seats(p_matches jsonb)
returns table(k bigint,d jsonb,paired boolean,i bigint,num text,nom text,e text)
language sql immutable set search_path=pg_catalog as $$
 select a.k,a.d,a.paired,u.i,case when a.paired then a.d->'membres'->>(u.i::int-1) else '' end,b.nom,substr(u.nom,length(b.nom)+1)
 from (select row_number() over(order by v->>'tableau',v->>'tour',v->>'bloc',v::text) k,v d,
   jsonb_array_length(v->'noms')=jsonb_array_length(v->'membres') paired from jsonb_array_elements(p_matches) v) a
 left join lateral jsonb_array_elements_text(a.d->'noms') with ordinality u(nom,i) on true
 left join lateral (select regexp_replace(u.nom,'( *\[[^]]*\])+$','') nom) b on true
$$;

-- Range une journée. p_matches : tableau de to_jsonb(bcr_actif.lire_matchs). Une journée relue remplace la précédente.
-- La journée est relue aussitôt ; une seule différence annule tout.
create function bcr_archive.store_day(p_tid uuid,p_day date,p_matches jsonb) returns int
language plpgsql set search_path=pg_catalog as $$
declare did int; body jsonb; total int; old_people int[]; new_people int[];
begin
 if p_tid is null or p_day is null or jsonb_typeof(p_matches) is distinct from 'array' then raise exception 'journée invalide' using errcode='22023'; end if;
 total:=jsonb_array_length(p_matches);
 perform pg_advisory_xact_lock(63982574);
 insert into bcr_archive.people(num,nom) select distinct s.num,s.nom from bcr_archive.day_seats(p_matches) s
   where s.i is not null and not exists(select from bcr_archive.people o where o.num=s.num and o.nom=s.nom) order by 1,2;
 with a as (
  select s.k,s.d,s.paired,coalesce(jsonb_agg(o.id order by s.i) filter(where s.i is not null),'[]') p,
    case when bool_or(s.e<>'') then jsonb_agg(nullif(s.e,'') order by s.i) end e
  from bcr_archive.day_seats(p_matches) s left join bcr_archive.people o on o.num=s.num and o.nom=s.nom group by s.k,s.d,s.paired)
 select jsonb_build_object('t',coalesce(jsonb_agg(d->'tableau' order by k),'[]'),'r',coalesce(jsonb_agg(d->'tour' order by k),'[]'),
   'h',coalesce(jsonb_agg(d->'bloc' order by k),'[]'),'l',coalesce(jsonb_agg(d->'lieu' order by k),'[]'),
   's',coalesce(jsonb_agg((select string_agg((c->>0)||'-'||(c->>1),' ' order by n) from jsonb_array_elements(case when jsonb_typeof(d->'score')='array' then d->'score' end) with ordinality y(c,n)) order by k),'[]'),
   'e',coalesce(jsonb_agg(e order by k),'[]'),'m',coalesce(jsonb_agg(case when not paired then d->'membres' end order by k),'[]'),
   'p',coalesce(jsonb_agg(p order by k),'[]'),
   'g',coalesce(string_agg(coalesce(d->>'gagnant','-'),'' order by k),''),'x',coalesce(string_agg(case when d->>'special'='true' then '1' else '0' end,'' order by k),''))
  into body from a;
 select d.id into did from bcr_archive.days d where d.tid=p_tid and d.day=p_day;
 if did is not null then
   select array_agg(distinct v::int) into old_people from bcr_archive.days d cross join lateral jsonb_array_elements(d.data::jsonb->'p') z cross join lateral jsonb_array_elements(z) v where d.id=did;
   update bcr_archive.days set n=total,data=body::text,read_at=clock_timestamp() where id=did;
 else insert into bcr_archive.days(tid,day,n,data) values(p_tid,p_day,total,body::text) returning id into did; end if;
 select coalesce(array_agg(distinct v::int),'{}') into new_people from jsonb_array_elements(body->'p') z cross join lateral jsonb_array_elements(z) v;
 update bcr_archive.presence s set days=array_remove(s.days,did) where s.person=any(old_people) and s.person<>all(new_people);
 insert into bcr_archive.presence as s(person,days) select u,array[did] from unnest(new_people) u
   on conflict(person) do update set days=s.days||excluded.days where not s.days @> excluded.days;
 if (select count(*) from bcr_archive.day_matches(did))<>total
   or exists((select m.detail from bcr_archive.day_matches(did) m) except all (select v from jsonb_array_elements(p_matches) v))
 then raise exception 'archive infidèle : % %',p_tid,p_day; end if;
 return total;
end $$;
revoke all on all tables in schema bcr_archive from public,anon,authenticated,service_role;
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
