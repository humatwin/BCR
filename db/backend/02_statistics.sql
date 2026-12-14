-- Only the backend owner can publish an analytics snapshot.
create schema bcr_stats;
revoke all on schema bcr_stats from public,anon,authenticated;
alter default privileges in schema bcr_stats revoke execute on functions from public;

-- A provisional historical assignment needs explicit evidence for the whole ordered roster.
create table bcr_stats.reviewed_rosters (
 tournoi uuid not null, jour date not null, rencontre text not null,
 joueurs jsonb not null, evidence_ref text not null check(btrim(evidence_ref)<>''),
 primary key(tournoi,jour,rencontre),
 foreign key(tournoi,jour,rencontre) references bcr_actif.scores_lot1
);
alter table bcr_stats.reviewed_rosters enable row level security;
create index reception_review on bcr_actif.reception(tournoi,ref) where etat='à vérifier';

-- Standard best of three to 21. Other formats stay out until explicitly supported.
create view bcr_stats.eligible_v1 with (security_invoker=true) as
with candidates as (
 select m.*, array(select value from jsonb_array_elements_text(joueurs) order by value) roster
 from bcr_actif.matchs_lies m
 where jour<=(now() at time zone 'America/Toronto')::date and btrim(discipline)<>''
 and not exists (
   select from jsonb_array_elements(manches) game
   cross join lateral (select greatest((game->>0)::int,(game->>1)::int) hi,
                              least((game->>0)::int,(game->>1)::int) lo) pts
   where not ((hi=21 and lo<=19) or (hi between 22 and 30 and hi-lo=2) or (hi=30 and lo=29))
 )
 and not exists (
   select from jsonb_array_elements_text(joueurs) p(id)
   left join bcr_actif.registre r on r.id_bcr=p.id
   where r.cle_interne is null or r.cle_interne !~ '^member[|][A-Z]{2,3}[0-9]{1,12}$'
 )
 and (
  (origine='historique' and rencontre ~ '^lot1-[0-9]+$' and exists (
    select from bcr_stats.reviewed_rosters a where (a.tournoi,a.jour,a.rencontre,a.joueurs)
       =(m.tournoi,m.jour,m.rencontre,m.joueurs)
  ))
  or (origine='collecte' and exists (
    select from bcr_actif.resultats r
    join bcr_actif.reception e on e.id=r.reception
    where (r.tournoi,r.jour,'off-'||r.ref)=(m.tournoi,m.jour,m.rencontre)
      and e.source='Tournamentsoftware' and e.etat='intégré'
      and (e.tournoi,e.jour,e.ref,e.discipline,e.joueurs,e.manches)
          =(r.tournoi,r.jour,r.ref,r.discipline,r.joueurs,r.manches)
      and not exists (select from bcr_actif.reception x where x.tournoi=r.tournoi
                      and x.ref=r.ref and x.etat='à vérifier')
      and exists (
        select from bcr_actif.observations o
        where (o.tid,o.j,o.ref)=(r.tournoi,r.jour,r.ref)
        group by o.tid,o.j,o.ref
        having bool_or(o.etat='intégré')
        and bool_and((o.etat in ('intégré','doublon') and o.detail->'score'=r.manches
          and o.detail->>'tableau'=r.discipline and o.detail->>'gagnant'=r.vainqueur
          and o.detail->'special'='false'::jsonb
          and o.detail->'membres'=(select jsonb_agg(split_part(g.cle_interne,'|',2) order by j.pos)
            from jsonb_array_elements_text(r.joueurs) with ordinality j(id,pos)
            join bcr_actif.registre g on g.id_bcr=j.id)) is true)
      )
      and not exists (select from bcr_actif.participations h where h.tournoi=r.tournoi
                       and h.jour=r.jour and h.rencontre like 'lot1-%')
  ))
 )
), screened as (
 select *, count(*) over(partition by tournoi,jour,discipline,roster,coalesce(tour,'')) copies
 from candidates
)
select * from screened where copies=1;

create table bcr_stats.seats_v1 (
 player text not null references bcr_actif.registre(id_bcr),
 tournoi uuid not null, jour date not null, rencontre text not null,
 discipline text not null, origine text not null,
 partner text, opponents text[] not null, won boolean not null,
 pf int not null, pa int not null, gf int not null, ga int not null,
 primary key(player,jour,tournoi,rencontre)
);
create index seats_day on bcr_stats.seats_v1(jour,player);
alter table bcr_stats.seats_v1 enable row level security;
create table bcr_stats.snapshot_v1 (
 singleton boolean primary key default true check(singleton),
 refreshed_at timestamptz not null, matches bigint not null
);
alter table bcr_stats.snapshot_v1 enable row level security;

create function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 delete from seats_v1;
 with matches as materialized (
  select m.*,jsonb_array_length(joueurs)/2 k,
    array(select value from jsonb_array_elements_text(joueurs) with ordinality j(value,pos) order by pos) ids,
    s.* from eligible_v1 m
    cross join lateral (
     select sum(x)::int px,sum(y)::int py,count(*) filter(where x>y)::int gx,count(*) filter(where y>x)::int gy
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(manches) g) games
    ) s
 ), saved as (
 insert into seats_v1
 select ids[i],tournoi,jour,rencontre,discipline,origine,
   case when k=2 then ids[case when i%2=1 then i+1 else i-1 end] end,
   case when i<=k then ids[k+1:2*k] else ids[1:k] end,
   (i<=k)=(vainqueur='A'),
   case when i<=k then px else py end,case when i<=k then py else px end,
   case when i<=k then gx else gy end,case when i<=k then gy else gx end
 from matches cross join lateral generate_series(1,k*2) i
 returning tournoi,jour,rencontre
 )
 select count(distinct (tournoi,jour,rencontre)) into n from saved;
 insert into snapshot_v1(refreshed_at,matches) values(statement_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $$;

create function bcr_stats.summary_v1(p_player text,p_discipline text default null,
 p_partner text default null,p_opponent text default null,p_from date default null,p_to date default null)
returns jsonb language sql stable set search_path=pg_catalog,bcr_stats as $$
 with f as materialized (
  select * from seats_v1 where player=p_player
   and (p_discipline is null or discipline=p_discipline)
   and (p_partner is null or partner=p_partner)
   and (p_opponent is null or opponents @> array[p_opponent])
   and (p_from is null or jour>=p_from) and (p_to is null or jour<=p_to)
 ), days as (
  select jour,bool_and(won) unbeaten,count(*) matches,count(*) filter(where won) wins
  from f group by jour
 ), streaks as (
  select *,count(*) filter(where not unbeaten) over(order by jour desc) run from days
 )
 select jsonb_build_object(
   'matches',count(*),'wins',count(*) filter(where won),'losses',count(*) filter(where not won),
   'win_rate',round(avg(won::int),4),'tournaments',count(distinct tournoi),
   'points_for',coalesce(sum(pf),0),'points_against',coalesce(sum(pa),0),
   'point_difference',coalesce(sum(pf-pa),0),'games_won',coalesce(sum(gf),0),'games_lost',coalesce(sum(ga),0),
   'deciders',count(*) filter(where gf+ga=3),'deciders_won',count(*) filter(where gf+ga=3 and won),
   'first_day',min(jour),'last_day',max(jour),
   'winning_days',(select count(*) from streaks where run=0),
   'best_winning_days',(select coalesce(max(n),0) from (select count(*) n from streaks where unbeaten group by run) z),
   'recent_days',coalesce((select jsonb_agg(d order by jour desc) from
     (select jour,matches,wins from days order by jour desc limit 10) d),'[]'),
   'disciplines',coalesce((select jsonb_agg(d order by discipline) from
     (select discipline,count(*) matches,count(*) filter(where won) wins from f group by discipline) d),'[]'),
   'partners',coalesce((select jsonb_agg(d order by matches desc,partner) from
     (select partner,count(*) matches,count(*) filter(where won) wins from f where partner is not null
       group by partner order by matches desc,partner limit 20) d),'[]')
 ) from f
$$;
revoke all on all tables in schema bcr_stats from public,anon,authenticated;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;
