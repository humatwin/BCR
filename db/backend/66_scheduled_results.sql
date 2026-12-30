-- 66 • Résultats masqués par l'horaire lu avant le match. Requiert 61 et 64. Une transaction.
-- Cause : depuis la collecte minute par minute (décembre 2026), chaque match est d'abord lu à l'horaire, sans gagnant,
-- puis avec son résultat. Deux règles écrites quand un match n'était lu qu'une fois le terminé exigeaient que TOUTES
-- les versions lues concordent. L'horaire suffisait donc à bloquer le résultat pour toujours.
-- ABC 4 - Québec SJE 2026, 19 décembre : 278 matchs sur 400 « en vérification », 52 publiés.
--  1. eligible_v1 : l'horaire (« sans gagnant ») lu AVANT le résultat ne le bloque plus. Une version lue après, un
--     autre score ou un statut spécial bloque toujours.
--  2. rapprocher() et rapprocher_historique() : même règle, et deux versions du même résultat (durée ajoutée,
--     étiquette de nom) ne se bloquent plus. Un autre score, gagnant ou joueur bloque toujours. Le choix d'une fiche
--     (numéro, homonymes) ne change pas.
--  3. Double lu pendant que le tableau se remplit : la source montre parfois le score avant la deuxième équipe. Deux
--     coéquipiers passaient alors pour un simple. Ces lectures ne sont plus intégrées, rapprochées ni publiées ; le
--     match complet, lu ensuite, l'est normalement.
--  4. day_items : une fois la journée passée, les cases d'horaire jamais jouées sous cette forme (« à déterminer »,
--     horaire modifié, équipe incomplète) ne sont plus listées comme des matchs sans résultat.
-- Aucune ligne existante modifiée. Signatures, droits et tâches inchangés. Retrait : db/rollback/66_scheduled_results.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'fb496eaff43a2b5b534856cde63312c0'
    or md5(pg_get_functiondef('bcr_actif.publier(uuid,date,text)'::regprocedure))<>'8f809a660c802982066a1fa1bead83e9'
    or md5(pg_get_functiondef('bcr_actif.rapprocher()'::regprocedure))<>'f0ad25b28d2a4b55f557761a72a904c7'
    or md5(pg_get_functiondef('bcr_actif.rapprocher_historique(date)'::regprocedure))<>'1a3e1d1d61cf51e6864beb8a66a1663f'
    or md5(pg_get_functiondef('bcr_app.day_items(uuid,date)'::regprocedure))<>'136355a54af1537004f44da5b9c7e813'
  then raise exception 'Un objet a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

-- `b`, autre version du même match, contredit-elle le résultat `o` ?
create function bcr_actif.version_contraire(o bcr_actif.observations, b bcr_actif.observations) returns boolean
language sql immutable set search_path=pg_catalog as $$
  select not (
    (b.etat='sans gagnant' and b.recu<o.recu)
    or (b.etat in ('identités à rapprocher','intégré','doublon')
      and (b.detail->'score',b.detail->'gagnant',b.detail->'membres',b.detail->'tableau',b.detail->'special')
        is not distinct from (o.detail->'score',o.detail->'gagnant',o.detail->'membres',o.detail->'tableau',o.detail->'special')))
$$;

-- Deux joueurs seulement dans un tableau de double : une équipe sans son adversaire.
create function bcr_actif.equipe_seule(p_tid uuid, p_tableau text, p_joueurs integer) returns boolean
language sql stable set search_path=pg_catalog as $$
  select case when p_joueurs is distinct from 2 then false
    when bcr_app.discipline_rule(p_tableau) is not null then bcr_app.discipline_rule(p_tableau)->>'kind'<>'singles'
    -- Nom de tableau inconnu : un double s'il contient au moins un match à quatre.
    else exists(select from bcr_actif.observations o where o.tid=p_tid and o.detail->>'tableau'=p_tableau
      and jsonb_typeof(o.detail->'membres')='array' and jsonb_array_length(o.detail->'membres')=4) end
$$;
revoke all on function bcr_actif.version_contraire(bcr_actif.observations,bcr_actif.observations),
  bcr_actif.equipe_seule(uuid,text,integer) from public,anon,authenticated;

do $$
declare x record; def text;
begin
  for x in select * from (values
    ('bcr_actif.publier(uuid,date,text)','elsif cnt in (2,4) and cnt=cardinality(m.noms) and',
     'elsif cnt in (2,4) and cnt=cardinality(m.noms) and not equipe_seule(t,m.tableau,cnt) and'),
    ('bcr_actif.rapprocher()','b.ref=o.ref and b.version<>o.version)',
     'b.ref=o.ref and b.version<>o.version and version_contraire(o,b)) and not equipe_seule(o.tid,o.detail->>''tableau'',jsonb_array_length(o.detail->''membres''))'),
    ('bcr_actif.rapprocher_historique(date)','b.ref=o.ref and b.version<>o.version)',
     'b.ref=o.ref and b.version<>o.version and version_contraire(o,b)) and not equipe_seule(o.tid,o.detail->>''tableau'',jsonb_array_length(o.detail->''membres''))')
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
          -- 66 : l'horaire lu avant le résultat ne contredit pas le résultat.
          and not (o.etat='sans gagnant' and o.recu<(select min(i.recu) from bcr_actif.observations i
            where (i.tid,i.j,i.ref,i.etat)=(r.tournoi,r.jour,r.ref,'intégré')))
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
      -- 66 : deux joueurs dans un tableau de double sont une équipe lue sans son adversaire, pas un match.
      and (jsonb_array_length(r.joueurs)=4
        or (r.discipline not in (select d.l from (select distinct q.discipline l from bcr_actif.resultats q
                       where jsonb_array_length(q.joueurs)=2) d where bcr_app.discipline_rule(d.l)->>'kind' in ('doubles','mixed'))
          and (r.tournoi,r.discipline) not in (select q.tournoi,q.discipline from bcr_actif.resultats q
                       where jsonb_array_length(q.joueurs)=4)))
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
  -- 66 : journée passée, case d'horaire jamais jouée sous cette forme ou équipe incomplète : pas un match.
  where p.rencontre is not null or p_day>=(now() at time zone 'America/Toronto')::date
    or not (o.etat='sans gagnant' and not o.ever
      or case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')<2
        or bcr_actif.equipe_seule(p_event,o.detail->>'tableau',jsonb_array_length(o.detail->'membres')) else false end)
$$;

-- Les matchs en attente sont réessayés au prochain passage (5 minutes), avec les nouvelles règles.
delete from bcr_actif.rapprochement_etat;
