-- Droits des fonctions réécrites par 49. Lecture seule, sur n'importe quelle base à jour.
-- La comparaison ligne à ligne avec les versions d'avant 49 a servi une fois, à l'installation : résultats
-- dans docs/fluidite-backend.md, script dans l'historique Git.
do $$ declare f regprocedure; begin
  foreach f in array array['bcr_app.ranking_item(bcr_stats.rankings_v1)','bcr_app.ranking_member(text,text)',
    'bcr_app.division_card(text,text)','bcr_app.division_name(text,integer)',
    'bcr_app.national_item(bcr_sync."national")','bcr_app.national_players(bcr_sync."national")',
    'bcr_actif.rapprocher()']::regprocedure[] loop
    if has_function_privilege('anon',f,'execute') or has_function_privilege('authenticated',f,'execute')
      then raise exception '% : droits trop larges',f; end if;
  end loop;
end $$;
select 'OK' as resultat;
