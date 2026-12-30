-- Retrait de 66 : rétablit exactement la vue de 64 et les fonctions précédentes. Aucun match intégré n'est retiré ;
-- les résultats précédés d'un horaire quittent de nouveau les statistiques à l'actualisation suivante.
set local search_path=pg_catalog;
do $$
declare x record; def text;
begin
  if to_regprocedure('bcr_actif.equipe_seule(uuid,text,integer)') is null then
    raise exception 'Migration 66 absente.' using errcode='55000'; end if;
  for x in select * from (values
    ('bcr_actif.publier(uuid,date,text)',' and not equipe_seule(t,m.tableau,cnt)',''),
    ('bcr_actif.rapprocher()',' and version_contraire(o,b)) and not equipe_seule(o.tid,o.detail->>''tableau'',jsonb_array_length(o.detail->''membres''))',')'),
    ('bcr_actif.rapprocher_historique(date)',' and version_contraire(o,b)) and not equipe_seule(o.tid,o.detail->>''tableau'',jsonb_array_length(o.detail->''membres''))',')')
  ) v(f,o,n) loop
    def:=pg_get_functiondef(x.f::regprocedure);
    if length(def)-length(replace(def,x.o,''))<>length(x.o) then
      raise exception 'Repère introuvable ou répété dans %.',x.f using errcode='55000'; end if;
    execute replace(def,x.o,x.n);
  end loop;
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
   where coalesce((select r.cle_interne from bcr_actif.registre r where r.id_bcr=p.id)
     !~ '^member[|][A-Z]{2,3}[0-9]{1,12}$',true)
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
          and o.detail->'membres'=(select jsonb_agg(split_part(k.cle,'|',2) order by k.pos) from (
            select j.pos,(select g.cle_interne from bcr_actif.registre g where g.id_bcr=j.id) cle
            from jsonb_array_elements_text(r.joueurs) with ordinality j(id,pos) offset 0) k
            where k.cle is not null)) is true)
      )
      and (r.tournoi,r.jour) not in (select h.tournoi,h.jour from bcr_actif.participations h
                       where h.rencontre like 'lot1-%')
  ))
 )
), screened as (
 select *, count(*) over(partition by tournoi,jour,discipline,roster,coalesce(tour,'')) copies
 from candidates
)
select * from screened where copies=1;

create or replace function bcr_app.day_items(p_event uuid,p_day date)
returns table(match text,status text,discipline text,round text,slot text,per_side integer,observed_at timestamptz)
language sql stable set search_path=pg_catalog as $$
  with obs as (
    select distinct on (ref) ref,etat,recu,detail,bool_or(etat='intégré') over (partition by ref) ever
    from bcr_actif.observations where tid=p_event and j=p_day order by ref,recu desc,version desc
  ), pub as (
    select rencontre,min(discipline) discipline,max(jsonb_array_length(roster))/2 per_side
    from bcr_stats.seats_v1 where tournoi=p_event and jour=p_day group by rencontre
  )
  select coalesce(p.rencontre,'off-'||o.ref),
    bcr_app.source_status(p.rencontre is not null,coalesce(o.ever,false),o.etat),
    coalesce(p.discipline,left(o.detail->>'tableau',200)),left(o.detail->>'tour',100),left(o.detail->>'bloc',100),
    coalesce(p.per_side,case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')/2 end),
    o.recu
  from obs o full join pub p on p.rencontre='off-'||o.ref
$$;

drop function bcr_actif.equipe_seule(uuid,text,integer);
drop function bcr_actif.version_contraire(bcr_actif.observations,bcr_actif.observations);
delete from bcr_actif.rapprochement_etat;
do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'fb496eaff43a2b5b534856cde63312c0'
    or md5(pg_get_functiondef('bcr_actif.publier(uuid,date,text)'::regprocedure))<>'8f809a660c802982066a1fa1bead83e9'
    or md5(pg_get_functiondef('bcr_actif.rapprocher()'::regprocedure))<>'f0ad25b28d2a4b55f557761a72a904c7'
    or md5(pg_get_functiondef('bcr_actif.rapprocher_historique(date)'::regprocedure))<>'1a3e1d1d61cf51e6864beb8a66a1663f'
    or md5(pg_get_functiondef('bcr_app.day_items(uuid,date)'::regprocedure))<>'136355a54af1537004f44da5b9c7e813'
  then raise exception 'Un objet rétabli diffère de sa version d''avant 66.' using errcode='55000'; end if;
end $$;
