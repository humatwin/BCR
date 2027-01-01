-- Retrait de 82 : table seats_v1 et fonction d'après 75. Une transaction, environ 130 Mo de plus. Les places sont reprises telles quelles.
set local search_path=pg_catalog;
do $$ begin
  if to_regclass('bcr_stats.matches_v1') is null then raise exception '82 n''est pas installée' using errcode='55000'; end if;
  perform pg_advisory_xact_lock(63982572);
end $$;
create table bcr_stats.seats_old (
 player text not null, tournoi uuid not null, jour date not null, rencontre text not null,
 discipline text not null, origine text not null, partner text, opponents text[] not null, won boolean not null,
 pf int not null, pa int not null, gf int not null, ga int not null, roster jsonb not null, games jsonb not null, side text not null, position_in_side smallint not null
);
insert into bcr_stats.seats_old select * from bcr_stats.seats_v1;
-- recent_seats rend des lignes de seats_v1 : même définition, refaite sur la table.
do $$ declare f text:=pg_get_functiondef('bcr_archive.recent_seats(text)'::regprocedure); begin
 drop function bcr_archive.recent_seats(text);
 drop view bcr_stats.seats_v1;
 alter table bcr_stats.seats_old rename to seats_v1;
 execute f;
 revoke all on function bcr_archive.recent_seats(text) from public,anon,authenticated,service_role;
end $$;
drop function bcr_stats.write_seat_v1();
drop table bcr_stats.places_v1,bcr_stats.matches_v1;
alter table bcr_stats.seats_v1 add constraint seats_v1_pkey primary key(player,jour,tournoi,rencontre),
 add constraint seats_v1_player_fkey foreign key(player) references bcr_actif.registre(id_bcr);
create index seats_day on bcr_stats.seats_v1(jour,player);
create index seats_week on bcr_stats.seats_v1((date_trunc('week',jour::timestamp)::date));
create index seats_match on bcr_stats.seats_v1(tournoi,jour,rencontre);
alter table bcr_stats.seats_v1 enable row level security;
revoke all on bcr_stats.seats_v1 from public,anon,authenticated,service_role;
analyze bcr_stats.seats_v1;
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
 delete from seats_v1 s where not exists(select from seat_matches m
  where m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre and m.discipline=s.discipline
   and m.origine=s.origine and m.joueurs=s.roster and m.manches=s.games and (m.vainqueur='A')=(s.won=(s.side='A')))
  and not (s.origine='collecte' and s.tournoi in (select tid from bcr_archive.seated) and s.tournoi not in (select tid from pg_temp.seat_tids)
   and not exists(select from bcr_actif.resultats r where r.tournoi=s.tournoi and r.jour=s.jour and 'off-'||r.ref=s.rencontre));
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
 if (select count(*) from seats_v1 s join seat_matches m on m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre)
  <>(select coalesce(sum(jsonb_array_length(joueurs)),0) from seat_matches)
 then raise exception 'incomplete seats'; end if;
 -- Les petits changements sont suivis par l'analyse automatique de PostgreSQL.
 if (gone+added)*10>(select count(*) from seats_v1) then analyze seats_v1; end if;
 select count(*) into n from seats_v1 where side='A' and position_in_side=1;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $$;

revoke all on function bcr_stats.refresh_seats_v1() from public,anon,authenticated,service_role;
