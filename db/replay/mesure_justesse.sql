-- Mesure de justesse de la cote : les matchs depuis le 31 août 2026 prédits par la cote de la semaine d'avant.
-- « base » : sans les tournois provinciaux, départ à 1500 (avant 67 et 68). « neuf » : 67 à 76, niveaux calibrés avant cette date.
-- Rien n'est gardé : le bloc finit par une erreur « MESURE {…} » qui annule tout. Trois à quatre minutes sur le staging, donc par
-- une tâche pg_cron unique, résultat dans cron.job_run_details. Avancement : verrous consultatifs de classe 777.
-- global : version, jeu, matchs, perte logarithmique, % de bons gagnants. ecarts : version, jeu, province, discipline, matchs,
-- % réel, % attendu, points à ajouter à la province pour que l'attendu égale le réel (joueurs d'au moins 8 matchs).
do $mes$
declare res jsonb:='{}'; vv text; corps text; cut date:='2026-08-31'; pass int; nm text;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table rated_all on commit drop as select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date week,s.side,s.position_in_side pos,
   (bcr_app.rating_event_v2(r.tournoi)).body body from (select * from bcr_stats.rated_seats_v2()) r join bcr_stats.seats_v1 s using(player,jour,tournoi,rencontre) limit 0;
 create temporary table evs on commit drop as select tournoi,(bcr_app.rating_event_v2(tournoi)).body body from (select distinct tournoi from bcr_stats.seats_v1) x;
 analyze evs; perform pg_advisory_xact_lock(777,1);
 insert into rated_all select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date,s.side,s.position_in_side,e.body
  from bcr_stats.rated_seats_v2() r join bcr_stats.seats_v1 s using(player,jour,tournoi,rencontre) join evs e using(tournoi);
 create temporary table rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,opponents text[],won boolean,discipline text,week date) on commit drop;
 create index on rated_v2(week); analyze rated_all; perform pg_advisory_xact_lock(777,2);
 create temporary table rating_prior(week date,player text,pool text,r float8,vol float8,dev float8,n int,primary key(week,player,pool)) on commit drop;
 create temporary table ratings_run(like bcr_stats.ratings_v2,primary key(player,pool,period_start)) on commit drop;
 create temporary table prov on commit drop as select id_bcr player,substring(cle_interne from '^member[|](AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$') p from bcr_actif.registre;
 analyze prov;
 create temporary table pred(v text,tournoi uuid,jour date,rencontre text,pool text,body text,a_won boolean,diff float8,g float8,nmin int,pa text,pb text,nb int) on commit drop;
 corps:=pg_get_functiondef('bcr_stats.rate_weeks_v2(date,date)'::regprocedure);
 if corps not like '%coalesce(p.r,s.r)%' then raise exception 'copie'; end if;
 corps:=replace(replace(corps,'bcr_stats.rate_weeks_v2','pg_temp.rate_base'),'coalesce(p.r,s.r)','coalesce(p.r,1500)');
 execute corps;
 foreach vv in array array['base','neuf'] loop
  truncate rated_v2,rating_prior,ratings_run; 
  insert into rated_v2 select player,tournoi,jour,rencontre,pool,partner,opponents,won,discipline,week from rated_all where vv='neuf' or body<>'provincial';
  analyze rated_v2;
  if vv='base' then perform pg_temp.rate_base('1900-01-01','infinity');
  else
   delete from bcr_stats.rating_levels_v2;
   for pass in 1..4 loop
    truncate ratings_run; perform bcr_stats.rate_weeks_v2('1900-01-01',cut);
    delete from bcr_stats.rating_levels_v2;
    insert into bcr_stats.rating_levels_v2 select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
    analyze bcr_stats.rating_levels_v2; perform pg_advisory_xact_lock(777,10+pass);
   end loop;
   truncate ratings_run; perform bcr_stats.rate_weeks_v2('1900-01-01','infinity');
  end if;
  perform pg_advisory_xact_lock(777,case when vv='base' then 5 else 15 end);
  insert into pred
   select vv,m.tournoi,m.jour,m.rencontre,m.pool,m.body,bool_or(m.won) filter(where m.side='A'),
    avg(p.r) filter(where m.side='A')-avg(p.r) filter(where m.side='B'),
    1/sqrt(1+3*(sum(p.dev^2)/(count(*)/2.0)^2/173.7178^2)/pi()^2),min(p.n),
    case when count(distinct coalesce(x.p,'?')) filter(where m.side='A')=1 then min(coalesce(x.p,'?')) filter(where m.side='A') end,
    case when count(distinct coalesce(x.p,'?')) filter(where m.side='B')=1 then min(coalesce(x.p,'?')) filter(where m.side='B') end
   from rated_all m join rating_prior p on p.week=m.week and p.player=m.player and p.pool=m.pool left join prov x on x.player=m.player
   where m.week>=cut and (vv='neuf' or m.body<>'provincial') group by m.tournoi,m.jour,m.rencontre,m.pool,m.body;
 end loop;
 analyze pred; perform pg_advisory_xact_lock(777,20);
 update pred p set nb=b.nmin from pred b where b.v='base' and b.tournoi=p.tournoi and b.jour=p.jour and b.rencontre=p.rencontre;
 create temporary table e on commit drop as select *,1/(1+10^(-g*diff/400)) ex from pred;
 select jsonb_agg(jsonb_build_array(v,jeu,n,perte,bon) order by jeu,v) into res from (select s.v,jeu,count(*) n,round(avg(-ln(greatest(case when a_won then ex else 1-ex end,1e-9)))::numeric,4) perte,
   round(100*avg(case when diff=0 then 0.5 when (diff>0)=a_won then 1 else 0 end)::numeric,1) bon from (select x.jeu,x.a_won,x.ex,x.diff,x.v from (select 'BC et QC' jeu,* from e where body<>'provincial' union all select 'tous',* from e where v='neuf') x) s group by s.v,jeu) z;
 -- Écart d'un groupe contre les autres : points à ajouter pour que l'attendu égale le réel (dichotomie).
 create temporary table gaps(v text,jeu text,p text,pool text,n int,reel numeric,attendu numeric,pts int) on commit drop;
 insert into gaps
 with recursive t as (
  select v,jeu,p,pool,won,sgn*diff d,g from (select 'BC et QC' jeu,* from e where body<>'provincial' union all select 'tous',* from e where v='neuf') e
   cross join lateral (values(case when pa='QC' then 'Québec' when pa in ('ON','BC','AB') then pa when pa='?' then '?' else 'Autres' end,pb,1,a_won),(case when pb='QC' then 'Québec' when pb in ('ON','BC','AB') then pb when pb='?' then '?' else 'Autres' end,pa,-1,not a_won)) q(p,other,sgn,won)
   where pa is not null and pb is not null and pa<>'?' and pb<>'?' and (case when other='QC' then 'Québec' when other in ('ON','BC','AB') then other else 'Autres' end)<>p and case when jeu='tous' then nmin else nb end>=8),
 g as (select v,jeu,p,'tout' pool,won,d,g from t union all select v,jeu,p,pool,won,d,g from t where jeu='tous'),
 k as (select v,jeu,p,pool,array_agg(d) ds,array_agg(g) gs,count(*)::int n,sum(won::int)::float8 w,avg(1/(1+10^(-g*d/400))) ex from g group by v,jeu,p,pool),
 b as (select k.*,-1000::float8 lo,1000::float8 hi,0 i from k
  union all select v,jeu,p,pool,ds,gs,n,w,ex,case when f<w then mid else lo end,case when f<w then hi else mid end,i+1 from (select b.*,(lo+hi)/2 mid,(select sum(1/(1+10^(-gg*(dd+(lo+hi)/2)/400))) from unnest(ds,gs) u(dd,gg)) f from b where i<14) z)
 select v,jeu,p,pool,n,round((100*w/n)::numeric,1),round((100*ex)::numeric,1),round((lo+hi)/2) from b where i=14;
 res:=jsonb_build_object('global',res,'ecarts',(select jsonb_agg(jsonb_build_array(v,jeu,p,pool,n,reel,attendu,pts) order by jeu,pool,p,v) from gaps));
 raise exception 'MESURE %',res;
end $mes$;
