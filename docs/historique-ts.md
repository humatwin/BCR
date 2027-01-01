# Reprise de l'historique tournamentsoftware • 2026-12-15

Outil [db/historique.sql](../db/historique.sql), [retrait protégé](../db/rollback/historique.down.sql), [tests](../db/tests/historique.sql). Installé sur staging (`bcr_historique_ts`, puis `bcr_historique_ts_weekly`, `bcr_historique_ts_rapprocher_fast`, `bcr_historique_ts_rapprocher_analyze`, `bcr_historique_ts_rapprocher_tags`), production inchangée. Fichier non numéroté : le numéro 19 est réservé à l'étape 12.

## Pourquoi

Le classement BCR (étapes 10 et 11) était vide sur staging : aucun match réel n'y était collecté. Le collecteur en direct (`bcr_actif.collecter`) ne lit que les 8 derniers jours des tournois du calendrier badminton.ca, et `rapprocher()` ne regarde que 14 jours. Demande du propriétaire : remplir le classement avec les vrais matchs **depuis le 1er septembre 2025**, tournois de **Badminton Canada (canadiens), Badminton Québec (ABC) et RSEQ** seulement. Le propriétaire a l'autorisation de tournamentsoftware pour la lecture automatisée.

## Fonctionnement

1. `bcr_sync.history_start()` crée un lot `ts` dans `bcr_sync.runs` et une recherche par semaine depuis le 1er août 2025 (un mois plus tôt que les matchs, pour trouver les ligues commencées avant septembre).
2. `bcr_sync.history_step(n)` lit au plus `n` pages, **une seconde de pause entre deux pages**, arrêt complet sur 401, 403 ou 429, trois essais par page. À relancer jusqu'à `finished`.
   - **search** : `find/tournament/DoSearch` sur la plage. Le site renvoie les pages cumulées et **au plus 50 tournois par recherche** : une semaine pleine est redécoupée jour par jour ; une journée pleine est signalée (`plafond…`). Chaque tournoi entre dans `bcr_sync.tournaments` (organisateur et ville tels qu'affichés).
   - Un tournoi reconnu par `bcr_app.rating_event_v2` (décision de l'administrateur, sinon règle), non annulé et joué depuis le 1er septembre 2025, ajoute son **index** (`/tournament/<id>/Matches`, liste des journées).
   - **day** : `/tournament/<id>/matches/AAAAMMJJ`, identifiant et date vérifiés dans la page, puis `bcr_actif.publier` : exactement le circuit du collecteur en direct (observations, réception, `integrer`). Aucune règle de validation n'est assouplie. La journée est notée dans `bcr_actif.journees` (prochaine lecture : jamais).
3. `bcr_actif.rapprocher_historique()` : mêmes règles strictes que `rapprocher()` sur toute la période (numéro de membre au bon format et nom cohérents partout, jamais le nom seul ; homonymes, numéros à deux noms et numéros locaux mis de côté). Les étiquettes ajoutées au nom par le site (`[Q]`, `[WC]`, `[PFR]`…) sont retirées comme les têtes de série.
4. `bcr_stats.refresh_v1()` : places, cotes v1 et v2, classements.
5. `bcr_sync.history_report()` : bilan. `bcr_sync.history_purge()` : remet le staging à vide pour les suites de tests ; refusée s'il existe un compte ou un historique lot1.

Toutes les fonctions et la table `history_queue` sont privées (aucun droit client, RLS activée).

## Tournois internationaux

L'organisateur affiché « Badminton Canada International » couvre surtout des tournois à l'étranger (Hong Kong Open, Irish Open…), que l'ancienne règle aurait comptés. `bcr_app.rating_body_rule` (migration 16) est redéfinie : un tournoi de cet organisateur ne compte que si son titre contient « Canada » ou « Canadian » (YONEX Canadian International Challenge…). Les autres organisateurs (Badminton Ontario, BC, clubs…) restent exclus.

## Collecte du 2026-12-15 / 16 sur staging

| Élément | Résultat |
| --- | ---: |
| Recherches lues | 72 |
| Tournois trouvés (tous organisateurs) | 848 |
| Tournois reconnus | 98 (Badminton Canada 35, Badminton Québec 32, RSEQ 31) |
| Journées lues | 198, aucune erreur ni refus du site |
| Matchs lus | 26 013 |
| Matchs validés (intégrés) | 17 862 |
| Matchs mis de côté | statut spécial 950 (forfaits, abandons), à vérifier 941 (formats non standard), identités 6 258 |
| Fiches créées | 2 670 |
| Matchs retenus par les statistiques | 17 860 (13 septembre 2025 au 13 décembre 2026) |
| Joueurs avec une cote v2 | 2 592 |
| Joueurs classés (15 matchs et actifs) | 530 |

Classement Canada : MS 275, WS 159, MD 226, WD 169, XD 233, général OM 324, OW 206. Québec : MS 131, WS 68, MD 100, WD 82, XD 96. Sexe : 2 546 fiches par la règle, 46 inconnues. Lecture invitée `bcr_rankings_v1` vérifiée.

Identités mises de côté (6 258 matchs) : surtout des homonymes (même nom, deux numéros, souvent un numéro local de club ou d'école à côté d'un numéro `QC…`) et des numéros d'un autre format (identifiants scolaires RSEQ). Ils restent hors des statistiques, comme le veut la règle « jamais le nom seul ». Une revue par l'administrateur pourrait en récupérer une partie.

## Correctif de performance des classements (migration 17)

Sur ces volumes, `bcr_stats.refresh_rankings_v1` dépassait 15 minutes : la liste des catégories d'âge était recalculée pour chaque ligne. Elle est maintenant matérialisée (`ages as materialized`, fichier 17 mis à jour, `bcr_rankings_v1_ages_materialized` sur staging) : 11 s. Actualisation complète : environ 50 s (places 29 s, v1 2 s, v2 4 s, classements 11 s).

## Tests

- Suite `db/tests/historique.sql` (pages d'essai, noms fictifs, aucun appel réseau) réussie sur staging puis annulée : règle des tournois (international étranger ou au Canada, Badminton Canada, Québec, RSEQ, autres organisateurs), lecteur de recherche (champs, tournoi d'un jour, pays, page vide), file par semaine, sélection des tournois à lire (étranger, club et annulé écartés), découpage d'une semaine pleine et signalement d'une journée pleine, organisateur normalisé, erreur HTTP, index (journées hors tournoi écartées, tournoi non confirmé refusé), journée à la mauvaise date refusée, simple, double, homonymes, statut spécial, rapprochement (côté et score conservés), relecture sans doublon, second rapprochement sans effet, cote v2 calculée, correction à la source, bilan, purge, privilèges.
- Installation, seconde installation refusée, retrait refusé avec données, retrait à vide puis réinstallation vérifiés et annulés.
- **Non rejoué** : la suite après l'ajout des étiquettes `[Q]` (cas d'essai ajouté au fichier). Un compte a été créé sur staging pendant la collecte (2026-12-16 01:41 UTC) : la purge, et donc la suite, refusent désormais de tourner sur staging. Le correctif a été vérifié sur les vraies données (aucune fiche avec crochets, 73 fiches et 1 577 matchs récupérés).
- Outil de sécurité Supabase : seul nouvel avis, `history_queue` sous RLS sans politique (voulu, table privée).

## Conséquences et limites

- Le staging n'est plus vide : les gardes « Staging vide et isolé requis » des suites refusent de tourner. Rejouer les suites sur une base PostgreSQL locale jetable (comme à l'étape 6), ou purger le staging quand il n'y a plus de compte.
- Pas de collecte continue : le staging n'a pas pg_cron. Pour garder le classement à jour, relancer la reprise (nouvelles semaines) ou programmer le collecteur en direct ailleurs.
- La province n'est connue que pour les membres ABC ou les titulaires majeurs (règle de l'étape 11) : beaucoup de joueurs hors Québec n'ont pas de province. Le préfixe du numéro (`ON…`, `AB…`) pourrait servir, sur décision du propriétaire.
- Le collecteur en direct (`publier`, `rapprocher`) ne retire pas encore les étiquettes `[Q]` des noms.
- Calibration de la moyenne d'équipe et du seuil de 15 toujours à faire sur ces données réelles avant d'ouvrir les classements au public.

## Tournois provinciaux • 2026-12-31 (staging)

Pour mesurer la migration 67 ([étape 10](etape-10-cotes.md)) : 251 tournois des autres fédérations provinciales, de septembre 2025 à décembre 2026, ajoutés à `bcr_sync.history_queue` et lus par `history_step(25)` chaque minute, terminé avant 22 h 15. 492 journées lues, aucun refus du site. Tâche planifiée retirée.

- `rapprocher_historique` n'a pas été menée à terme : trois essais avec l'actualisation des statistiques, deux arrêtés par la limite de 120 s, le troisième sans fin enregistrée, pendant l'incident ci-dessous. 41 234 lectures attendent leur rapprochement ; la tâche habituelle `rapprocher()` en a intégré une partie (30 082 observations intégrées en tout).
- Avant de rapprocher le reste : environ 28 000 matchs de plus, trop pour le disque du staging avec le stockage actuel.

**Incident.** Vers 22 h 22, le disque du staging (2 Go, plan gratuit) a dépassé 95 % : Supabase a passé la base en lecture seule jusque vers 22 h 28. Cause : 471 Mo de simulations dans `bcr_essai_cote`, la collecte et 736 Mo de journaux WAL. Trois tables d'essai vidées avec l'accord de JN (`set transaction read write` dans cette seule transaction), retour automatique à la normale, puis schéma d'essai supprimé : 543 Mo. Aucune donnée perdue, production non touchée. À retenir : tables d'essai en `unlogged`, peu de scénarios gardés, et vérifier `pg_database_size` et `pg_ls_waldir()` avant une collecte.
