-- 82 • Chaque match compté est rangé une seule fois. Une transaction après 81.
-- Constat (2027-01-01, forfait de 500 Mo) : seats_v1 répétait tout le match pour chacun de ses 2 ou 4 joueurs, 130 Mo en production.
-- matches_v1 porte le match, places_v1 la place de chaque joueur (1 à 2k, le côté A d'abord). seats_v1 devient une vue avec les mêmes
-- colonnes, le même ordre et les mêmes valeurs : aucune des 35 fonctions qui la lisent ne change. Seule refresh_seats_v1 écrit autrement.
-- L'installation compare chaque ligne avant de retirer l'ancienne table. Environ 60 Mo de plus pendant la transaction.
-- Retrait : db/rollback/82_seats_space.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if (select md5(prosrc) from pg_proc where oid=to_regprocedure('bcr_stats.refresh_seats_v1()')) is distinct from '392adb672cecfbf1bfe1bcea27b1919f'
    or (select relkind from pg_class where oid=to_regclass('bcr_stats.seats_v1')) is distinct from 'r'
  then raise exception '75 à 81 doivent être installées avant 82, sans autre changement' using errcode='55000'; end if;
  perform pg_advisory_xact_lock(63982572);
  lock table bcr_stats.seats_v1 in share mode;
end $$;

create table bcr_stats.matches_v1 (
 id int generated always as identity primary key,
 won_a boolean not null, points_a smallint not null, points_b smallint not null, games_a smallint not null, games_b smallint not null,
 jour date not null, tournoi uuid not null, rencontre text not null, discipline text not null, origine text not null,
 roster text[] not null check(cardinality(roster) in(2,4)), games jsonb not null
);
create table bcr_stats.places_v1 (
 match int not null, pos smallint not null, player text not null
);
insert into bcr_stats.matches_v1(tournoi,jour,rencontre,discipline,origine,roster,games,won_a,points_a,points_b,games_a,games_b)
 select tournoi,jour,rencontre,discipline,origine,array(select jsonb_array_elements_text(roster)),games,won,pf,pa,gf,ga
 from bcr_stats.seats_v1 where side='A' and position_in_side=1 order by jour,tournoi,rencontre;
insert into bcr_stats.places_v1(match,pos,player)
 select m.id,u.pos,u.player from bcr_stats.matches_v1 m cross join lateral unnest(m.roster) with ordinality u(player,pos) order by u.player,m.id;
alter table bcr_stats.matches_v1 add unique(tournoi,jour,rencontre);
create index matches_day on bcr_stats.matches_v1(jour);
alter table bcr_stats.places_v1 add primary key(player,match),
 add foreign key(player) references bcr_actif.registre(id_bcr),
 add foreign key(match) references bcr_stats.matches_v1 on delete cascade;
create unique index places_match on bcr_stats.places_v1(match,pos);
alter table bcr_stats.matches_v1 enable row level security;
alter table bcr_stats.places_v1 enable row level security;
analyze bcr_stats.matches_v1;
analyze bcr_stats.places_v1;

create view bcr_stats.seats_v2 with (security_invoker=true) as
 select p.player,m.tournoi,m.jour,m.rencontre,m.discipline,m.origine,
  case when cardinality(m.roster)=4 then m.roster[case when p.pos%2=1 then p.pos+1 else p.pos-1 end] end partner,
  case when p.pos*2<=cardinality(m.roster) then m.roster[cardinality(m.roster)/2+1:] else m.roster[:cardinality(m.roster)/2] end opponents,
  (p.pos*2<=cardinality(m.roster))=m.won_a won,
  case when p.pos*2<=cardinality(m.roster) then m.points_a else m.points_b end::int pf,
  case when p.pos*2<=cardinality(m.roster) then m.points_b else m.points_a end::int pa,
  case when p.pos*2<=cardinality(m.roster) then m.games_a else m.games_b end::int gf,
  case when p.pos*2<=cardinality(m.roster) then m.games_b else m.games_a end::int ga,
  to_jsonb(m.roster) roster,m.games,
  case when p.pos*2<=cardinality(m.roster) then 'A' else 'B' end side,
  ((p.pos-1)%(cardinality(m.roster)/2)+1)::smallint position_in_side
 from bcr_stats.places_v1 p join bcr_stats.matches_v1 m on m.id=p.match;

-- Aucune ligne perdue, ajoutée ou changée, colonne par colonne.
do $$ declare a text; b text; begin
 select count(*)||':'||sum(hashtextextended(s::text,0)::numeric)||':'||sum(hashtextextended(s::text,82)::numeric) into a from bcr_stats.seats_v1 s;
 select count(*)||':'||sum(hashtextextended(s::text,0)::numeric)||':'||sum(hashtextextended(s::text,82)::numeric) into b from bcr_stats.seats_v2 s;
 if a is distinct from b then raise exception 'places différentes : % / %',a,b; end if;
 if (select array_agg(attname||' '||format_type(atttypid,atttypmod) order by attnum) from pg_attribute where attrelid='bcr_stats.seats_v1'::regclass and attnum>0 and not attisdropped)
  <>(select array_agg(attname||' '||format_type(atttypid,atttypmod) order by attnum) from pg_attribute where attrelid='bcr_stats.seats_v2'::regclass and attnum>0)
 then raise exception 'colonnes différentes'; end if;
end $$;
-- recent_seats rend des lignes de seats_v1 : même définition, refaite sur la vue.
do $$ declare f text:=pg_get_functiondef('bcr_archive.recent_seats(text)'::regprocedure); begin
 drop function bcr_archive.recent_seats(text);
 drop table bcr_stats.seats_v1;
 alter view bcr_stats.seats_v2 rename to seats_v1;
 execute f;
 revoke all on function bcr_archive.recent_seats(text) from public,anon,authenticated,service_role;
end $$;
revoke all on bcr_stats.seats_v1,bcr_stats.matches_v1,bcr_stats.places_v1 from public,anon,authenticated,service_role;

-- Écriture place par place à travers la vue, pour les suites d'essais et une correction à la main. Le calcul ne s'en sert pas.
create function bcr_stats.write_seat_v1() returns trigger language plpgsql set search_path=pg_catalog,bcr_stats as $$
declare k int; a boolean; begin
 if tg_op='DELETE' then delete from matches_v1 where tournoi=old.tournoi and jour=old.jour and rencontre=old.rencontre; return old; end if;
 a:=new.side='A'; k:=jsonb_array_length(new.roster)/2;
 insert into matches_v1(tournoi,jour,rencontre,discipline,origine,roster,games,won_a,points_a,points_b,games_a,games_b)
  values(new.tournoi,new.jour,new.rencontre,new.discipline,new.origine,array(select jsonb_array_elements_text(new.roster)),new.games,new.won=a,
   case when a then new.pf else new.pa end,case when a then new.pa else new.pf end,case when a then new.gf else new.ga end,case when a then new.ga else new.gf end)
  on conflict(tournoi,jour,rencontre) do nothing;
 insert into places_v1(match,pos,player) select id,new.position_in_side+case when a then 0 else k end,new.player from matches_v1 where tournoi=new.tournoi and jour=new.jour and rencontre=new.rencontre;
 return new;
end $$;
create trigger write_seat instead of insert or delete on bcr_stats.seats_v1 for each row execute function bcr_stats.write_seat_v1();

-- 75, avec un match par ligne. Mêmes règles de retrait, d'ajout et de refus.
create or replace function bcr_stats.refresh_seats_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint; gone bigint; added bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists seat_matches(tournoi uuid,jour date,rencontre text,discipline text,origine text,
  joueurs jsonb,manches jsonb,vainqueur text) on commit drop;
 truncate seat_matches;
 insert into seat_matches select tournoi,jour,rencontre,discipline,origine,joueurs,manches,vainqueur from eligible_v1;
 perform bcr_archive.add_seat_matches();
 analyze seat_matches;
 delete from matches_v1 s where not exists(select from seat_matches m
  where m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre and m.discipline=s.discipline
   and m.origine=s.origine and m.joueurs=to_jsonb(s.roster) and m.manches=s.games and (m.vainqueur='A')=s.won_a)
  and not (s.origine='collecte' and s.tournoi in (select tid from bcr_archive.seated) and s.tournoi not in (select tid from pg_temp.seat_tids)
   and not exists(select from bcr_actif.resultats r where r.tournoi=s.tournoi and r.jour=s.jour and 'off-'||r.ref=s.rencontre));
 get diagnostics gone=row_count;
 with added_matches as (
  insert into matches_v1(tournoi,jour,rencontre,discipline,origine,roster,games,won_a,points_a,points_b,games_a,games_b)
  select m.tournoi,m.jour,m.rencontre,m.discipline,m.origine,array(select value from jsonb_array_elements_text(m.joueurs) with ordinality j(value,pos) order by pos),
   m.manches,m.vainqueur='A',s.* from seat_matches m
    cross join lateral (
     select sum(x),sum(y),count(*) filter(where x>y),count(*) filter(where y>x)
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(m.manches) g) games
    ) s
  where not exists(select from matches_v1 e where e.tournoi=m.tournoi and e.jour=m.jour and e.rencontre=m.rencontre)
  order by m.jour,m.tournoi,m.rencontre returning id,roster
 )
 insert into places_v1(player,match,pos) select u.player,a.id,u.pos from added_matches a cross join lateral unnest(a.roster) with ordinality u(player,pos);
 get diagnostics added=row_count;
 if (select coalesce(sum(cardinality(s.roster)),0) from matches_v1 s join seat_matches m on m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre)
   <>(select coalesce(sum(jsonb_array_length(joueurs)),0) from seat_matches)
  or (select count(*) from places_v1)<>(select coalesce(sum(cardinality(roster)),0) from matches_v1)
 then raise exception 'incomplete seats'; end if;
 -- Les petits changements sont suivis par l'analyse automatique de PostgreSQL.
 if (gone*3+added)*10>(select count(*) from places_v1) then analyze matches_v1; analyze places_v1; end if;
 select count(*) into n from matches_v1;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $$;

revoke all on function bcr_stats.refresh_seats_v1(),bcr_stats.write_seat_v1() from public,anon,authenticated,service_role;
