# Database map • PostgreSQL 17 on Supabase

## Migration ledger

Production already contains these objects. This is a record, not an instruction to deploy.

1. `docs/data/` describes the isolated bcr_sherbrooke pilot. PostgreSQL replay passed 15 SQL assertions twice. Keep it separate.
2. `db/collecteurs.sql` creates bcr_sync, http, pg_cron, unaccent and pg_trgm. `db/planification.sql` adds search and original jobs. Its daily Canada schedule is superseded. `admin/console.sql` adds pairing and RPC.
3. `db/snapshot-20261214/` archives bcr_actif. 01_tables and 02_routines come from the deployed catalog, ordered and wrapped with private grants. 8 functions, 5 views and 1 trigger. On an isolated restore load baseline dependencies first, omit scheduling statements, then tables and routines. The seed-reference file reconstructs the initial import, not subsequent changes. Prefer a protected current backup including owners, grants, sequences, data, device registrations and identity overrides. No production restore tested.
4. Original seed loaded private lot.csv and then scores.csv separately. Confirm encoding, counts and IDs before accepting either. 03_jobs records final schedules and replaces the initial calendar timing. Never enable jobs in a rehearsal.

## bcr_sync

- runs.id is a batch. current_versions picks the latest usable version per source. published creates a batch, unchanged refers back, rejected preserves the prior version. Check stale feeds as well as cron. stage contains initial diagnostics.
- tournaments(batch,tid) and abc(batch,member_no,class_label) feed current_tournaments, current_abc and review_abc. Negative ratings, incomplete class and missing name require review. Preserve date 9999-01-01 as an unknown end. Keep raw values.
- refresh_feed('ca' or 'qc') uses canada, next_page, cells, clean and norm. search supports names and events. Calendar pagination caps at 10 × 100. ABC changes season September 1 local time. Empty, duplicate, mismatched or severely truncated batches are rejected.
- console_devices stores expiring SHA-256 fingerprints. public.bcr_console(text) is a security-definer read RPC with restricted search path and device validation. Anonymous execute is limited to the RPC. Keep raw tables private.

## bcr_actif

| Object | Responsibility |
| --- | --- |
| lot → registre | Imported profile JSON and activity arrays. id_bcr text PK and cle_interne unique. |
| participations | FK to registre. PK (tournoi,jour,rencontre,cote,place), unique player per match. Side A then B, position within side. |
| au(date), joueurs_actifs, actualiser(), bilan | Rolling activity, current view and one daily summary per Montréal date. |
| frequences, suivi, journees | Targets, calendar phase with observed count, queue keyed by tournament UUID and date. |
| exemple, lire_matchs(text) | Diagnostic HTML and parser of group, draw, round, venue, names, member IDs, games, winner and exceptions. |
| collecter(), publier(uuid,date,text) | Fetch one due day, reject partial pages, parse, version and route eligible matches. |
| observations | PK (tid,j,ref,version). ref hashes date, event, round and sorted members, with names as fallback. version hashes details. Counts include revisions. |
| candidats, nom_cle(text), rapprocher() | Expand pending identities, normalize and resolve eligible recent matches. |
| reception → traitement → integrer() | BEFORE INSERT trigger checks dates, teams, duplicates, overlap, corrections, scores and identities. Inspect etat and motif even on SQL success. |
| resultats | PK (tournoi,ref), unique deferred FK to reception.id. A successful insert also creates off-{ref} participation rows. |
| scores_lot1 | Historical staging keyed by tournament, day and lot1-{source line}. fiche stores event, round, w, g, ids and state. Line numbers are specific to this frozen batch. |
| matchs_lies → matchs_joueurs | Union accepted historic and incoming sources, require matching ordered IDs and points. Expand to side, place and victory per person. Game arrays remain in A/B order. Staging uses indexed lookups. See STATE.md. |

## Operational checks

All five jobs use UTC. bcr-ca-calendar at 04:10, 10:10, 16:10 and 22:10. bcr-qc-abc at 10:25. bcr-actifs-bilan at 10:40. bcr-matchs-ca every minute. bcr-identites every five minutes. The last two serialize on advisory lock 63982571.

One shared queue item per tick. Eligible calendar spans 0–7 days apart, date window today minus seven days through tomorrow. Ignore cancelled labels. Same-day pages due again after 55 s during 07:00–23:00 Toronto time, otherwise 2 h. Future 1 h, yesterday 12 h, older 10 days (ages out). Retry delay starts at 30 min and doubles. Five failures stop selection. HTTP 401/403/429 pauses the source for 24 h. Reject empty pages or drops over 30%. Check date, UUID and page hash.

Read-only diagnostics, run separately. The last one timed out in production with default planning. Inspect EXPLAIN in staging first.

```sql
select src,state,n,at_utc,reason from bcr_sync.runs order by id desc limit 8;
select etat,count(*) from bcr_actif.journees group by 1;
select etat,count(*) from bcr_actif.observations group by 1;
select jobname,schedule,active from cron.job where jobname like 'bcr-%';
begin read only;
set local statement_timeout='8s';
select origine,count(*) places,count(distinct id_bcr) profils,
 count(distinct (tournoi,jour,rencontre)) matchs,
 count(*) filter(where victoire) wins,count(*) filter(where not victoire) losses
from bcr_actif.matchs_joueurs group by 1;
commit;
```


## Interface boundary

See [player RPC contracts](docs/backend-interface.md) for the authenticated staging interface. Private schemas remain inaccessible to clients. The paired-device admin RPC is separate.


## Staging rehearsal record

On 2026-12-14, staging received the baseline dependencies with `pg_cron` omitted and snapshot files `01_tables.sql` and `02_routines.sql`. `03_jobs.sql` was not applied; no data was imported. Structural check found 14 BCR tables, 9 views, 14 routines, and the expected reception trigger. Staging performance measurements use temporary synthetic fixtures. The production aggregate and profile latency evidence is in STATE.md; production was queried read-only.

## Backend migrations on dev/backend

Apply db/backend numbered SQL once in order after the staging baseline. Run db/tests scripts separately on empty, unscheduled staging only. Each begins a transaction and rolls back. 01 uses the unique player key, ordered seat primary key and an expression index for off- references. It excludes mixed participation types, broken seat numbering and malformed scores. The 15–30 guard is structural. No global planner changes.

02_statistics.sql creates private bcr_stats.eligible_v1, seats_v1, snapshot_v1 and summary_v1. refresh_v1() atomically replaces player rows using the source snapshot. Use the owner only. No network or scheduled work. The snapshot reflects the last successful refresh. Rebuild after adjudication. reviewed_rosters is a private record of independent roster verification with a required evidence reference and frozen ordered IDs. Never populate from names alone.

03_glicko2.sql makes SELECT bcr_stats.refresh_v1() the sole owner entry point for a full seat and rating rebuild. Use a dedicated transaction after evidence review. It serializes on advisory lock 63982572. Readers see the previous committed snapshot until successful commit. Never call the intermediate refresh_seats_v1() alone. The historical projection lives in ratings_v1 keyed by player, pool and Monday. A change of algorithm requires a new version.

04_player_api.sql adds ordered roster, scores, side and position to the atomic seat snapshot, plus the three authenticated public read functions. Each uses a fixed search path and a narrowly scoped response. 05_score_formats.sql extends eligibility to games to 15. Refresh the analytics snapshot after applying all migrations to a populated environment. Staging is empty. No schedule is installed. The RPCs in 04 require Supabase's authenticated role and public schema exposure via PostgREST.

## Schéma central 06

Voir [tables, vues, tests et retour arrière](docs/etape-01-schema-central.md). Les migrations montantes restent dans db/backend. Le script de retrait de 06 se trouve uniquement dans db/rollback. Les permissions du nouveau schéma bcr_app sont fermées aux clients. Les schémas bcr_actif, bcr_sync et bcr_stats restent les sources sportives existantes.

## Authentification 07

[Migration](db/backend/07_auth.sql), [retrait protégé](db/rollback/07_auth.down.sql), [suite transactionnelle](db/tests/07_auth.sql), [contrat des sept RPC](docs/etape-02-auth.md). Staging exclusivement. Les deux tables privées account_settings et auth_limits ont la RLS et aucun droit client. La première garde la langue, la catégorie de majorité déclarée, le dernier mode et un blocage éventuel. La seconde limite les écritures par compte. Index unique partiel sur le rôle admin au lancement et index sur la dernière version publiée du contrat.

Les RPC v1 s'appuient sur auth.users, auth.sessions et les liens privés de 06. Les schémas privés ne doivent jamais être exposés dans PostgREST. Aucune modification d'auth.users, des déclencheurs existants, des lectures sportives ou de l'ingestion. La migration n'installe ni service de courriel ni authentification fédérale.

## Stockage 08

[Installation](db/backend/08_storage.sql), [retrait](db/rollback/08_storage.down.sql), [suite transactionnelle](db/tests/08_storage.sql), [guide](docs/etape-03-stockage.md). Les conteneurs privés bcr-originals et bcr-previews précèdent la migration. bcr_app.media_files complète media et media_players avec la destination, la réservation et les états pending, uploaded, ready ou deleting. Une proposition de profil ne vaut pas autorisation de publication. storage_limits contient la configuration et media_requests les compteurs bornés par compte.

La politique bcr_insert_original contrôle la clé, la session et la réservation. Aucune autre politique client sur Storage. Les RPC upload, confirm, access et delete sont réservées au rôle authenticated. Les RPC ready, cleanup et purge sont réservées au service. Contrôler les droits avant tout ajout de politique permissive. Le service retire les deux fichiers via Storage avant la purge des références en base. Pas de suppression SQL directe des objets.

## Mesures d'utilisation 09

[Migration](db/backend/09_usage.sql), [retrait](db/rollback/09_usage.down.sql), [suite transactionnelle](db/tests/09_usage.sql), [contrat et exemples](docs/etape-04-analytique.md).

Deux tables privées sous RLS. activity_days regroupe les signaux par jour de Montréal, type d'acteur et pseudonyme. usage_totals regroupe les volumes, catégories, cohortes et performances. Les compteurs par profil sont temporaires. Les autres agrégats restent disponibles après le nettoyage. Un index sur users.created_at sert aux fenêtres d'inscription. Aucun déclencheur sur les tables métier antérieures.

Le suivi des usages est accessible à anon et authenticated. La mesure technique et la maintenance exigent le rôle serveur. Les trois rapports vérifient la session et le rôle administrateur. bcr_usage_cleanup_v1 retire par lots les détails âgés d'au moins 90 jours et les profils périmés. Aucune planification sur staging.

## Profils 10

[Migration](db/backend/10_profiles.sql), [retrait protégé](db/rollback/10_profiles.down.sql), [tests](db/tests/10_profiles.sql) et [contrats](docs/etape-05-profils.md). Les fiches conservent les clés du registre. Les tables profile_details, profile_reviews et profile_limits sont privées sous RLS. Les vues directory et current_links servent la projection sportive et les liens dont le courriel correspond encore. Les contrôles de visibilité explicites ont priorité. La vue players de 06 et les règles antérieures de suivi restent distinctes.

player_claims accepte linked et withdrawn sans preuve. approved et revoked exigent toujours une vérification pour le bon bénéficiaire. Index uniques partiels sur compte, profil, empreinte d'adresse et numéro. Le serveur verrouille la fiche et vérifie l'ancien titulaire avant transfert. Couverture ajoutée au contrat de 08. Les scripts 10 remplacent les fonctions concernées de 07 à 09 en conservant leurs signatures. Ne jamais rejouer les migrations antérieures au-dessus de 10.

## Photos 11

[Migration](db/backend/11_media_attribution.sql), [retrait protégé](db/rollback/11_media_attribution.down.sql), [tests](db/tests/11_media_attribution.sql) et [contrats](docs/etape-06-photos.md). Installée sur staging le 2026-12-15. media_files reçoit publish_requested_at (intention) et suspended_at (décision administrative). published_at n'est rempli qu'avec une variante prête. Trois tables privées sous RLS : media_hashes (empreinte SHA-256 unique par auteur), media_tag_blocks (noms retirés, réattribution interdite) et media_attribution_log (trace des attributions et décisions). Toutes suivent la suppression de la photo. bcr_app.events est complété à la demande depuis bcr_sync.tournaments. Une place de rencontre est vérifiée dans bcr_stats.seats_v1 et bcr_actif.participations. Index seats_match sur bcr_stats.seats_v1(tournoi,jour,rencontre). bcr_media_upload_v1 reçoit un cinquième paramètre facultatif p_sha256, l'ancienne signature est remplacée. bcr_media_ready_v1 rend visible une publication déjà demandée.

## Traitement des photos 12

[Migration](db/backend/12_media_processing.sql), [retrait protégé](db/rollback/12_media_processing.down.sql), [tests](db/tests/12_media_processing.sql) et [contrats](docs/etape-07-traitement.md). Installée sur staging le 2026-12-15, comme 11 le même jour. Table privée photographer_credits (nom du badge, un par compte) sous RLS. media_files reçoit process_attempts (0 à 5), process_after (bail ou attente), process_error (dernier échec passager), reject_code et credit_name (nom utilisé pour le badge). Nouvel état rejected, réservé à une ligne dont reject_code est renseigné. Index partiel media_processing pour la file. Les variantes vivent dans bcr-previews sous `<id>/watermarked` et `<id>/thumb` pour les photos de photographe, `<id>/avatar` ou `<id>/cover` sinon. bcr_media_access_v1 reçoit p_size et remplace la signature à deux paramètres. ready, cleanup et purge tiennent compte de la vignette. claim, fail et reject sont réservées au rôle serveur.

## Vue invité des photos 13

[Migration](db/backend/13_media_public.sql), [retrait](db/rollback/13_media_public.down.sql), [tests](db/tests/13_media_public.sql) et [contrats](docs/etape-07-traitement.md). Installée sur staging le 2026-12-15. Aucune table ni colonne. Nouvelle fonction public.bcr_media_public_v1(p_media, p_size) ouverte à anon et authenticated : chemin de la vignette ou de la grande version d'une photo prête et publiée, jamais l'original ni le téléchargement. bcr_media_upload_v1 n'exige plus de nom de crédit. photographer_credits et media_files.credit_name restent en place, inutilisés par le rendu. Le retrait est toujours possible.

## Matchs officiels 14

[Migration](db/backend/14_official_matches.sql), [retrait protégé](db/rollback/14_official_matches.down.sql), [tests](db/tests/14_official_matches.sql) et [contrats](docs/etape-08-matchs.md). Installée sur staging le 2026-12-15. Tables privées discipline_labels (classement manuel d'un libellé, prioritaire) et match_reports (signalements, index unique partiel sur un dossier ouvert par match et par fiche, index de file et par compte). Fonctions privées discipline_rule (règle immuable) et discipline_v1 (classement effectif, contrôle du nombre de joueurs par côté). bcr_matches_v1, bcr_event_matches_v1 et bcr_profile_timeline_v1 sont remplacées à signature constante avec des champs ajoutés. bcr_matches_v1, bcr_event_matches_v1 et bcr_find_events_v1 deviennent exécutables par anon. Aucune écriture dans bcr_actif ni bcr_stats. Le retrait refuse des données présentes et restaure les contrats antérieurs.

## Fiabilité 15

[Migration](db/backend/15_reliability.sql), [retrait protégé](db/rollback/15_reliability.down.sql), [tests](db/tests/15_reliability.sql) et [contrats](docs/etape-09-fiabilite.md). Installée sur staging le 2026-12-15 (`bcr_reliability_v1` et deux correctifs). Tables privées claim_failures (échecs d'association par compte, index par compte et par fiche, purge à 30 jours) et account_suspensions (historique). Fonctions privées source_status, match_source, day_items, day_collection, report_source, claim_locked_until et claim_denied, en lecture seule sur bcr_actif et bcr_stats. Nouvelles RPC bcr_event_status_v1 et bcr_event_day_v1 (anon), bcr_admin_claim_alerts_v1, bcr_admin_account_suspend_v1, bcr_admin_account_suspensions_v1 et bcr_account_suspension_v1. bcr_match_v1, bcr_my_match_reports_v1, bcr_admin_match_reports_v1 et bcr_claim_profile_v1 remplacées à signature constante. Exécution de public.rls_auto_enable() retirée à public, anon et authenticated. Le retrait refuse des données présentes et restaure les contrats de 10 et 14.


## Cote v2 16

[Migration](db/backend/16_ratings_v2.sql), [retrait protégé](db/rollback/16_ratings_v2.down.sql), [tests](db/tests/16_ratings_v2.sql) et [contrats](docs/etape-10-cotes.md). Installée sur staging le 2026-12-15 (`bcr_ratings_v2` et correctif `bcr_ratings_v2_path_fix`). Table bcr_stats.ratings_v2 (clé joueur, discipline singles/doubles/mixed, lundi) et table privée bcr_app.rating_events (décision de l'administrateur par tournoi) sous RLS. bcr_stats.refresh_v1() reste le seul point d'entrée : l'ancienne fonction devient refresh_core_v1() (places et v1), suivie de refresh_ratings_v2() dans la même transaction et sous le même verrou. Fonctions privées rating_body_rule, rating_event_v2, rated_seats_v2 et provisional_v2. Vues rating_history et ratings basculées sur la v2 avec une colonne provisional. bcr_profile_timeline_v1 remplacée à signature constante. Nouvelles RPC bcr_ratings_v2, bcr_admin_rating_events_v1 et bcr_admin_set_rating_event_v1 (authenticated). Le retrait refuse des décisions présentes et restaure l'actualisation, les vues et la chronologie de 14.

### 67 et 68 (staging seulement)

[67](db/backend/67_provincial_events.sql) : `rating_body_rule` reconnaît les fédérations provinciales, organisme `provincial` accepté dans rating_events. [68](db/backend/68_draw_starts.sql) : tables privées bcr_stats.rating_levels_v2 (niveau connu par joueur et discipline) et rating_calibration_v2 (une ligne, lundi de la dernière calibration), fonction privée rate_weeks_v2 et nouveau corps de refresh_ratings_v2. ratings_v2 garde sa structure. Voir [étape 10](docs/etape-10-cotes.md).

### 69, divisions par saison (staging seulement)

[69](db/backend/69_season_divisions.sql) : tables privées bcr_stats.division_shares (part des cotes sous chaque palier) et division_seasons (seuils enregistrés par saison), fonctions privées division_season_v1, division_mins_v1 et fix_division_seasons_v1, nouveaux corps de refresh_divisions_v1 et bcr_app.division_card. Version active divisions-v2 ; division_tiers porte les seuils de la saison en cours. Contrats publics inchangés. Voir [divisions](docs/divisions.md).

### 70 à 73, archive compacte des matchs (staging seulement)

[70](db/backend/70_match_archive.sql), [71](db/backend/71_archive_reader.sql), [72](db/backend/72_archive_draws.sql) : schéma privé bcr_archive, fermé à tous les rôles clients. Tables people, days, presence, tournaments et queue. Fonctions store_day (range et relit une journée), day_matches, matches_of, profile_matches, duel (simple, double et mixte), plan, apply, step (lecture lente du site), read_draw et close_draws (matchs publiés seulement dans les tableaux). [73](db/backend/73_archive_api.sql) : RPC publiques bcr_history_v1 et bcr_head_to_head_v2 (anon, authenticated). Aucune table ni fonction existante modifiée. Voir [archive](docs/archive-matchs.md).

### 74, actualisation allégée (staging seulement)

[74](db/backend/74_light_refresh.sql), [retrait](db/rollback/74_light_refresh.down.sql), [tests](db/tests/74_light_refresh.sql), [comparaison avec l'ancienne actualisation](db/replay/comparer_74.sh). Requiert 68 et 69. L'actualisation n'écrit plus que les lignes différentes (`bcr_stats.sync_rows_v1`), et les cotes repartent de la première semaine modifiée (empreinte par semaine dans `rating_weeks_v2`). Mêmes résultats que 68 dans 18 comparaisons sur 2 700 matchs fictifs. L'ancienne cote v1, lue par aucun écran, se refait la nuit (tâche `cotes-v1`, `refresh_ratings_v1`). Les classements joignent les paires en deux étapes et lisent chaque place une seule fois pour les âges (20 s à 4 s sur le staging, mêmes 18 687 lignes). La tâche des statistiques a dix minutes au lieu de deux, pour la calibration du lundi. Après un changement de formule : `truncate bcr_stats.rating_weeks_v2`, puis `refresh_v1()`.

### 75 et 76, archive dans la cote et vieux tournois compactés (staging seulement)

[75](db/backend/75_archive_seats.sql) : `refresh_seats_v1` ajoute les places des matchs que seule l'archive porte (tournois reconnus depuis le 2025-09-01), table `bcr_archive.seated`. [76](db/backend/76_compact_results.sql) : `bcr_archive.compact` vide `observations`, `reception`, `resultats` et `participations` des tournois finis depuis 60 jours et identiques dans l'archive, table `bcr_archive.compacted`, trois tâches. Guide, règles et essais : [docs/archive-matchs.md](docs/archive-matchs.md).

**Base locale** : [db/replay](db/replay/README.md) rejoue tout le schéma en trois secondes sur un PostgreSQL jetable.

## Classements 17

[Migration](db/backend/17_rankings.sql), [retrait protégé](db/rollback/17_rankings.down.sql), [tests](db/tests/17_rankings.sql) et [contrats](docs/etape-11-classements.md). Installée sur staging le 2026-12-15 (`bcr_rankings_v1`, correctifs `bcr_rankings_v1_gender_fix` et `bcr_rankings_v1_province_only`). Table privée bcr_app.ranking_genders (décision de l'administrateur par fiche : men, women, none). Tables bcr_stats.ranking_players_v1 (indices de sexe et province par fiche cotée), rankings_v1 (rang unique par liste, portée canada ou province, zone et catégorie d'âge, rang précédent, index par joueur) et rankings_state_v1 (jour de référence et de comparaison), toutes sous RLS sans droit client. Fonctions privées ranking_board_v1, ranking_active_v1, refresh_ranking_players_v1, rankings_at_v1 et refresh_rankings_v1. bcr_stats.refresh_v1() remplacée : refresh_core_v1, refresh_ratings_v2 puis refresh_rankings_v1 dans la même transaction. RPC publiques bcr_rankings_v1, bcr_ranking_filters_v1 et bcr_ranking_position_v1 (anon, authenticated), RPC bcr_admin_ranking_genders_v1 et bcr_admin_set_ranking_gender_v1 (authenticated, administrateur). Aucune écriture dans bcr_actif ni bcr_sync. Le retrait refuse des décisions présentes et restaure l'actualisation de 16. Correctif `bcr_rankings_v1_overall` : listes `OM` et `OW` (Général BCR) dans rankings_v1.

## Classement national 18

[Migration](db/backend/18_national_ranking.sql), [retrait protégé](db/rollback/18_national_ranking.down.sql), [tests](db/tests/18_national_ranking.sql) et [contrats](docs/etape-11-classements.md). Installée sur staging le 2026-12-15 (`bcr_national_ranking_v1`). bcr_sync.runs accepte la source `bc`. Table bcr_sync.national (une ligne par entrée publiée : lot, édition, semaine, liste, position, rang, rang précédent, noms, numéros de membre, points, tournois, clubs) sous RLS sans droit client. Fonctions privées national_rows (lecture d'une page), national_get (seul accès réseau, extension http) et refresh_national (lecture complète, verrou consultatif, états published, unchanged ou rejected comme les autres collecteurs). Fonctions privées bcr_app.national_current, national_players, national_item et national_positions. RPC publique bcr_national_rankings_v1 (anon, authenticated) ; bcr_ranking_position_v1 remplacée à signature constante avec le champ `national`. Aucun cron. Le retrait refuse des lectures présentes et restaure 17.

## Reprise de l'historique tournamentsoftware (non numérotée)

[db/historique.sql](db/historique.sql) : source `ts` dans `bcr_sync.runs`, file privée `bcr_sync.history_queue`, fonctions privées `history_start`, `history_step`, `history_apply`, `history_report`, `history_purge`, `bcr_actif.rapprocher_historique`. Redéfinit `bcr_app.rating_body_rule` (16). Voir [docs/historique-ts.md](docs/historique-ts.md).

## Shorts 19

[Migration](db/backend/19_video_clips.sql), [retrait protégé](db/rollback/19_video_clips.down.sql), [tests](db/tests/19_video_clips.sql) et [contrats](docs/etape-12-video.md). Installée sur staging le 2026-12-16 (`bcr_video_clips_v1`). Conteneur privé `bcr-clips` (`video/mp4`, `image/webp`, 50 Mio), sans politique client. Tables privées sous RLS : `bcr_app.video_limits` (une ligne de réglages : 5–60 s, 4 h d'enregistrement au plus, effacement des sources sous 72 h, 40 extraits en staging, poids maximaux, liens de 60 s), `bcr_app.video_recordings` (tournoi, jour et rencontre facultatifs, terrain, format, durée déclarée, origine, échéance, fermeture, effacement ; la source elle-même n'est jamais en base ni dans Storage) et `bcr_app.video_clips` (plage en millisecondes, unique par enregistrement, état `queued`/`ready`/`rejected`/`deleting`, tentatives et bail, raison d'échec ou de refus, poids attestés). Chemins `<clip_id>/clip.mp4` et `<clip_id>/poster.webp`. Retrait refusé dès qu'un enregistrement, un extrait ou un fichier existe ; il retire le conteneur vide avec `storage.allow_delete_query` limité à sa transaction.

## Moments forts 20

[Migration](db/backend/20_highlights.sql), [retrait protégé](db/rollback/20_highlights.down.sql), [tests](db/tests/20_highlights.sql) et [contrats](docs/etape-13-moments-forts.md). Installée sur staging le 2026-12-16 (`bcr_highlights_v1`). Tables privées sous RLS, sans droit client : `bcr_app.highlights` (clé = `clip_id` de `video_clips`, suppression en cascade ; tournoi, jour et rencontre facultatifs, type, légende, origine `admin`/`system`, confiance, état `candidate`/`approved`/`discarded`, dates de décision, d'approbation et de suspension), `bcr_app.highlight_players` (1 à 4 fiches, côté, position, source `match`/`admin`), `bcr_app.highlight_tag_blocks` (retraits définitifs par le titulaire ou l'administrateur) et `bcr_app.highlight_log` (trace). Fonctions privées highlight_kind, highlight_consented (porte du consentement, `false` jusqu'à l'étape 17), highlight_visible, highlight_error, highlight_caption, log_highlight, highlight_auto_players et highlight_card. RPC publiques bcr_highlights_v1, bcr_highlight_v1 et bcr_highlight_access_v1 (anon, authenticated) ; bcr_highlight_submit_v1 (authenticated administrateur, service_role) ; bcr_admin_highlights_v1, bcr_admin_highlight_review_v1, bcr_admin_highlight_edit_v1 et bcr_highlight_untag_v1 (authenticated). Retrait refusé dès qu'un moment fort ou une trace existe.

## Divisions et jalons 22

[Migration](db/backend/22_divisions.sql), [retrait protégé](db/rollback/22_divisions.down.sql), [tests](db/tests/22_divisions.sql) et [contrats](docs/divisions.md). La 21 est réservée aux notifications (étape 14). Tables bcr_stats sous RLS sans droit client : `division_versions` (version, matchs minimum, tampon de descente, une seule active), `division_tiers` (palier, seuil, noms fr/en : renommer = modifier une ligne), `divisions_v1` (palier de chaque semaine jouée dès le 15e match, reconstruit à chaque actualisation) et `milestones_v1` (jalons, clé primaire joueur, discipline, type, version, semaine). Fonctions privées division_step_v1 (règle pure avec tampon), board_pool_v1 et refresh_divisions_v1 ; bcr_stats.refresh_v1() remplacée : refresh_core_v1, refresh_ratings_v2, refresh_rankings_v1 puis refresh_divisions_v1, sous le même verrou. Jalons tirés de la cote recalculés à chaque actualisation ; jalons de rang notés à partir de l'installation et jamais retirés. bcr_app.ranking_item, bcr_profile_v1 et bcr_ranking_position_v1 remplacées à signature constante (champ `division`, `matches_to_division`). Nouvelles RPC publiques bcr_divisions_v1 et bcr_player_milestones_v1 (anon, authenticated). Le retrait est refusé dès qu'un jalon de rang existe.

## Notifications 21

[Migration](db/backend/21_notifications.sql), [retrait protégé](db/rollback/21_notifications.down.sql), [tests](db/tests/21_notifications.sql) et [contrats](docs/etape-14-notifications.md). Installée sur staging le 2026-12-16 (`bcr_notifications_v1`). Tables privées sous RLS, sans droit client : `bcr_app.notification_limits` (ligne unique : fenêtre de regroupement des photos, heures de silence, essais, conservation, appareils, débit), `bcr_app.notification_prefs` (push et courriel par catégorie), `bcr_app.notification_settings` (langue, courriel, jeton de désabonnement), `bcr_app.notification_devices` (jeton APNs en clé, environnement, raison de retrait), `bcr_app.notifications` (boîte : catégorie, contenu ≤ 4 000 octets, fin de regroupement, lecture), `bcr_app.notification_keys` (dédoublonnage), `bcr_app.notification_deliveries` (file : canal, état `queued`/`sending`/`sent`/`failed`/`skipped`, essais, échéance), `bcr_app.notification_rating_marks` (dernière cote notifiée) et `bcr_app.notification_requests` (limites de débit). Sept déclencheurs sur media_files, media_players, highlights, highlight_players, video_clips, match_reports et profile_reviews. Fonctions privées notify, notify_photo, notify_highlight, notification_queue, notify_quiet_after, notification_text et leurs aides. RPC publiques bcr_notification_device_v1, bcr_notification_settings_v1, bcr_notification_settings_set_v1, bcr_notifications_v1, bcr_notifications_read_v1 et bcr_admin_notifications_v1 (authenticated) ; bcr_notification_unsubscribe_v1 (anon, authenticated) ; bcr_notify_claim_v1, bcr_notify_result_v1 et bcr_notifications_cleanup_v1 (service_role) ; bcr_notify_ratings_v1 (authenticated administrateur, service_role). Retrait refusé dès qu'une notification, un appareil ou un réglage existe.

## Favoris 23

[Migration](db/backend/23_favorites.sql), [retrait protégé](db/rollback/23_favorites.down.sql), [tests](db/tests/23_favorites.sql) et [contrats](docs/etape-15-favoris.md). Installée sur staging le 2026-12-16 (`bcr_favorites_v1`). Réutilise `bcr_app.favorites` (étape 1, clé compte et fiche). `bcr_app.can_follow` remplacée à signature constante : répertoire public (`bcr_app.directory`) ou tutelle vérifiée ; le déclencheur `follow_visible` et la vue `visible_favorites` la reprennent. Table privée `bcr_app.favorite_requests` sous RLS, sans droit client (débit de 60 écritures par minute). Fonctions privées favorite_limit (500), favorite_rate, favorite_error, favorite_account, profile_avatar, my_profiles et my_favorites. RPC bcr_favorite_set_v1, bcr_favorites_v1 et bcr_favorite_state_v1 (authenticated) ; bcr_find_events_v2 et bcr_profile_card_v1 (anon, authenticated). Tournois prioritaires lus dans `bcr_actif.participations` par l'index `activite_bcr` (45 derniers jours), fenêtre de 14 jours sur la fin du tournoi. Retrait refusé dès qu'un favori existe ; il restaure la règle de 06.

## Fiche de tournoi et tableaux 37

[Migration](db/backend/37_event_draws.sql), [retrait](db/rollback/37_event_draws.down.sql), [tests](db/tests/37_event_draws.sql) et [contrat](docs/tournois-tableaux.md). Installée sur staging le 2026-12-20 (`bcr_event_draws_v1`). Aucune table. Fonctions privées `bcr_app.event_page_error`, `bcr_app.round_info` (ordre et libellés des tours tournamentsoftware), `bcr_app.event_draw_matches` (rencontres validées d'un tournoi avec tableau, tour, manches et joueurs, en une requête ensembliste sur `seats_v1`, `observations` et `directory`) et `bcr_app.event_info` (calendrier et liens). RPC `bcr_event_v1` et `bcr_event_draw_v1` ouvertes aux invités.

## Classements par paires 42

[Migration](db/backend/42_pair_rankings.sql), [retrait](db/rollback/42_pair_rankings.down.sql), [tests](db/tests/42_pair_rankings.sql) et [contrat](docs/classements-paires.md). Installée sur staging le 2026-12-20 (`bcr_pair_rankings_v1`), après 22. Table bcr_stats.ranking_pairs_v1 (discipline, joueur, partenaire, semaine, matchs ensemble ; player < partner) sous RLS sans droit client. bcr_stats.rankings_v1 : colonne `partner` (renseignée pour MD, WD, XD seulement), clé unique (liste, portée, zone, âge, joueur, partenaire), index partiel par partenaire, `matches` ≥ 15 pour un joueur seul. Fonctions privées refresh_ranking_pairs_v1, refresh_partner_milestones_v1 et bcr_app.ranking_member ; rankings_at_v1 recréée avec `partner` ; refresh_rankings_v1 et refresh_v1 remplacées. RPC bcr_rankings_v1, bcr_ranking_filters_v1 et bcr_ranking_position_v1 remplacées à signature constante. Le retrait restaure 17 et 22 et recalcule les classements individuels.

## Libellé de la carte 29

[Migration](db/backend/29_profile_card_headline.sql), [retrait](db/rollback/29_profile_card_headline.down.sql), [tests](db/tests/29_profile_card_headline.sql) et [contrat](docs/etape-15-favoris.md). Installée sur staging le 2026-12-17 (`bcr_profile_card_headline_v1`). Aucune table. Fonctions privées immuables `bcr_app.ranking_place` (province en toutes lettres, avec préposition), `bcr_app.ranking_board_name` et `bcr_app.ranking_headline` (meilleur rang parmi les positions BCR et Badminton Canada), fermées aux clients. `bcr_profile_card_v1` reçoit le champ `headline`, signature et autres champs inchangés. Le retrait rétablit la carte de 23 à l'identique.

## Annonces 27

[Migration](db/backend/27_announcements.sql), [retrait protégé](db/rollback/27_announcements.down.sql), [tests](db/tests/27_announcements.sql) et [contrats](docs/annonces-accueil.md). Installée sur staging le 2026-12-17 (`bcr_announcements_v1`, `bcr_announcements_v1_now`). Tables privées `bcr_app.announcements` (titre, texte et étiquette en français et anglais facultatif, lien `url`/`player`/`event`, rang épinglé, fenêtre `starts_at`–`ends_at`, état `draft`/`published`/`archived`, révision) et `bcr_app.announcement_log` (action, auteur, révision, copie JSON), sous RLS sans droit client. Index partiel `announcements_live` (publiées, par début). Fonctions privées announcement_limit (10), announcement_error, announcement_text, announcement_json, announcement_link_ok, announcement_save et announcement_state. RPC bcr_home_announcements_v1 (anon, authenticated) ; bcr_admin_announcements_v1, bcr_admin_announcement_save_v1, bcr_admin_announcement_state_v1 et bcr_admin_announcement_log_v1 (authenticated, administrateur vérifié par `bcr_app.usage_admin`). Retrait refusé dès qu'une annonce ou une ligne d'historique existe.

## Rapatriement 31 à 36 et fonction Edge

[Guide](docs/changements-hors-depot-2026-12.md), [contrôle des droits en lecture seule](db/tests/31_36_rights.sql). Appliquées sur staging du 2026-12-17 au 2026-12-19 hors dépôt, rapatriées le 2026-12-20 sans modification.

- 31 [`bcr_claim_abc_order_v1`](db/backend/31_claim_abc_order.sql) : `bcr_claim_profile_v1` remplacée à signature et droits constants ; un nom ABC « Nom, Prénom » est comparé dans l'ordre « Prénom Nom ». [Retrait](db/rollback/31_claim_abc_order.down.sql).
- 32 [`bcr_analyst_access_v1`](db/backend/32_analyst_access.sql) : table privée `bcr_app.analyst_accounts` (user_id, trial_report, exempt_email_hash de 32 octets) sous RLS sans droit client ; fonction privée `analyst_unlimited` ; RPC `bcr_analyst_access_v1` (authenticated). [Retrait protégé](db/rollback/32_analyst_access.down.sql).
- 33 [`bcr_announcement_photos`](db/backend/33_announcement_photos.sql) : colonnes `photo_id` (unique) et `photo_jpeg` (64 o à 300 Ko, JPEG) sur `bcr_app.announcements` ; `announcement_json`, `announcement_save` et `bcr_home_announcements_v1` renvoient `photo_id` ; fonction privée `announcement_photo` et RPC `bcr_announcement_photo_v1` (anon, authenticated). [Retrait protégé](db/rollback/33_announcement_photos.down.sql).
- 34 [`bcr_highlight_publish`](db/backend/34_highlight_publish.sql) : colonnes `rights_verified_by` et `rights_verified_at` sur `bcr_app.highlights` ; `highlight_consented` vraie après attestation postérieure à l'approbation ; RPC `bcr_admin_highlight_publish_v1` (authenticated, administrateur). [Retrait protégé](db/rollback/34_highlight_publish.down.sql).
- 35 [`bcr_highlight_update`](db/backend/35_highlight_update.sql) : RPC `bcr_admin_highlight_update_v1` (authenticated, administrateur), type et légende seulement, contrôle de version. [Retrait](db/rollback/35_highlight_update.down.sql).
- 36 [`enable_cron_for_staging_upcoming_events`](db/backend/36_staging_cron_upcoming.sql) : extension `pg_cron` sur staging et tâche `bcr-staging-upcoming-14d` (10 h 40 UTC, `bcr_sync.upcoming_refresh(14)`). Staging seulement. [Retrait](db/rollback/36_staging_cron_upcoming.down.sql).
- Fonction Edge [`bcr-media`](supabase/functions/bcr-media/index.ts) sur staging (version 2, JWT vérifié par la fonction) ; conteneurs `bcr-clips` (privé) et `bcr-avatars` (public) utilisés.

## Outils des photographes 28

[Migration](db/backend/28_photo_tools.sql), [retrait protégé](db/rollback/28_photo_tools.down.sql), [tests](db/tests/28_photo_tools.sql) et [contrats](docs/etape-16-photographes.md). Installée sur staging le 2026-12-17 (`bcr_photo_tools_v1`, correctifs `bcr_photo_tools_v1_matches_fast` et `bcr_photo_tools_v1_matches_discipline`). Exige 13, 14, 21 et l'empreinte de `notification_text` de 21. Tables privées sous RLS, sans droit client : `bcr_app.photo_tool_limits` (ligne unique : lot de réservation 20, lot d'attribution et de publication 50, 20 demandes de retrait par jour), `bcr_app.photo_sessions` (auteur, tournoi, jour facultatif ; unique `nulls not distinct` sur les trois), `bcr_app.photo_session_media` (photo → séance, cascades) et `bcr_app.media_takedowns` (photo en cascade, fiche, demandeur, motif `not_me`/`privacy`/`minor`/`inappropriate`/`other`, note ≤ 500, état `pending`/`accepted`/`rejected`/`withdrawn`, masquage, décision ; une demande ouverte par photo et demandeur). Colonne `media_files.held_at` (contrainte `media_hold` : jamais masquée et publiée à la fois) ; actions `hold` et `release` ajoutées à `media_attribution_log`. Fonctions privées photo_tool_error, photo_session_json, media_reserve, media_attribute, media_publish (corps de 11 et 13), notify_takedown, media_release ; notification_text redéfinie avec le cas `media_takedown`. `bcr_media_upload_v1`, `bcr_media_attribute_v1`, `bcr_media_publish_v1` et `bcr_media_ready_v1` remplacées à signature constante. RPC (authenticated) bcr_photo_session_open_v1, bcr_photo_sessions_v1, bcr_photo_session_reserve_v1, bcr_photo_session_v1, bcr_media_attribute_many_v1, bcr_media_publish_many_v1, bcr_event_matches_v2, bcr_media_takedown_v1, bcr_media_takedown_withdraw_v1, bcr_my_takedowns_v1, bcr_admin_takedowns_v1 et bcr_admin_takedown_decide_v1. Retrait refusé dès qu'une séance, une demande, une photo masquée ou une trace hold/release existe ; il restaure les fonctions de 11, 12, 13 et 21.

## Administration web 38 et 39

[Migration 38](db/backend/38_admin_mfa.sql) et [39](db/backend/39_admin_console.sql), [retraits](db/rollback/38_admin_mfa.down.sql) ([39](db/rollback/39_admin_console.down.sql)), [tests](db/tests/38_admin_mfa.sql), [guide](docs/site-admin.md). Installées sur staging le 2026-12-20 (`bcr_admin_mfa_v1`, `bcr_admin_console_v1`). 38 redéfinit `bcr_app.usage_admin()` (rôle admin en base et JWT `aal2`) et ajoute `bcr_admin_session_v1`. 39 ajoute trois RPC en lecture seule : `bcr_admin_accounts_v1`, `bcr_admin_activity_v1`, `bcr_admin_collection_health_v1`. Aucune table. Retrait de 38 : `usage_admin` de 09 rétabli.

## Live YouTube 40

[Migration 40](db/backend/40_live.sql), [retrait](db/rollback/40_live.down.sql), [tests](db/tests/40_live.sql), [guide](docs/site-admin.md#live-youtube). Installée sur staging le 2026-12-20 (`bcr_live_v1`). Table privée `bcr_app.lives` (titre, identifiant YouTube, statut programmé / en direct / terminé, noms des côtés A et B en texte libre, score de la manche 0–30, manches 0–3, serveur, tableau affiché, révision) ; un seul live ouvert à la fois (index unique partiel). RPC admin `bcr_admin_lives_v1`, `bcr_admin_live_save_v1` (2FA, révision obligatoire) ; RPC publique `bcr_live_v1` (anon et authenticated) qui renvoie le live ouvert ou `null`. Les scores saisis ne sont pas des résultats validés : ils n'alimentent ni la cote, ni les statistiques, ni les fiches.

## Collecte en direct des tournois principaux 43

[Migration](db/backend/43_main_live_collection.sql), [retrait](db/rollback/43_main_live_collection.down.sql), [tests](db/tests/43_main_live_collection.sql) et [guide](docs/tournois-tableaux.md#collecte-en-direct-des-tournois-principaux-migration-43). Staging seulement, installée le 2026-12-20 (`bcr_main_live_collection_v1`, `bcr_main_live_collection_v1_cron`). Aucune table. Fonctions privées `bcr_actif.principaux_planifier` (journées des tournois principaux dans `journees`), `bcr_actif.principaux_appliquer` (page lue → `publier`, prochaine lecture, erreurs ; sans réseau), `bcr_actif.collecter_principaux` (seul accès réseau, verrou 63982571 partagé avec `collecter` et `rapprocher`) et `bcr_stats.refresh_if_new_v1` (verrou 63982572). Tâches pg_cron `bcr-staging-principaux-matchs` (chaque minute), `bcr-staging-identites` (*/5), `bcr-staging-stats` (*/15). Numéros 38 à 42 pris par d'autres fils.

## Face-à-face 23, avatars 24, circuits 25, tournois à venir 26, « À propos » 41

Écrites avec l'app iPhone et longtemps rangées seulement sur `dev/frontend`, versées ici le 2026-12-20 sans modification : [23 face-à-face](db/backend/23_head_to_head.sql) (simple seulement, version installée sur staging sous `bcr_head_to_head_v1_singles`), [24 avatars](db/backend/24_avatars.sql), [25 circuits](db/backend/25_search_circuits.sql), [26 tournois à venir](db/backend/26_upcoming_events.sql) (prérequis de 36) et [41 « À propos »](db/backend/41_profile_about.sql). Tests dans `db/tests/`, retraits pour 25, 26 et 41 dans `db/rollback/` (aucun fichier de retrait pour 23 ni 24). Le numéro 23 est partagé avec [favoris](db/backend/23_favorites.sql) : les deux fichiers sont distincts et installés.

## Journal BCR 44

[Migration](db/backend/44_journal.sql), [retrait protégé](db/rollback/44_journal.down.sql), [tests](db/tests/44_journal.sql) et [guide](docs/journal-bcr.md). Installée sur staging le 2026-12-20 (`bcr_journal_v1`, puis `bcr_journal_v1_rankings`). Tables privées sous RLS, sans droit client : `bcr_app.journal_editions` (un mois unique, état `draft`/`scheduled`/`withdrawn`, `publish_at`, titres et introductions FR/EN, couverture joueur, moment fort et légendes, `content` jsonb figé, `hidden` text[], `captions` jsonb, révision) et `bcr_app.journal_log` (action, auteur, révision, détail). Une édition est parue quand elle est programmée et que `publish_at` est passé (aucun cron). Fonctions privées journal_error, journal_default_publish, journal_month_name, journal_published, journal_person, journal_month_matches, journal_rankings (une requête sur `rankings_v1`), journal_mentions, journal_highlights, journal_generate_content, journal_visible, journal_admin_json, journal_log_write. RPC admin (authenticated, `usage_admin`) : bcr_admin_journal_v1, _generate_v1, _get_v1, _save_v1, _state_v1, _log_v1. RPC publiques (anon, authenticated) : bcr_journal_home_v1, bcr_journal_edition_v1, bcr_journal_archive_v1, bcr_journal_player_v1, bcr_journal_personal_v1. Retrait refusé dès qu'une édition existe.

## Notifications du Journal 45

[Migration](db/backend/45_journal_notifications.sql), [retrait protégé](db/rollback/45_journal_notifications.down.sql), [tests](db/tests/45_journal_notifications.sql) et [guide](docs/journal-bcr.md#notifications-de-parution-migration-45). Installée sur staging le 2026-12-20 (`bcr_journal_notifications_v1`). Catégorie `journal` ajoutée à `bcr_app.notification_category`, branche `journal` dans `bcr_app.notification_text`, liste des catégories de `bcr_notification_settings_v1` et `bcr_notification_unsubscribe_v1` complétée (remplacements exacts contrôlés, empreintes de 21 et 28 vérifiées avant). Colonnes `announced_featured_at` et `announced_all_at` sur `bcr_app.journal_editions`. Fonctions privées journal_notification_text, journal_featured, journal_announce ; journal_admin_json renvoie `announced`. Tâche pg_cron `bcr-staging-journal` (*/5, staging seulement). Retrait refusé dès qu'une notification ou préférence `journal` existe.

## Mes tournois 46

[Migration](db/backend/46_event_plans.sql), [retrait protégé](db/rollback/46_event_plans.down.sql), [tests](db/tests/46_event_plans.sql) et [guide](docs/mes-tournois.md). Installée sur staging le 2026-12-20 (`bcr_event_plans_v1`). Table privée `bcr_app.event_plans` (compte, tournoi, date ; clé compte et tournoi, index par tournoi) sous RLS sans droit client. Fonctions privées event_plan_error et event_reminder_label. RPC (authenticated) bcr_event_plan_set_v1, bcr_event_plan_v1 et bcr_home_events_v1 ; réutilisent favorite_account, favorite_rate et my_profiles de 23 et event_info de 37. Retrait refusé dès qu'un tournoi est enregistré.

## Vente des photos 47

[Migration](db/backend/47_photo_sales.sql), [retrait protégé](db/rollback/47_photo_sales.down.sql), [tests](db/tests/47_photo_sales.sql) et [guide](docs/bcr-photos-stripe.md). Installée sur staging le 2026-12-21 (`bcr_photo_sales_v1`). Tables privées sous RLS, sans droit client : `bcr_app.photo_sale_settings` (ligne unique : vente ouverte, commission en points de base 1000, prix min 300 et max 10000 cents, devise `cad`), `bcr_app.stripe_accounts` (compte BCR → `acct_` unique, `charges_ready`, `payouts_ready`, `requirements`), `bcr_app.photo_prices` (photo → prix en cents), `bcr_app.photo_orders` (acheteur, photo, vendeur, compte Stripe, montant et commission figés, état `pending`/`paid`/`failed`/`expired`/`refunded`/`disputed`, session Checkout unique, PaymentIntent ; index uniques : un achat payé et une caisse ouverte par acheteur et photo) et `bcr_app.stripe_events` (événements traités). Fonctions privées sale_error, sale_photographer et sale_offer. RPC bcr_photo_offer_v1 (anon, authenticated) ; bcr_stripe_account_v1, bcr_photo_price_set_v1, bcr_photo_checkout_v1, bcr_photo_download_v1, bcr_photo_purchases_v1 et bcr_photo_sales_v1 (authenticated) ; bcr_stripe_account_get_v1, bcr_stripe_account_save_v1, bcr_stripe_account_sync_v1, bcr_photo_order_stripe_v1, bcr_photo_order_session_v1 et bcr_stripe_event_v1 (service_role, fonction Edge `bcr-stripe`). Retrait refusé dès qu'un compte, un prix, une commande ou un événement existe.

## Réveil du traitement des photos 48

[Migration](db/backend/48_media_process_wake.sql), [retrait](db/rollback/48_media_process_wake.down.sql), [tests](db/tests/48_media_process_wake.sql) et [guide](docs/hebergement-service-media.md#traitement-automatique-des-photos-déposées-migration-48-2026-12-21). Installée sur staging le 2026-12-21 (`bcr_media_process_wake_v1`). Table privée sous RLS, sans droit client : `bcr_app.media_process_settings` (ligne unique : `enabled`, `service_url` HTTPS sans chemin, `last_wake_at`, `last_status`). Fonction privée `bcr_app.media_process_wake()` (security definer, aucun droit client) : `disabled`, `idle` sans appel si aucune photo `uploaded` due, sinon `POST <service_url>/bcr_media_process_v1` par l'extension `http` (55 s au plus) et statut `http_<code>` ou `network_error`, sans exception. Tâche pg_cron `bcr-staging-media-process`, chaque minute. Aucune modification des tables ni des RPC existantes.

## Fluidité 49

[Migration](db/backend/49_fluidite.sql), [retrait](db/rollback/49_fluidite.down.sql), [tests](db/tests/49_fluidite.sql) et [guide](docs/fluidite-backend.md). Installée sur staging le 2026-12-21 (`bcr_fluidite_v1`). Aucun objet créé ni supprimé, aucun droit modifié. `bcr_actif.rapprocher()` : requête de choix réécrite, même résultat. `bcr_app.ranking_item`, `ranking_member`, `division_card`, `division_name`, `national_item` et `national_players` passent de SQL à plpgsql, même corps, même volatilité (`stable`) et même `search_path`.

## Attribution photo par photo 51

[Migration](db/backend/51_photo_attribute_each.sql), [retrait](db/rollback/51_photo_attribute_each.down.sql), [tests](db/tests/51_photo_attribute_each.sql) et [contrat](docs/etape-16-photographes.md#attribuer-chaque-photo-à-ses-joueurs-migration-51-2026-12-21). Installée sur staging le 2026-12-21 (`bcr_media_attribute_each_v1`). Une seule RPC, `bcr_media_attribute_each_v1(jsonb,uuid)` (authenticated) : chaque élément passe par `bcr_app.media_attribute` de 28. Aucune table, aucun droit ni aucune fonction existante modifiés.

## Achat par un invité 50

[Migration](db/backend/50_photo_guest_sales.sql), [retrait protégé](db/rollback/50_photo_guest_sales.down.sql), [tests](db/tests/50_photo_guest_sales.sql) et [guide](docs/bcr-photos-stripe.md#achat-par-un-invité-migration-50-2026-12-21). Installée sur staging le 2026-12-21 (`bcr_photo_guest_sales_v1`). `bcr_app.photo_orders` : `buyer_id` facultatif, `guest_key` (empreinte SHA-256 de 32 octets, unique), `guest_downloads`, contrainte `photo_orders_buyer` (membre ou clé, jamais les deux ni aucun), index `photo_orders_guest_recent`. `bcr_app.photo_sale_settings` : `guest_enabled`, `guest_days` (30), `guest_downloads` (20), `guest_checkouts_per_minute` (30). Fonctions privées `guest_key` et `sale_visible`. RPC `bcr_photo_guest_checkout_v1(uuid,text)` (service_role, fonction Edge), `bcr_photo_guest_status_v1(uuid,text)` et `bcr_photo_guest_download_v1(uuid,text)` (anon, authenticated). Retrait refusé dès qu'une commande d'invité existe.

## Suppression du compte 52

[Migration](db/backend/52_account_delete.sql), [retrait protégé](db/rollback/52_account_delete.down.sql), [tests](db/tests/52_account_delete.sql) et [guide](docs/suppression-compte.md). Installée sur staging le 2026-12-22 (`bcr_account_delete_v1`). `bcr_app.users` : `deleted_at` et `auth_id` (calculée, clé `restrict` vers `auth.users`, remplace celle de `user_id`). `bcr_app.media_files.archived_at` : original gardé pour les acheteurs. Tables privées sous RLS, sans droit client : `released_profiles` (fiches réservées à un examen), `cleanup_tasks` (fichiers et abonnements à arrêter), `cleanup_settings` (ligne unique). RPC `bcr_account_delete_v1()` (authenticated), `bcr_account_cleanup_claim_v1()` et `bcr_account_cleanup_done_v1(bigint[])` (service_role). Privées : `cleanup_file`, `order_kept`, `media_erase`, `cleanup_wake`. Remplacements exacts dans `bcr_claim_profile_v1`, `bcr_photo_download_v1`, `sale_visible` et `bcr_admin_metrics_v1`.

## Jalons de rang provisoires 53

[Migration](db/backend/53_rank_milestones_week.sql), [retrait](db/rollback/53_rank_milestones_week.down.sql), [tests](db/tests/53_rank_milestones_week.sql) et [règle](docs/divisions.md#jalons). `bcr_stats.settle_rank_milestones_v1()`, dernière étape de `refresh_v1()`, retire de `milestones_v1` les jalons de rang de la semaine en cours qui ne sont plus justifiés. Aucune table, RPC ni droit client modifié. Installée le 2026-12-22 sur staging (`bcr_rank_milestones_week_v1`) et en production (`bcr_prod_53_jalons_de_rang`).

## Achats Analyste 55

[Migration](db/backend/55_analyst_billing.sql), [retrait protégé](db/rollback/55_analyst_billing.down.sql), [tests](db/tests/55_analyst_billing.sql) et [guide](docs/abonnements-analyste.md). Installée le 2026-12-22 sur staging (`bcr_analyst_billing_v1`) et en production (`bcr_prod_54_achats_analyste`). `bcr_app.analyst_accounts.token` : identifiant aléatoire transmis à Apple. Tables privées sous RLS, sans droit client : `analyst_receipts` (reçus vérifiés), `analyst_reports` (débits), `analyst_settings` (interrupteur des ventes). RPC : `bcr_analyst_wallet_v1` (compte connecté), `bcr_analyst_record_v1` (clé serveur seulement).

## Étiquettes de statut et association 57

[Migration](db/backend/57_claim_status_labels.sql), [retrait](db/rollback/57_claim_status_labels.down.sql) et [tests](db/tests/57_claim_status_labels.sql). `bcr_claim_profile_v1` retire les étiquettes finales entre crochets (`[Q]`, `[WC]`…) des noms en attente de rapprochement avant de les comparer, comme `rapprocher_historique()`. Signature, droits et autres contrôles inchangés. Installée le 2026-12-22 sur staging (`bcr_claim_status_labels_v1`) et en production (`bcr_prod_57_etiquettes_association`), empreinte `fa880763cdd6f46ad11584143a147a3b` dans les deux.

## Passage vers le site et photos de profil 58

[Migration](db/backend/58_session_hardening.sql), [retrait](db/rollback/58_session_hardening.down.sql) et [tests](db/tests/58_session_hardening.sql). `bcr_web_handoff_v1` s'appuie sur `bcr_app.session_user_id()`, `bcr_web_handoff_redeem_v1` périme le code au lieu de le supprimer (purge après 10 minutes), `bcr_avatars_v1` vérifie le titulaire et la suspension. Signatures, droits et réponses inchangés. Installée le 2026-12-25 sur staging (`bcr_session_hardening_v1`) et en production (`bcr_prod_58_session_et_photos_de_profil`).

## Joueurs Élite d'une liste 59

[Migration](db/backend/59_elite_players.sql), [retrait](db/rollback/59_elite_players.down.sql) et [tests](db/tests/59_elite_players.sql). `bcr_elite_players_v1(text[])`, ouverte aux invités, renvoie parmi 100 fiches au plus celles qui sont Élite (palier 6 actuel) dans au moins une discipline, en un appel au lieu d'un `bcr_profile_v1` par nom affiché. Aucune table ni RPC existante modifiée. Installée le 2026-12-26 sur staging (`bcr_elite_players_v1`) et en production (`bcr_prod_59_joueurs_elite`).

## Titres de plusieurs tournois 60

[Migration](db/backend/60_event_titles.sql), [retrait](db/rollback/60_event_titles.down.sql) et [tests](db/tests/60_event_titles.sql). `bcr_event_titles_v1(uuid[])`, ouverte aux invités, renvoie le titre le plus récent de 100 tournois au plus, en un appel au lieu d'un `bcr_event_status_v1` par tournoi. Un tournoi sans titre n'est pas renvoyé. Aucune table ni RPC existante modifiée. Installée le 2026-12-26 sur staging (`bcr_event_titles_v1`) et en production (`bcr_prod_60_titres_tournois`).

## Rapprochement des identités sans travail répété 61

[Migration](db/backend/61_identity_skip.sql), [retrait](db/rollback/61_identity_skip.down.sql) et [tests](db/tests/61_identity_skip.sql). `bcr_actif.rapprocher()` (toutes les 5 minutes) compare d'abord une empreinte des données qu'elle lit (`bcr_actif.rapprocher_empreinte()`) à celle du dernier passage complet, gardée dans `bcr_actif.rapprochement_etat` (une ligne, privée). L'index partiel `observations_a_rapprocher` évite de relire toute la table des matchs. Rien de nouveau : elle répond `{"inchange":true}` sans rien refaire. Passage complet dès qu'un match en attente, une fiche, la liste ABC, un résultat reçu, le calendrier ou la date change, et au moins une fois par heure. Une correction manuelle hors de ces données (participations de l'import historique, règle modifiée) attend donc une heure au plus ; pour la prendre tout de suite, vider `bcr_actif.rapprochement_etat`. Règles d'identité, verrou, tâche planifiée et droits inchangés. Installée le 2026-12-26 sur staging (`bcr_identity_skip_v1`, puis `bcr_identity_skip_v1_index`) et en production (`bcr_prod_61_rapprochement_sans_nouveaute`), empreintes de `rapprocher()` égales.

## Pannes et alertes 62

[Migration](db/backend/62_monitoring.sql), [retrait](db/rollback/62_monitoring.down.sql), [tests](db/tests/62_monitoring.sql) et [guide](docs/alertes-pannes.md). Installée le 2026-12-26 sur staging (`bcr_monitoring_v1`) et en production (`bcr_prod_62_alertes_de_panne`). Tables privées sous RLS, sans droit client : `bcr_app.incidents`, `incident_mails` et `monitor_settings` (ligne unique). RPC `bcr_monitor_begin_v1`, `bcr_monitor_report_v1`, `bcr_monitor_mail_v1` (service_role, fonction Edge `bcr-monitor`), `bcr_admin_incidents_v1` et `bcr_admin_incident_test_v1` (administrateur en 2FA). Privées : `monitor_wake` (pg_cron, 5 minutes), `monitor_findings`, `incident_apply`, `finding`, `job_impact`, `cron_grace`, `monitor_time`. Aucune table ni RPC existante modifiée.

## Recherche légère 63

[Migration](db/backend/63_search_light.sql), [retrait](db/rollback/63_search_light.down.sql) et [tests](db/tests/63_search_light.sql). `bcr_app.search_scores` (une ligne par joueur : indice, meilleure cote, tournois de l'année) et `bcr_app.search_scores_state` (dernière mise à jour) sont privées, sous RLS, sans droit client. `bcr_app.search_scores_refresh()` les refait quand les statistiques ou le jour de Montréal changent, sinon répond `unchanged` (tâche `bcr-recherche`, `4-59/15 * * * *`). `bcr_find_profiles_v1` garde sa signature, son ordre et ses champs ; les tournois affichés suivent les statistiques, donc avec un court retard. `bcr_app.player_prominence` reste la formule de référence des tests. `cron_grace` accepte les horaires décalés. `bcr-menage` (chaque jour, 8 h 37 UTC) vide l'historique de pg_cron.

## Recalcul des statistiques sans relecture du registre 64

[Migration](db/backend/64_stats_refresh.sql), [retrait](db/rollback/64_stats_refresh.down.sql) et [tests](db/tests/64_stats_refresh.sql). Seule la façon de lire change : `bcr_stats.eligible_v1` trouve chaque joueur par sa clé au lieu de relire tout `bcr_actif.registre` pour chaque match, et `bcr_stats.rankings_at_v1(date)` calcule l'âge d'un tableau une fois par tableau. Règles, colonnes, droits, tâches et données inchangés. La migration et son retrait vérifient l'empreinte des deux objets avant et après. Installée le 2026-12-27 sur staging (`bcr_stats_refresh_v1`) et en production (`bcr_prod_64_recalcul_statistiques`), empreintes égales.

## Erreurs isolées 65

[Migration](db/backend/65_isolated_errors.sql), [retrait](db/rollback/65_isolated_errors.down.sql) et [tests](db/tests/65_isolated_errors.sql). Seule `bcr_app.incident_apply` change : le courriel de début d'une erreur de l'app n'est créé que si elle est importante, répétée, ou accompagnée d'une autre erreur ouverte. Aucune table ni RPC modifiée.

## Résultats précédés de leur horaire 66

[Migration](db/backend/66_scheduled_results.sql), [retrait](db/rollback/66_scheduled_results.down.sql) et [tests](db/tests/66_scheduled_results.sql). `bcr_actif.observations` garde chaque version lue d'un match : l'horaire (`sans gagnant`), puis le résultat. `bcr_stats.eligible_v1` ignore l'horaire lu avant le résultat ; une version lue après, un autre score ou un statut spécial bloque toujours. `bcr_actif.version_contraire(o,b)` porte la même règle pour `rapprocher()` et `rapprocher_historique()`, et accepte deux versions du même résultat (durée, étiquette de nom). `bcr_actif.equipe_seule(tid,tableau,joueurs)` reconnaît deux coéquipiers lus sans leur adversaire : `publier()` ne les intègre plus comme un simple, la vue les écarte. `bcr_app.day_items` ne liste plus, une fois la journée passée, les cases d'horaire jamais jouées. Fonctions privées, aucune table ni signature modifiée. Installée le 2026-12-30 sur staging (`bcr_scheduled_results_v1`, `bcr_scheduled_results_v1_final`) et en production (`bcr_prod_66_resultats_apres_horaire`), empreintes égales.
