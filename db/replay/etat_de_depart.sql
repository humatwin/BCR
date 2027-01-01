-- État de départ de la cote (79) : cote de chacun à la fin d'août 2025, d'après la saison 2024-2025 de l'archive. Une seule fois.
-- Après 79, saison 2024-2025 lue. Quelques minutes au repos : à lancer par une tâche pg_cron unique (statement_timeout='60min').
-- Niveaux calibrés sur les semaines d'avant p_cut. Écrit rating_seeds_v2 seulement, puis demande un calcul complet.
create or replace function pg_temp.etat_de_depart(p_cut date) returns bigint language plpgsql set search_path=pg_catalog as $f$
declare d text; tids uuid[]; i int; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 -- valid_matches (75), une saison plus tôt.
 d:=pg_get_functiondef('bcr_archive.valid_matches(uuid[])'::regprocedure);
 if d not like '%bcr_archive.stats_since()%' then raise exception 'copie'; end if;
 execute replace(replace(d,'bcr_archive.valid_matches','pg_temp.old_matches'),'bcr_archive.stats_since()',$q$date '2024-09-01'$q$);
 create temporary table old(tid uuid,day date,ref text,discipline text,people int[],manches jsonb,vainqueur text) on commit drop;
 for i in 0..7 loop
  select array_agg(tid) into tids from (select t.tid,row_number() over(order by t.tid) k from bcr_archive.tournaments t
   where t.starts_on between '2024-08-01' and '2025-08-31' and bcr_app.rating_body_rule(t.title,t.organizer) is not null
    and exists(select from bcr_archive.days x where x.tid=t.tid)) z where k%8=i;
  insert into old select * from pg_temp.old_matches(tids) where day<'2025-09-01';
 end loop;
 -- Fiche si elle existe. Sinon le numéro, avec le nom s'il n'est pas provincial ; jamais un numéro dont la fiche porte un autre nom.
 create temporary table who(person int primary key,k text,num text,nom text) on commit drop;
 insert into who select o.id,coalesce(l.id_bcr,'n:'||o.num||'|'||case when off then '' else bcr_actif.nom_cle(o.nom) end),o.num,bcr_actif.nom_cle(coalesce(r.nom,o.nom))
  from bcr_archive.people o cross join lateral (select o.num ~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$' off) z
  left join (select person,min(id_bcr) id_bcr from bcr_archive.linked((select array_agg(distinct u) from old,unnest(people) u)) group by 1) l on l.person=o.id
  left join bcr_actif.registre r on r.id_bcr=l.id_bcr where o.id in (select unnest(people) from old);
 create temporary table rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,opponents text[],won boolean,discipline text,week date) on commit drop;
 insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from bcr_stats.rated_seats_v2() r join bcr_stats.seats_v1 s using(player,jour,tournoi,rencontre) where r.jour<p_cut;
 insert into rated_v2
 with lab as materialized (select discipline,c,bcr_app.discipline_v1(discipline,c/2)->>'kind' kind from (select distinct discipline,cardinality(people) c from old) x),
 q as materialized (select old.*,lab.kind,cardinality(people) c,(select array_agg(w.k order by u.n) from unnest(old.people) with ordinality u(v,n) join who w on w.person=u.v) p
  from old join lab on lab.discipline=old.discipline and lab.c=cardinality(old.people) where lab.kind is not null)
 select p[j],tid,day,'off-'||ref,kind,case when c=4 then p[case when j%2=1 then j+1 else j-1 end] end,
  case when j<=c/2 then p[c/2+1:c] else p[1:c/2] end,(j<=c/2)=(vainqueur='A'),discipline,date_trunc('week',day::timestamp)::date
 from q cross join lateral generate_series(1,c) j where (select count(distinct x) from unnest(p) x)=c;
 create index on rated_v2(week); analyze rated_v2;
 create temporary table rating_prior(week date,player text,pool text,r float8,vol float8,dev float8,n int,primary key(week,player,pool)) on commit drop;
 create temporary table ratings_run(like bcr_stats.ratings_v2,primary key(player,pool,period_start)) on commit drop;
 create temporary table anchors_run(season int,pool text,anchor float8,primary key(season,pool)) on commit drop;
 delete from bcr_stats.rating_levels_v2;
 for i in 1..5 loop
  truncate ratings_run,anchors_run;
  perform bcr_stats.rate_weeks_v2('1900-01-01',case when i<5 then p_cut else date '2025-09-01' end);
  exit when i=5;
  delete from bcr_stats.rating_levels_v2;
  insert into bcr_stats.rating_levels_v2 select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
  analyze bcr_stats.rating_levels_v2;
 end loop;
 delete from bcr_stats.rating_seeds_v2;
 insert into bcr_stats.rating_seeds_v2(num,nom,pool,rating,rd,sigma,period_start)
 select distinct on(w.num,h.pool) w.num,w.nom,h.pool,h.rating,h.rd,h.sigma,h.period_start
 from ratings_run h join (select distinct k,num,nom from who) w on w.k=h.player
 where w.k not like 'n:%' or not exists(select from bcr_actif.registre r where r.cle_interne='member|'||w.num)
 order by w.num,h.pool,h.period_start desc;
 get diagnostics n=row_count;
 update bcr_stats.rating_calibration_v2 set before_week='1900-01-01' where singleton;
 return n;
end $f$;
-- Coupure de l'essai du 2026-12-31 : l'état installé est celui qui a été mesuré.
select pg_temp.etat_de_depart('2026-08-31');
