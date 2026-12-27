-- Suite 64 : mêmes matchs retenus et mêmes classements qu'avant. Deux transactions, annulées. Aucune donnée gardée.
-- Transaction 1 : l'ancienne vue (05) recréée dans pg_temp, comparée à la nouvelle sur trois tournois réels, puis sur
-- des cas fabriqués à partir d'un vrai match (numéros, versions, lot1…).
begin;
set local statement_timeout='55s';
create view pg_temp.ancienne as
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

create temporary table t64(tournoi uuid primary key) on commit drop;
create function pg_temp.compare(cas text) returns int language plpgsql as $$
declare ids uuid[]:=array(select tournoi from t64); n int; ecarts int; begin
  drop table if exists pg_temp.a64; drop table if exists pg_temp.b64;
  create temporary table a64 as select * from pg_temp.ancienne where tournoi=any(ids);
  create temporary table b64 as select * from bcr_stats.eligible_v1 where tournoi=any(ids);
  select count(*) into ecarts from ((table a64 except all table b64) union all (table b64 except all table a64)) d;
  if ecarts<>0 then raise exception '% : % écarts',cas,ecarts; end if;
  select count(*) into n from b64; return n;
end $$;
-- Applique un changement, compare, puis l'annule. Rend le nombre de matchs retenus.
create function pg_temp.cas(nom text,changement text) returns int language plpgsql as $$
begin
  begin
    execute changement;
    raise exception using errcode='ZZ064',message=pg_temp.compare(nom)::text;
  exception when sqlstate 'ZZ064' then return sqlerrm::int; end;
end $$;
do $$
declare m record; m2 record; autre bigint; base int; n int; jour_n int; lot text; begin
  insert into t64 select tournoi from bcr_actif.resultats group by tournoi having count(*) between 40 and 250
    order by count(distinct jour) desc,tournoi limit 3;
  base:=pg_temp.compare('données réelles');
  if base<100 then raise exception 'trop peu de matchs pour le test : %',base; end if;
  select b.*,substr(b.rencontre,5) ref into m from b64 b where jsonb_array_length(b.joueurs)=4 order by b.tournoi,b.jour,b.rencontre limit 1;
  select b.* into m2 from b64 b where (b.tournoi,b.jour)=(m.tournoi,m.jour) and b.rencontre<>m.rencontre order by b.rencontre limit 1;
  select count(*) into jour_n from b64 b where (b.tournoi,b.jour)=(m.tournoi,m.jour);
  select id into autre from bcr_actif.reception where tournoi not in (select tournoi from t64) and etat='intégré' order by id limit 1;
  if m2.rencontre is null or autre is null then raise exception 'données de test introuvables'; end if;

  if pg_temp.cas('joueur sans numéro',format('update bcr_actif.registre set cle_interne=''amateur|test-64'' where id_bcr=%L',m.joueurs->>0))>=base
    then raise exception 'joueur sans numéro retenu'; end if;
  if pg_temp.cas('autre numéro de membre',format('update bcr_actif.registre set cle_interne=''member|ZZ640000001'' where id_bcr=%L',m.joueurs->>1))>=base
    then raise exception 'numéro différent retenu'; end if;
  n:=pg_temp.cas('ordre des membres',format('update bcr_actif.observations set detail=jsonb_set(detail,''{membres}'',jsonb_build_array(detail->''membres''->1,detail->''membres''->0,detail->''membres''->2,detail->''membres''->3)) where tid=%L and ref=%L',m.tournoi,m.ref));
  if n<>base-1 then raise exception 'ordre des membres : %',n; end if;
  n:=pg_temp.cas('membre manquant',format('update bcr_actif.observations set detail=jsonb_set(detail,''{membres}'',(detail->''membres'')-3) where tid=%L and ref=%L',m.tournoi,m.ref));
  if n<>base-1 then raise exception 'membre manquant : %',n; end if;
  n:=pg_temp.cas('membres absents',format('update bcr_actif.observations set detail=detail-''membres'' where tid=%L and ref=%L',m.tournoi,m.ref));
  if n<>base-1 then raise exception 'membres absents : %',n; end if;
  n:=pg_temp.cas('autre pointage',format('update bcr_actif.observations set detail=jsonb_set(detail,''{score}'',''[[21,1],[21,1]]'') where tid=%L and ref=%L',m.tournoi,m.ref));
  if n<>base-1 then raise exception 'autre pointage : %',n; end if;
  n:=pg_temp.cas('version identique',format('insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select tid,j,ref,''test-64'',detail,''doublon'' from bcr_actif.observations where tid=%L and ref=%L and etat=''intégré'' limit 1',m.tournoi,m.ref));
  if n<>base then raise exception 'version identique : %',n; end if;
  n:=pg_temp.cas('version bloquante',format('insert into bcr_actif.observations(tid,j,ref,version,detail,etat) select tid,j,ref,''test-64'',detail,''statut spécial'' from bcr_actif.observations where tid=%L and ref=%L and etat=''intégré'' limit 1',m.tournoi,m.ref));
  if n<>base-1 then raise exception 'version bloquante : %',n; end if;
  n:=pg_temp.cas('correction à vérifier',format('update bcr_actif.reception set tournoi=%L,ref=%L,etat=''à vérifier'' where id=%s',m.tournoi,m.ref,autre));
  if n<>base-1 then raise exception 'correction à vérifier : %',n; end if;

  -- Premier import : un match lot1 écarte les résultats collectés de sa journée, et n'est retenu qu'avec sa preuve.
  lot:=format('update bcr_actif.participations set rencontre=''lot1-640'' where tournoi=%1$L and jour=%2$L and rencontre=%3$L;
    insert into bcr_actif.scores_lot1 values(%1$L,%2$L,''lot1-640'',%4$L);',m2.tournoi,m2.jour,m2.rencontre,
    jsonb_build_object('state','ok','event',m2.discipline,'round','T64','ids',m2.joueurs,'g',m2.manches,'w',m2.vainqueur));
  n:=pg_temp.cas('lot1 sans preuve',lot);
  if n<>base-jour_n then raise exception 'lot1 sans preuve : % au lieu de %',n,base-jour_n; end if;
  n:=pg_temp.cas('lot1 avec preuve',lot||format('insert into bcr_stats.reviewed_rosters values(%L,%L,''lot1-640'',%L,''test 64'')',m2.tournoi,m2.jour,m2.joueurs));
  if n<>base-jour_n+1 then raise exception 'lot1 avec preuve : % au lieu de %',n,base-jour_n+1; end if;
  n:=pg_temp.cas('lot1, autre composition',lot||format('insert into bcr_stats.reviewed_rosters values(%L,%L,''lot1-640'',''["x"]'',''test 64'')',m2.tournoi,m2.jour));
  if n<>base-jour_n then raise exception 'lot1, autre composition : %',n; end if;
  if pg_temp.compare('retour aux données réelles')<>base then raise exception 'données non rétablies'; end if;
  perform set_config('t.n',base::text,true);
end $$;
select 'suite 64, 1 sur 2 réussie' result,current_setting('t.n') matchs_compares;
rollback;

-- Transaction 2 : classements identiques à ceux de l'ancienne fonction, aujourd'hui et la semaine précédente ; droits inchangés.
begin;
set local statement_timeout='55s';
do $$
declare def text:=pg_get_functiondef('bcr_stats.rankings_at_v1(date)'::regprocedure); d date; n int; ecarts int;
  n64 constant text:='where jour between (p_day-interval ''12 months'')::date and p_day offset 0) x offset 0) l';
  o64 constant text:='where jour between (p_day-interval ''12 months'')::date and p_day) x) l';
begin
  if has_function_privilege('anon','bcr_stats.rankings_at_v1(date)','execute')
    or has_function_privilege('authenticated','bcr_stats.rankings_at_v1(date)','execute')
    or has_table_privilege('anon','bcr_stats.eligible_v1','select')
    or has_table_privilege('authenticated','bcr_stats.eligible_v1','select') then raise exception 'droits'; end if;
  if not (select reloptions @> array['security_invoker=true'] from pg_class where oid='bcr_stats.eligible_v1'::regclass)
    then raise exception 'security_invoker perdu'; end if;
  if strpos(def,n64)=0 then raise exception 'migration 64 absente'; end if;
  execute replace(replace(def,n64,o64),'bcr_stats.rankings_at_v1','pg_temp.rankings_ancien');
  foreach d in array array[current_date,date_trunc('week',current_date::timestamp)::date-1] loop
    create temporary table a64 on commit drop as select * from pg_temp.rankings_ancien(d);
    create temporary table b64 on commit drop as select * from bcr_stats.rankings_at_v1(d);
    select count(*) into ecarts from ((table a64 except all table b64) union all (table b64 except all table a64)) x;
    select count(*) into n from b64;
    if ecarts<>0 or n=0 then raise exception 'classement du % : % écarts sur % lignes',d,ecarts,n; end if;
    drop table a64,b64;
  end loop;
end $$;
select 'suite 64, 2 sur 2 réussie' result;
rollback;
