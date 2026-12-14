-- Keep the existing structural score policy. Reject malformed JSON without aborting other matches.
create function bcr_actif.score_ok(g jsonb, winner text) returns boolean
language plpgsql immutable strict parallel safe set search_path=pg_catalog as $$
declare game jsonb; a int:=0; b int:=0; x int; y int;
begin
 if jsonb_typeof(g)<>'array' or jsonb_array_length(g) not in (2,3) then return false; end if;
 for game in select value from jsonb_array_elements(g) loop
   if a=2 or b=2 or jsonb_typeof(game)<>'array' or jsonb_array_length(game)<>2
      or not (game->>0 ~ '^[0-9]{1,2}$' and game->>1 ~ '^[0-9]{1,2}$')
      or game->>0 is null or game->>1 is null then return false; end if;
   x:=(game->>0)::int; y:=(game->>1)::int;
   if x=y or greatest(x,y) not between 15 and 30 then return false; end if;
   if x>y then a:=a+1; else b:=b+1; end if;
 end loop;
 return (winner='A' and a=2) or (winner='B' and b=2);
end $$;
revoke all on function bcr_actif.score_ok(jsonb,text) from public,anon,authenticated;

-- Correlate each source with its 2 or 4 seats using the existing primary key.
create or replace view bcr_actif.matchs_lies with (security_invoker=true) as
with sources as (
 select tournoi,jour,rencontre,fiche->>'event' discipline,fiche->>'round' tour,
        fiche->'ids' joueurs,fiche->'g' manches,fiche->>'w' vainqueur,'historique'::text origine
 from bcr_actif.scores_lot1 where fiche->>'state'='ok'
 union all
 select tournoi,jour,'off-'||ref,discipline,null,joueurs,manches,vainqueur,'collecte'
 from bcr_actif.resultats
)
select s.* from sources s
cross join lateral (
 select jsonb_agg(id_bcr order by cote,place) ids,
        array_agg(cote||place order by cote,place) seats,
        bool_and(nature='résultat') complete
 from bcr_actif.participations p
 where (p.tournoi,p.jour,p.rencontre)=(s.tournoi,s.jour,s.rencontre)
) a
where a.complete and a.ids=s.joueurs
 and a.seats in (array['A1','B1'],array['A1','A2','B1','B2'])
 and bcr_actif.score_ok(s.manches,s.vainqueur);

create index resultats_match_key on bcr_actif.resultats(tournoi,jour,('off-'||ref));
create or replace view bcr_actif.matchs_joueurs with (security_invoker=true) as
select p.id_bcr,m.tournoi,m.jour,m.rencontre,m.discipline,m.tour,p.cote,p.place,
       m.vainqueur=p.cote victoire,m.manches,m.joueurs,m.origine
from bcr_actif.participations p
-- Keep the profile filter on the indexed participation side before validation.
cross join lateral (
 select * from bcr_actif.matchs_lies l
 where (l.tournoi,l.jour,l.rencontre)=(p.tournoi,p.jour,p.rencontre)
 offset 0
) m
where p.nature='résultat';
