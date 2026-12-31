-- Retrait de 75 : seul le circuit actuel redonne des places. Une transaction, puis select bcr_stats.refresh_v1(); qui retire
-- les places venues de l'archive et refait les cotes. Les fiches créées et les titres de tournois restent.
do $$ begin
  if to_regclass('bcr_archive.seated') is null then raise exception '75 n''est pas installée' using errcode='55000'; end if;
  if to_regprocedure('bcr_archive.compact(int)') is not null then raise exception 'Retirer 76 d''abord' using errcode='55000'; end if;
end $$;
CREATE OR REPLACE FUNCTION bcr_stats.refresh_seats_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare n bigint; gone bigint; added bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists seat_matches(tournoi uuid,jour date,rencontre text,discipline text,origine text,
  joueurs jsonb,manches jsonb,vainqueur text) on commit drop;
 truncate seat_matches;
 insert into seat_matches select tournoi,jour,rencontre,discipline,origine,joueurs,manches,vainqueur from eligible_v1;
 analyze seat_matches;
 select count(distinct (tournoi,jour,rencontre)) into n from seat_matches;
 delete from seats_v1 s where not exists(select from seat_matches m
  where m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre and m.discipline=s.discipline
   and m.origine=s.origine and m.joueurs=s.roster and m.manches=s.games and (m.vainqueur='A')=(s.won=(s.side='A')));
 get diagnostics gone=row_count;
 with matches as materialized (
  select m.*,jsonb_array_length(joueurs)/2 k,
    array(select value from jsonb_array_elements_text(joueurs) with ordinality j(value,pos) order by pos) ids,
    s.* from seat_matches m
    cross join lateral (
     select sum(x)::int px,sum(y)::int py,count(*) filter(where x>y)::int gx,count(*) filter(where y>x)::int gy
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(manches) g) games
    ) s
  where not exists(select from seats_v1 e where e.tournoi=m.tournoi and e.jour=m.jour and e.rencontre=m.rencontre)
 )
 insert into seats_v1
 select ids[i],tournoi,jour,rencontre,discipline,origine,
   case when k=2 then ids[case when i%2=1 then i+1 else i-1 end] end,
   case when i<=k then ids[k+1:2*k] else ids[1:k] end,
   (i<=k)=(vainqueur='A'),
   case when i<=k then px else py end,case when i<=k then py else px end,
   case when i<=k then gx else gy end,case when i<=k then gy else gx end,
   joueurs,manches,case when i<=k then 'A' else 'B' end,(i-1)%k+1
 from matches cross join lateral generate_series(1,k*2) i;
 get diagnostics added=row_count;
 if (select count(*) from seats_v1)<>(select coalesce(sum(jsonb_array_length(joueurs)),0) from seat_matches)
 then raise exception 'incomplete seats'; end if;
 -- Les petits changements sont suivis par l'analyse automatique de PostgreSQL.
 if (gone+added)*10>(select count(*) from seats_v1) then analyze seats_v1; end if;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_if_new_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare since timestamptz; n bigint;
begin
  if not pg_try_advisory_xact_lock(63982572) then return jsonb_build_object('busy',true); end if;
  select refreshed_at into since from snapshot_v1 where singleton;
  if since is not null and not exists(select from bcr_actif.reception where etat='intégré' and recu>since) then
    return jsonb_build_object('unchanged',true,'snapshot',since);
  end if;
  n:=refresh_v1();
  return jsonb_build_object('refreshed',true,'matches',n);
end $function$;

CREATE OR REPLACE FUNCTION bcr_app.source_status(published boolean, ever_integrated boolean, latest text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    when published then case when latest is null or latest in ('intégré','doublon') then 'validated' else 'correction_pending' end
    when latest is null then 'unknown'
    when ever_integrated and latest not in ('intégré','doublon') then 'correction_pending'
    when latest='sans gagnant' then 'no_result'
    when latest='statut spécial' then 'special'
    else 'pending' end
$function$;

CREATE OR REPLACE FUNCTION bcr_archive.profile_people(p_bcr text)
 RETURNS integer[]
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 select coalesce(array_agg(o.id),'{}') from bcr_actif.registre r join bcr_archive.people o on o.num=substr(r.cle_interne,8)
 where r.id_bcr=p_bcr and r.cle_interne like 'member|_%' and replace(bcr_sync.norm(o.nom),' ','')=replace(bcr_sync.norm(r.nom),' ','')
$function$;

CREATE OR REPLACE FUNCTION bcr_archive.person_cards(p_ids integer[])
 RETURNS TABLE(person integer, id_bcr text, card jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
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
$function$;

drop function bcr_archive.add_seat_matches(int);
drop function bcr_archive.create_profiles(int[]);
drop function bcr_archive.linked(int[]);
drop function bcr_archive.same_member(text,text,text);
drop function bcr_archive.same_name(text[],text[]);
drop function bcr_archive.valid_matches(uuid[]);
drop function bcr_archive.stats_since();
drop table bcr_archive.seated;
