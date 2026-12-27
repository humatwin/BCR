-- Retrait de 64 : rétablit exactement la vue de 05 et la fonction de 42. Aucune donnée touchée.
set local search_path=pg_catalog;
do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'fb496eaff43a2b5b534856cde63312c0'
    or (select md5(prosrc) from pg_proc where oid='bcr_stats.rankings_at_v1(date)'::regprocedure)<>'d58ecea3358f24f1e6f664e8748358c0'
  then raise exception 'Migration 64 absente ou objets modifiés depuis.' using errcode='55000'; end if;
end $$;

create or replace view bcr_stats.eligible_v1 with (security_invoker=true) as
with candidates as (
 select m.*, array(select value from jsonb_array_elements_text(joueurs) order by value) roster
 from bcr_actif.matchs_lies m
 where jour<=(now() at time zone 'America/Toronto')::date and btrim(discipline)<>''
 and (
   select bool_and((hi=21 and lo<=19) or (hi between 22 and 30 and hi-lo=2) or (hi=30 and lo=29))
       or bool_and((hi=15 and lo<=13) or (hi between 16 and 21 and hi-lo=2) or (hi=21 and lo=20))
   from jsonb_array_elements(manches) game
   cross join lateral (select greatest((game->>0)::int,(game->>1)::int) hi,
                              least((game->>0)::int,(game->>1)::int) lo) pts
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

do $$
declare f constant regprocedure:='bcr_stats.rankings_at_v1(date)'; def text:=pg_get_functiondef(f);
  o constant text:='where jour between (p_day-interval ''12 months'')::date and p_day offset 0) x offset 0) l';
  n constant text:='where jour between (p_day-interval ''12 months'')::date and p_day) x) l';
begin
  if length(def)-length(replace(def,o,''))<>length(o) then
    raise exception 'Repère introuvable ou répété dans rankings_at_v1().' using errcode='55000'; end if;
  execute replace(def,o,n);
end $$;

do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'5566c99bebca3cd217c3213567ab8f55'
    or (select md5(prosrc) from pg_proc where oid='bcr_stats.rankings_at_v1(date)'::regprocedure)<>'82add08dd5dff6c1e3fb90d493cc5d1e'
  then raise exception 'Les objets rétablis diffèrent de ceux de 05 et 42.' using errcode='55000'; end if;
end $$;
