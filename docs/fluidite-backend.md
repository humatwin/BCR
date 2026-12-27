# Fluidité du backend • 2026-12-21

Demande du propriétaire : améliorer la fluidité et l'expérience sans changer les fonctions ni le frontend. Aucune RPC, aucun contrat JSON, aucune table ni aucun droit ne change. Migration 49 ([SQL](../db/backend/49_fluidite.sql), [retrait](../db/rollback/49_fluidite.down.sql), [droits](../db/tests/49_fluidite.sql)), installée sur staging (`bcr_fluidite_v1`). Production inchangée.

## Méthode

Mesures sur staging : `pg_stat_statements` (requêtes de l'app et des tâches pg_cron), `cron.job_run_details`, conseils de performance Supabase, puis chronométrage à chaud des RPC de l'app (une chauffe, trois appels, empreinte MD5 de la réponse).

## Ce qui a été corrigé

| Problème | Cause | Correction | Avant → après |
| --- | --- | --- | --- |
| `bcr_actif.rapprocher()` (pg_cron, toutes les 5 min) | Chaque `NOT EXISTS` portait un `OR` de deux égalités : comparaison de chaque candidat à tous les autres (53 millions de paires) | Chaque `NOT EXISTS (A or B)` devient `NOT EXISTS (A) and NOT EXISTS (B)`, logiquement identique, joint par hachage | requête 23,6 s → 0,26 s ; tâche 19,5 s en moyenne (jusqu'à 33 s) → 3,3 s au premier passage réel |
| Classements BCR (`bcr_rankings_v1`), « Ma position », carte de partage | Fonctions SQL imbriquées avec `SET search_path` (`ranking_item` → `ranking_member` → `division_card` → `division_name`) : jamais intégrées, re-planifiées à chaque ligne | Passage en plpgsql (plans gardés pour la session), même requête, `#variable_conflict use_column` | page de 50 : simple 244 → 66 ms, double 341 → 102 ms, mixte Québec 342 → 107 ms |
| Classement national (`bcr_national_rankings_v1`) | Même cause (`national_item` → `national_players`) | Même correction | 31 → 25 ms |

Effet sur le direct : `rapprocher()` et la collecte en direct (`collecter_principaux`, chaque minute) partagent le verrou 63982571. Pendant les 20 à 30 s de `rapprocher()`, la lecture des matchs en cours était sautée. Ce n'est plus le cas.

## Preuve d'équivalence

Script de comparaison retiré du dépôt le 2026-12-27 (usage unique, dans l'historique Git) ; il reste une suite courte sur les droits. À l'installation : suite 49 en quatre transactions annulées sur l'état installé (le connecteur coupe à 60 s). Les anciennes versions sont recréées dans `pg_temp` et comparées aux nouvelles sur toutes les données réelles du staging :

- `ranking_item` identique sur les 5 880 lignes de classement (3 314 simple et Général, 2 566 paires) ;
- `division_card` et `ranking_member` identiques sur 1 307 couples joueur et discipline, plus joueur inconnu et valeurs nulles ; `division_name` sur tous les paliers et un palier inconnu ;
- `national_item` et `national_players` identiques sur les 2 005 lignes du classement national ;
- choix des identités : mêmes 1 102 lignes, aucune différence dans les deux sens ; cas limites (NULL, doublons, conflits croisés) identiques ;
- `rapprocher()` complet exécuté puis annulé : 420 ms, `{"profils": 0, "traites": 0, "en_attente": 66}`.

Retrait vérifié puis annulé : versions SQL et requête d'origine restaurées, droits inchangés, RPC fonctionnelle. Droits : aucune des sept fonctions n'est exécutable par `anon` ou `authenticated`, avant comme après.

## Pistes écartées ou laissées pour plus tard

- Conversion de toutes les fonctions SQL utilitaires (86) : essayée puis écartée. Seule la chaîne des classements y gagne ; les petites fonctions appelées directement (par exemple `source_status`) deviennent un peu plus lentes en plpgsql.
- Index sur `bcr_sync.tournaments(tid)` et sur `reception(recu)` : gain mesuré inférieur à 1 ms, non ajoutés.
- Fiche de tournoi (`bcr_event_v1`, 79 ms sur le plus gros tournoi) : 17 ms gagnables en forçant une jointure par hachage, écarté (indication au planificateur, gain faible).
- Index « inutilisés » signalés par Supabase : staging n'a presque pas de trafic, ne rien supprimer avant des mesures en production.
- Clés étrangères sans index (31, surtout `decided_by` des décisions administrateur) : sans effet sur les lectures de l'app.
- Premier appel d'une connexion (« à froid ») : 40 ms à 1 s selon la RPC (chargement du dictionnaire `unaccent`, plans). Dépend de la réutilisation des connexions par Supabase, pas du code.
- Production : `rapprocher()` y a la même requête lente. À corriger seulement avec une autorisation distincte du propriétaire.
