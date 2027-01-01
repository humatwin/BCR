# BCR handoff • 2026-12-15

**2026-12-31 : cote par saisons et historique en production (67 à 82, historique depuis 2009-2010)** : [journal](docs/mise-en-production.md).

**2026-12-21 : le backend complet est installé en production** (`lzqcugneykyvfzttbjdm`) avec l'accord de JN. Détails, sauvegarde et reste à faire : [docs/mise-en-production.md](docs/mise-en-production.md).

**2026-12-22, migration 57** : `bcr_claim_profile_v1` ignore les étiquettes `[Q]`, `[WC]`… en fin de nom. Suite 57 réussie sur staging (10 contrôles, annulée), retrait et réinstallation vérifiés, puis installée en production avec l'accord de JN. Production, contrôle en lecture : 15 fiches débloquées, 6 vraies variantes de nom restent refusées ; aucun essai réel d'association par l'app.

**2026-12-25, migration 58** (`bcr_session_hardening_v1`, staging) : le passage vers le site exige une session encore ouverte, sa limite de fréquence compte les codes déjà utilisés, et `bcr_avatars_v1` ne montre que la photo du titulaire actuel et actif. Suite 58 réussie sur staging (18 contrôles, annulée). Retrait : corps identiques à ceux de 24 et 50 (empreintes), non exécuté. Installée ensuite en production avec l'accord de JN (`bcr_prod_58_session_et_photos_de_profil`), empreintes égales au staging ; aucun essai avec un vrai compte dans l'app.

**2026-12-26, migration 59** (`bcr_elite_players_v1`) : l'app lit en un appel quels joueurs d'un écran sont Élite. Suite 59 réussie (annulée) : même réponse que la fiche pour les 625 joueurs classés du staging, dont 26 Élite. 50 noms : 1,8 ms côté base, contre 51 ms pour 50 `bcr_profile_v1` (médianes de 5 essais). Retrait vérifié dans une transaction annulée. Installée ensuite en production avec l'accord de JN (`bcr_prod_59_joueurs_elite`) : empreinte égale au staging, même réponse que la fiche pour les 603 joueurs classés, dont 22 Élite.

**2026-12-26, migration 60** (`bcr_event_titles_v1`) : la fiche d'un joueur lit en un appel les titres de ses tournois. Suite 60 réussie sur staging (annulée) : même titre que `bcr_app.event_title` pour les 874 tournois. 10 titres : 0,7 ms côté base, contre 106 ms pour 10 `bcr_event_status_v1` (médianes de 3 essais). Retrait vérifié dans une transaction annulée. Installée ensuite en production avec l'accord de JN (`bcr_prod_60_titres_tournois`) : même titre pour les 963 tournois.

**2026-12-26, migration 61** (`bcr_identity_skip_v1`) : `rapprocher()` ne réessaie plus les matchs en attente quand rien n'a changé. Avant, en production : 288 passages par jour, 13,5 minutes de calcul en 24 h, 1 438 matchs en attente. Suite 61 réussie sur staging (annulée), retrait compris : le passage évité n'aurait rien changé, et chaque donnée nouvelle relance un passage complet. Un premier essai relisait toute la table des matchs (1,8 s par passage évité dans la vraie tâche) ; l'index partiel `observations_a_rapprocher` corrige cela. Installée en production avec l'accord de JN (`bcr_prod_61_rapprochement_sans_nouveaute`) après le ralentissement de 11 h 35 ([récit](docs/alertes-pannes.md)).

**2026-12-26, migration 62** (alertes de panne, demande de JN) : installée sur staging (`bcr_monitoring_v1`) et en production avec l'accord de JN (`bcr_prod_62_alertes_de_panne`). Courriel d'essai envoyé depuis la production. État exact et limites : [docs/alertes-pannes.md](docs/alertes-pannes.md).

**2026-12-26, migration 63** (`bcr_search_light_v1`) : la recherche lit un indice calculé d'avance, 105 pages au lieu de plus de 1 400, après la panne de 21 h 22. Suite 63 réussie (annulée) : mêmes réponses que la migration 25 pour 30 recherches et même indice pour chaque fiche. Retrait vérifié dans une transaction annulée. Installée ensuite en production avec l'accord de JN (`bcr_prod_63_recherche_legere`), avec `bcr-monitor` version 2 : mêmes réponses avant et après pour trois recherches ([récit](docs/alertes-pannes.md)).

**2026-12-27, migration 65** (`bcr_isolated_errors_v1`) : plus de courriel pour une erreur isolée de l'app, toujours visible dans le site admin. Demandé par JN après un 502 passager de Supabase à 13 h 17. Suite 65 et parties 4 à 6 de la suite 62 réussies sur staging (annulées). Installée ensuite en production avec l'accord de JN (`bcr_prod_65_erreurs_isolees`), empreinte égale au dépôt ([règle](docs/alertes-pannes.md)).

**2026-12-30, migration 66** (`bcr_scheduled_results_v1`) : un match lu à l'horaire avant son résultat n'est plus bloqué. Signalé par JN : 278 des 400 lignes de l'ABC 4 du 19 décembre sans résultat. Suite 66 réussie sur staging (annulée), suites 61 et 64 (partie 1) réussies avec sa première version, retrait et réinstallation vérifiés. La suite 15 est adaptée mais n'a pas été relancée (elle exige un staging vide). Installée ensuite en production avec l'accord de JN (`bcr_prod_66_resultats_apres_horaire`), empreintes égales au staging, puis `rapprocher_historique('2026-12-13')` : 1 260 lectures traitées, 314 fiches créées, 105 en attente. Statistiques refaites : 22 574 matchs retenus contre 21 223, en 55 s (49,6 s le 27 décembre). ABC 4 du 19 décembre : 315 matchs publiés contre 52, 6 en attente, 12 statuts particuliers. Contrôlé par l'API publique, pas dans l'app iPhone.

**2026-12-31, migrations 67 et 68** (demande de JN : une cote juste partout) : installées sur le **staging seulement** (68 avec l'accord de JN du 2026-12-31), production inchangée. Avec les deux, 54 978 matchs cotés au lieu de 20 351, 74,0 % de bons gagnants prédits au lieu de 70,6 %, et l'écart de 93 points entre joueurs établis du Québec et d'ailleurs disparaît. Restent sous-évalués : le Québec en double et ses adultes. Correction annuelle essayée et écartée ; divisions en pourcentage acceptées par JN : migration 69 installée sur le staging seulement ([règle](docs/divisions.md)). **Bloquant avant la production** : la place (plan gratuit, 500 Mo pour les deux bases, déjà dépassés) et la durée de l'actualisation. JN a choisi un stockage compact à 0 $, avec l'historique publié de toutes les saisons : migrations 70 à 73 sur le staging, saison 2018-2019 lue à titre d'essai, l'app ne la montre pas encore ([archive](docs/archive-matchs.md)). JN peut aussi déplacer le staging dans une deuxième organisation gratuite. Mesures : [étape 10](docs/etape-10-cotes.md) ; collecte et incident de disque du staging : [historique](docs/historique-ts.md). Le site admin de cette branche propose le nouvel organisme : ne pas le publier avant 67 en production.

**2026-12-31, migrations 74, 75 et 76 installées sur le staging** (`bcr_fair_rating_68_74_75_76` et ses correctifs, accord de JN), production inchangée. 340 tournois de toutes les provinces comptés (189 724 places, 7 881 fiches). Rangement : 201 vieux tournois sur 201 quittent les tables lourdes, avec les mêmes places, cotes, classements et divisions à la ligne près. Base du staging : 461 Mo, puis 296 Mo après rangement et `vacuum full`, avec 367 000 matchs dans l'archive. Production lue le même jour : 283 Mo.

Justesse mesurée sur la version installée : 74,3 % de bons gagnants au lieu de 71,3 % (6 347 matchs), écart du Québec de −78 à +19 ([mesures](docs/etape-10-cotes.md)). Reprise du travail : [reste à faire](docs/archive-matchs.md#reste-à-faire). Trois défauts trouvés sur les vraies données et corrigés dans le dépôt comme sur le staging : boucles imbriquées dans la création des fiches et les départs (75, 74), même numéro provincial écrit avec ou sans second prénom (75), places vidées un instant quand plus de cent tournois sont rangés d'un coup (76). Les durées lues sur le staging varient du simple au quintuple selon le crédit de calcul du plan gratuit : comparer des mesures faites au repos. Guide : [archive](docs/archive-matchs.md).

**Backend branch** `dev/backend`. Production is read-only. Staging uses disposable fixtures only. Never replay the historical import in production.

## Inscriptions bloquées • 2026-12-25

Demande du propriétaire : trouver pourquoi des personnes téléchargent l'app sans réussir à s'inscrire. Production lue en agrégats : 59 comptes, 54 inscrits, 5 arrêtés en route, aucune erreur serveur dans les 24 h de journaux conservées.

- 2 comptes d'une université (Microsoft 365) : adresse confirmée 15 et 16 s après la création, depuis un Windows sur une adresse IP de Microsoft (4.204.x), puis plus rien. L'antivirus a très probablement ouvert le lien avant la personne, qui tombait ensuite sur « Mot de passe oublié ? Ce lien a expiré ».
- 1 adresse mal tapée (domaine « outook.com ») : courriel perdu, et l'écran de confirmation n'avait pas de retour.
- 2 comptes confirmés sur iPhone, jamais revenus se connecter dans l'app.

En production depuis le 2026-12-25, avec l'accord de JN : page `/confirmer` avec bouton (dépôt `BCR-site`), modèle `confirmation.html` et limite de 100 courriels par heure ([détails](docs/mise-en-production.md)). Préparé, pas encore dans l'App Store : app iPhone (PR 81) (faute de frappe signalée, retour possible, connexion automatique au retour du courriel, reprise après fermeture). Non vérifié : un vrai courriel de bout en bout, compilation de l'app sur Mac.

## Production check at 17:46 UTC

Supabase BCR, project `lzqcugneykyvfzttbjdm`. Read-only counts change with ingestion.

| Object | Observed |
| --- | ---: |
| Current calendar / ABC rows | 182 / 886 |
| Registered / rolling active profiles | 3,626 / 3,626 |
| Participations including both sources | 29,650 |
| Observation versions / accepted incoming results | 3,653 / 1,629 |

All five cron jobs enabled and last executions reported succeeded. This does not imply all pages parsed. Check journees.etat, runs.state, observations and reception. Profiles can include unresolved duplicates across tournaments.

## Verified milestones

- Feed replays returned unchanged. Truncated ABC test preserved last valid data. Initial search with accents and inverted terms worked. Local Safari console tested for read-only browsing, filters, pagination, refresh and profile details. Its initial 757 ABC numbers and 181 tournaments are older counts.
- Offline collection had 8,367 ABC rows across 11 discontinuous editions, 2,005 national entries in five disciplines for week 50 of 2026, 3,375 contributions, 514 draws and 9,884 match/schedule records across 35 tournaments. This full dataset is not in Supabase.
- Activity seed covered 8,549 matches across 34 tournaments, including 15 scored retirements and 81 single-game records for activity only. 25,148 slots, 178 unresolved, 24,970 imported, 2,740 IDs. ID/name/count digest matched. Repeated run preserved IDs. Expiry test passed. One corrupted UTF-8 label corrected during seed import.
- September 12 Sherbrooke replay stayed at 445 observations. December 13 junior test found 154 records, 11 immediately accepted. First reconciliation added 105 profiles and 91 matches across events. Replay added zero. Missing numbers and conflicting identities remain possible.
- Private scores_lot1 holds 8,453 rows. Ordered player arrays agreed with participations for 8,280 eligible matches. 172 unresolved and one 31–30 game held aside. First slow transaction cancelled. Revised views committed after a transaction-local check with enable_nestloop off and a 12-second limit asserted 8,280 historical matches. Default-plan read-only aggregation with an 8-second limit returned an upstream timeout on Dec 14. Final combined totals and latency unverified.

## Not shipped

Production lacks complete historical coverage, national weekly refresh, real-time scoring, bracket graph, reliable delay estimates, notifications, accounts, private injury log, v2 statistics and ratings. Scheduled results are shared polling. The admin console does not expose the full active-player registry.

## Staging and P0 • 2026-12-14

The owner confirmed no deployed functions, active cron, webhooks or external Actions on staging. Restored collecteurs.sql without pg_cron, then snapshot 01 and 02. No schedules or imports. The baseline installs http for type dependencies. Do not invoke collectors. Compared the eight bcr_actif function bodies and five views to production before optimization. Only deparsed aliases and parentheses differed. Both client roles lack private schema usage. All 11 active tables have RLS and reception has its trigger.

Read-only production checks with transaction-local nested loops off counted 8,280 historical matches (24,284 seats, 12,142 wins) and 1,629 incoming (4,680 seats, 2,340 wins). No shared tournament-days, invalid seat groups, malformed game pairs or future dates among accepted keys. 172 historical identity holds and one score hold remain excluded. Of 3,822 observation versions, 1,629 integrated, 983 identity holds, 548 review, 434 historical, 116 special, 77 no winner, 33 duplicates, 2 inconsistent. Five pending keys older than 14 days. 24 queue days OK, 28 empty/partial. These counts change. No identity merges.

Default planning estimated one match and rescanned grouped participants. Both production and the original staging plan hit 8 s. Production profile with nested loops locally off scanned 9,909 matches in 272.52 ms. On staging the new default plan ran the aggregate in 860 ms and one profile in 0.77 ms (nine index hits by player, nine match lookups). Synthetic fixtures match source volumes and seat counts, with a different player distribution. Staging tests covered restore of explicit IDs, namesakes, leading zeros, unknown IDs, duplicate/correction, side order, invalid games, empty parser, expiry and date guards. Fixtures rolled back. No production deployment or full backup rehearsal.

## Statistics • 2026-12-14

Installed 02 on staging and passed the rollback suite before and after installation. Includes summary, singles, side B doubles, partner, H2H, date filters, empty profile, duplicate observation, conflicting revision, pending correction, review evidence, local ID, invalid deuce and idempotence. Staging contains no player data after tests. In production, read-only inventory found 1,291 local profiles, 2,335 numbered profiles and 33 results with multiple observation versions. Eligibility is deliberately narrower than activity counts.

## Ratings • 2026-12-14

Installed 03 on staging. Published Glickman reference case reproduced to 0.01 points (1464.05067, RD 151.51652, volatility 0.05999598). Passed singles, doubles, new and inactive players, volatility branches, same-week grouping, multiple weeks, identical replay, earlier exclusion changing later ratings, and empty rebuild. Timed a rollback rehearsal of the same SQL on 9,909 synthetic reviewed historical matches (28,964 seats, 27,460 player-periods). 6.31 s for full analytics refresh on this run. Keep the rebuild off the request path. No production analytics generated.

## Player API and scoring formats • 2026-12-14

Installed 04 and 05 on staging. Authenticated SQL role tests covered stats/H2H, ordered match scores, rating histories, invalid requests, stale and empty pages. Anonymous calls and direct private access were denied. Full snapshot replay with ordered scores took 6.71 s on synthetic data. Reran format, stats, rating and RPC suites after 05. Verified zero permanent fixture profiles, seats, snapshots and ratings, no cron jobs. No HTTP user session available to test the PostgREST gateway. No changes to production.

Read-only compatibility checks matched all 3,626 BCR ID shapes. The initial 21-only rule excluded every incoming result. The revised whole-match 15 or 21 rule and remaining incoming eligibility predicate matched 1,629 of 1,629 accepted incoming results with zero ambiguous groups at inspection. This is a count only. No production records were copied. Historical analytics await independent roster evidence. Do not infer coverage from the 8,280 linked historical keys.

## Étape 1/20 • 2026-12-14

Migration 06 installée en staging. Le schéma privé bcr_app contient 16 tables sous RLS et cinq vues avec les droits de l'appelant. Aucun nouvel endpoint. Acceptation explicite du contrat photographe sans approbation administrative. Aucun contrat commercial publié. La connexion fédérale reste à confirmer.

Création, retrait à vide et réinstallation testés en transaction. Le retrait sur données a été refusé. Tests 06 puis 04 réussis sur la migration installée. Contrôles manuels SQL confirmés après rollback, zéro compte, acceptation, profil ou média de test persistant. Production inchangée. Étape validée par le propriétaire.

## Étape 2/20 • 2026-12-14

[Authentification et rôles](docs/etape-02-auth.md). Migration 07 installée sur staging. Sept nouvelles RPC, deux tables privées, 18 tables bcr_app sous RLS au total. Installation, retrait vide, réinstallation et refus du retrait avec données testés en transaction. Suites SQL 07, 06 et 04 réussies sur staging installé. Aucun compte, session, rôle, preuve, contrat ni joueur de test persistant. Aucun cron. Dix tests Node avec le vrai SDK et des réponses simulées. Aucune modification de production.

Courriel et confirmation activés, connexions anonymes désactivées, sessions multiples permises. Google et Apple désactivés. Destination locale, aucune URL de retour autorisée. Modèles de courriels et contrat bilingues non publiés. Aucun test HTTP avec un vrai compte, aucun administrateur attribué. Vérifier les contrôles avant collecte et la politique de mots de passe côté fournisseur avant des inscriptions réelles. Pas d'accès confirmé au courriel fédéral ou à un fournisseur d'identité Badminton Canada. Le numéro d'un joueur ne suffit jamais pour lier un compte. L'étape 5 devra permettre une preuve indépendante.

Ne pas activer de fournisseur payant ni de synchronisation.

### Précision du propriétaire • 2026-12-14

[Décision pour l'étape 5](docs/etape-02-auth.md#association-directe-du-joueur). Association directe au compte athlète par nom complet et numéro de membre, exclusive à un seul courriel confirmé. Proposition de validation en tournoi ou par le club écartée. Aucune intégration officielle prévue. Le premier déclarant pourrait usurper une fiche. Définir la gestion des contestations avant le lancement. Règle documentée uniquement. Aucune modification du backend installé en staging. Étape 2 validée par le propriétaire.

## Étape 3/20 • Préparation du stockage • 2026-12-14

Contrôle en lecture seule du staging. Supabase Storage disponible, aucun bucket, objet ou règle d'accès sur storage.objects. Les tables media et media_players sont vides. Le tableau de bord indique le forfait Free et une limite fixe de 50 Mo par fichier. Le [forfait gratuit](https://supabase.com/pricing) inclut 1 Go de stockage de fichiers. Clarifier les besoins pour les matchs entiers et les originaux avant de développer. Aucun changement des paramètres, aucune activation ni migration de stockage.

## Étape 3/20 • Stockage en staging • 2026-12-14

[Guide des quatre routes](docs/etape-03-stockage.md). Conteneurs bcr-originals et bcr-previews créés via le tableau de bord, privés et sans versionnement. Migration 08 installée. Une politique INSERT sur Storage, 21 tables bcr_app sous RLS. Aucune vidéo source dans Storage. Aucun compte, objet, attribution, contrat ni fichier de test restant. Pas de cron.

Création, retrait sur base vide, réinstallation et refus de retrait avec données vérifiés en transaction. Suites 08, 07, 06 et 04 réussies. Dix tests Node réussis, dont serveur local et suppression partielle. Métadonnées positives et réponses du SDK simulées. Aucun test réel de transfert, de reprise TUS ou de signature fournisseur avec JWT. Le serveur HTTP est fourni, sans déploiement distant. Aucun secret ajouté. Le traitement de l'image et les filigranes restent à l'étape 7. Publication suspendue aux contrôles de consentement. Nettoyage manuel des réservations abandonnées. Étape 3 validée par le propriétaire.

## Étape 4/20 • Préparation de l'analytique d'utilisation • 2026-12-14

Contrôle limité au staging en lecture seule. Aucun compte BCR, rôle ou profil revendiqué en staging. Les dates de création des comptes existent. Le registre des joueurs et les événements de tournois ne mesurent pas l'utilisation de l'application. Pas encore de source d'activité applicative quotidienne ou d'abonnements. Préserver la différence entre une mesure nulle et une donnée indisponible. Les parcours d'association directe et d'abonnement restent respectivement aux étapes 5 et 18. Aucune collecte ajoutée.

## Étape 4/20 • 2026-12-14

[Guide d'analytique](docs/etape-04-analytique.md). Migration 09 installée sur staging. 23 tables bcr_app sous RLS. Quatre RPC de suivi et d'administration, une RPC privée de maintenance. Programme de mesure du serveur média désactivé par défaut. Aucun appel externe ajouté en staging, aucun cron, aucun changement de production.

Création, retrait à vide, réinstallation et refus de retrait avec historique testés en transaction. Suites SQL 09, volume 09, 07 et 08 réussies sur staging. Sur 20 000 lignes fictives de deux dates, le résumé a compté 10 000 ouvertures distinctes et 5 000 comptes engagés en sept jours. Une exécution SQL après installation a pris 46,10 ms et la table avec index occupait 3 833 856 octets. Ce relevé ponctuel ne mesure ni le réseau ni la charge concurrente. 16 tests Node réussis, dont l'intégration avec le serveur média. Aucune donnée de test persistante. Aucun essai HTTP avec JWT réel.

La conversion invitée est estimée par installation consentante, les abonnements payants restent indisponibles. Avant collecte réelle, intégrer le consentement côté client, activer la maintenance des expirations hors staging et vérifier la capacité. Étape 4 validée par le propriétaire.

## Étape 5/20 • Préparation des profils • 2026-12-14

Contrôle agrégé en production, transaction en lecture seule. Sur 3626 fiches du registre, 2335 ont un nom non vide et une clé de membre distincte au format attendu. Les 1291 autres ne disposent pas de cette clé. Ces volumes ne représentent ni des comptes ni des identités vérifiées. Aucune fiche copiée. Staging vide.

Conserver les règles d'association directe du [guide des comptes](docs/etape-02-auth.md#association-directe-du-joueur). La contrainte actuelle de player_claims exige une preuve pour le statut approved. Prévoir un état distinct pour une association déclarée, sans attestation fictive. Harmoniser la lecture du compte et les indicateurs de l'étape 4. Les choix de confidentialité et de traitement des exceptions restent à préciser. Aucun changement du schéma à cette étape de préparation.

## Étape 5/20 • Profils • 2026-12-15

[Guide des neuf RPC](docs/etape-05-profils.md). Migration 10 installée sur staging, aucun déploiement en production. Fiches sportives publiques et personnalisations séparées. Liaison par nom et numéro, état linked distinct de la revue approved. L'administrateur peut traiter les dossiers manuels et les contestations. Historique amateur distinct. Couverture ajoutée aux médias. Compte et métriques adaptés. Traitement des images et filigranes encore à réaliser.

Installation, retrait à vide, réinstallation et refus du retrait avec données vérifiés. Suite SQL 10 réussie, ainsi que les régressions 09, 08, 07, 06 et 04. Dix-sept tests Node locaux réussis. Les deux connexions de staging ont donné un seul titulaire, sans chevauchement réel des transactions via le connecteur. Test local sur deux connexions PostgreSQL 17 avec la fonction de liaison, les contraintes et des dépendances simulées. Blocage constaté via pg_blocking_pids, un seul titulaire après validation de la première transaction. Serveur temporaire retiré. Staging vidé des fixtures, aucun compte, session, profil, dossier ou fichier de test persistant. Aucun test HTTP de bout en bout avec de vrais identifiants. Le risque de première association abusive demeure.

Étape 5 validée par le propriétaire le 2026-12-15.

## Étape 6/20 • Photos • 2026-12-15

[Guide des huit RPC](docs/etape-06-photos.md). Migration 11 écrite et testée, **pas encore installée sur staging** faute d'accès au connecteur staging dans cette session. Aucun changement en production.

Le propriétaire a décidé que le photographe publie sans autorisation préalable, sous sa responsabilité contractuelle, y compris sur la fiche d'un mineur. Attribution manuelle de un à quatre joueurs, rencontre validée facultative, tournoi du calendrier collecté. Empreinte SHA-256 contre les doublons d'un même photographe, obligatoire au service média. Corrections tracées, retrait définitif d'un nom par le titulaire ou l'administrateur, suspension administrative. Publication en deux temps, la diffusion attend la variante filigranée de l'étape 7.

Essais sur une base PostgreSQL 16 locale jetable avec un simulacre minimal de Supabase, rejouant collecteurs, instantané 01-02 et migrations 01 à 10. Suites existantes 10, 09, volume 09, 08, 07, 06, 05, 04, 03 et 02 réussies avant et après 11. Suite 11 réussie. Installation, retrait à vide, réinstallation, refus d'une seconde installation et refus du retrait avec données vérifiés. 18 tests Node média et analytique et 10 tests Auth réussis. Aucun test HTTP réel, aucun test de volume des galeries. Le contrat photographe doit recevoir une clause sur le droit à l'image et une validation juridique.

Étape 6 validée par le propriétaire le 2026-12-15.

### Installation sur staging • 2026-12-15

Cible vérifiée par le connecteur Supabase : projet `tfhofsevbgrdeypryuqk` (BCR-staging, PostgreSQL 17.12). Production `lzqcugneykyvfzttbjdm` non touchée. Migration 11 appliquée sous le nom `bcr_media_attribution_v1`. Suite 11 réussie (`bcr_media_11 = OK`) puis annulée. Le premier passage avait échoué sur « galerie publique » : le connecteur envoie le script en un seul message, donc `statement_timestamp()` reste figé au début et la diffusion horodatée ensuite paraissait future. La suite recule désormais cette date d'une seconde. Aucun changement des fonctions. Contrôle après coup : zéro compte, photo, fiche ou contrat de test, lecture Storage réelle restaurée, 29 tables bcr_app sous RLS. Régressions 10 et 08 à rejouer avec l'étape 7.

La déclaration du photographe fournie par le propriétaire est intégrée telle quelle au [brouillon de contrat](docs/contrat-photographe-draft.md#déclaration-du-photographe--clause-de-responsabilité-sur-le-droit-à-limage), à valider juridiquement.

## Étape 7/20 • Traitement et filigrane des photos • 2026-12-15

[Guide](docs/etape-07-traitement.md). Migration 12 installée sur staging (`bcr_media_processing_v1`), production inchangée. Choix du propriétaire : badge « © Nom de crédit · BCR » semi-transparent en bas à droite, nom de crédit choisi par le photographe, vignette 480 px et grande version 2048 px filigranées, déclaration incluse dans le contrat accepté avant le premier dépôt.

Le service média décode réellement chaque original avec sharp 0.35.6 (gratuit), vérifie l'empreinte SHA-256, le format, les dimensions (100 px à 50 mégapixels), refuse les fichiers tronqués et animés, retire toutes les métadonnées (EXIF dont GPS, XMP, IPTC, ICC), redresse et produit du WebP sous 5 Mio. File en base avec bail de 10 minutes, cinq tentatives et refus tracé. Aucun cron : lancement après la confirmation et commande `node server.mjs process`. Trois RPC serveur, une RPC photographe, accès par taille, nouvel état `rejected`.

Staging : suites 12, 11, 10 et 08 réussies puis annulées. Seconde installation refusée, retrait refusé avec données, retrait à vide puis vérification de l'état de 11, le tout annulé. Après coup : zéro compte, photo, contrat, fiche ou objet Storage, lecture Storage réelle, 30 tables bcr_app sous RLS. Suites 08 et 11 ajustées pour choisir un nom de crédit et déclarer une vignette lorsque 12 est installée. 32 tests Node média et analytique réussis dont 11 avec de vraies images, plus les 10 tests Auth (orientation EXIF, ICC, badge localisé, fichiers piégés). Aucun traitement réel sur Storage ni test HTTP : le service n'est pas hébergé.

Révision du 2026-12-15 à la demande du propriétaire. Le badge nominatif est remplacé par le logo BCR seul, en blanc sans couleur et transparent, en bas à droite (fichier `backend/media/assets/bcr-watermark.png` tiré de l'icône officielle, aucune police requise). Les invités voient les photos publiées sans pouvoir les télécharger. Pas de galerie publique par photographe pour l'instant. Migration 13 installée sur staging (`bcr_media_public_v1`) : nouvelle RPC `bcr_media_public_v1` pour `anon`, et le dépôt n'exige plus de nom de crédit (table et RPC du nom conservées, rien n'est supprimé). Le service média accepte `bcr_media_url_v1` sans session, plafonné globalement par `BCR_GUEST_URLS_PER_MINUTE`.

Staging : suites 13 et 12 réussies puis annulées, seconde installation refusée, retrait de 13 vérifié puis annulé. Après coup : zéro compte, photo, contrat ou objet Storage, 13 toujours installée, toutes les tables bcr_app sous RLS. Les suites 08, 10 et 11 n'ont pas été rejouées : 13 ne fait qu'assouplir le dépôt et ajouter une fonction. 28 tests Node média et analytique et 10 tests Auth réussis, rendu du logo contrôlé visuellement sur fond clair et sombre. Limite : la passerelle doit encore limiter les invités par adresse IP.

Étape 7 validée par le propriétaire le 2026-12-15 (commit ea57a4a).

## Étape 8/20 • Matchs officiels • 2026-12-15

[Guide](docs/etape-08-matchs.md). Le propriétaire a écarté l'enregistrement de matchs par les joueurs : les matchs viennent uniquement de tournamentsoftware. Les matchs amateurs viendront d'un live filmé par un abonné, avec pointage automatique simple par IA, dans une section séparée et sans cote, dans une étape ultérieure. Aucun fournisseur vidéo engagé.

Migration 14 installée sur staging (`bcr_official_matches_v1`), production inchangée. Classement simple, double ou mixte à partir du libellé source (DM = double messieurs au Québec), avec contrôle du nombre de joueurs et classement manuel par l'administrateur. Nouvelle fiche de match publique. Matchs d'un joueur, rencontres d'un tournoi et recherche de tournois ouverts aux invités. Signalement d'erreur par le titulaire d'une fiche, file et décision de l'administrateur, sans modification des résultats. Deux tables privées sous RLS, 32 tables bcr_app sous RLS au total.

Staging : migration et suite 14 répétées en transaction puis annulées (`bcr_matches_14 = OK`), installation, puis régressions 04, 10 et 11 réussies sur l'état installé et annulées. Suites 04 et 11 adaptées à l'ouverture aux invités, sans changer leurs autres contrôles. Seconde installation refusée, retrait refusé avec données, retrait à vide vérifié (contrats de 04, 10 et 11 et droits restaurés) puis annulé. Après coup : zéro compte, fiche, réception, photo, objet Storage, signalement ou classement, aucun cron. Suites 12 et 13 non rejouées : 14 ne touche aucune fonction média. Aucun test HTTP. Les libellés réels de production n'ont pas été lus : classer les restes après la première collecte. L'outil de sécurité Supabase signale aussi `public.rls_auto_enable()` exécutable par anon, objet antérieur hors dépôt, traité à l'étape 9.

Étape 8 validée par le propriétaire le 2026-12-15 (commit 1892e7e). L'ancienne étape 9 (matchs de club et auto-déclarés) est abandonnée ; sa redéfinition est proposée au propriétaire, aucun code avant son accord.

## Étape 9/20 • Fiabilité des résultats et anti-abus • 2026-12-15

[Guide](docs/etape-09-fiabilite.md). Redéfinition validée par le propriétaire : l'ancienne étape 9 (matchs de club et auto-déclarés) est remplacée par la fiabilité des matchs tournamentsoftware et la protection contre les abus. Migration 15 installée sur staging (`bcr_reliability_v1`, puis correctifs `bcr_reliability_v1_alerts_fix` et `bcr_reliability_v1_held_fix`), production inchangée.

État public de chaque match (validé, correction en cours, en vérification, sans résultat, statut particulier) et état de collecte de chaque journée, sans nom ni numéro pour les matchs non validés et sans jamais « en direct ». Les signalements de l'étape 8 indiquent l'état de la source et une nouvelle version observée depuis. Échecs d'association tracés par compte, blocage à 5 par heure ou 20 par 24 heures, même avec les bons renseignements, examen manuel toujours possible. Alertes administrateur sur les fiches visées par plusieurs comptes ou déjà détenues. Suspension et rétablissement d'un compte avec motif et historique. Droit d'exécution de `public.rls_auto_enable()` retiré aux clients, déclencheur toujours actif.

Staging : suite 15 (63 contrôles) réussie puis annulée, suite 10 complète et parcours principal de 14 réussis sur l'état installé puis annulés. Seconde installation refusée, retrait refusé avec données, retrait à vide vérifié puis annulé. Après coup : zéro compte, fiche, observation, échec, suspension ou objet Storage, aucun cron, 34 tables bcr_app sous RLS. Constat : `bcr_stats.eligible_v1` retire déjà un match des statistiques dès qu'une version différente apparaît à la source, l'état `correction_pending` le rend visible. Aucun test HTTP.

Étape 9 validée par le propriétaire le 2026-12-15 (commit 78891cb), réglages d'association et limite des lectures invitées à la passerelle confirmés.

## Étape 10/20 • Cote BCR Glicko-2 v2 • 2026-12-15

[Guide](docs/etape-10-cotes.md). Choix du propriétaire : trois cotes (simple, double, mixte), force d'une paire égale à la moyenne des deux partenaires, statut provisoire sous 15 matchs par discipline avec le chiffre affiché, et seuls les tournois de Badminton Canada, Badminton Québec (ABC) et RSEQ comptent, par règle prudente et validation de l'administrateur. Migration 16 installée sur staging (`bcr_ratings_v2`, puis `bcr_ratings_v2_path_fix`), production inchangée.

La v1 reste calculée à l'identique et lisible par `bcr_ratings_v1`. La v2 devient la version publiée (vues `rating_history` et `ratings`, fiche publique, chronologie). Nouvelles RPC `bcr_ratings_v2`, `bcr_admin_rating_events_v1` et `bcr_admin_set_rating_event_v1`. Tournoi non reconnu ou libellé à classer : exclu de la v2 jusqu'à décision. Une table privée `rating_events` sous RLS, 35 tables bcr_app sous RLS.

Staging : suite 16 réussie puis annulée (règle, simple identique à la v1, mixte séparé, moyenne d'équipe vérifiée par calcul indépendant, provisoire, décisions, correction tardive, privilèges). Régressions 03, 04 et 10 réussies sur l'état installé puis annulées ; la suite 10 donne désormais un organisateur reconnu à son tournoi d'essai. Seconde installation refusée, retrait refusé avec décision, retrait à vide vérifié puis annulé. Après coup : zéro compte, fiche, réception, cote ou décision, aucun cron. Lecture des organisateurs réels de production refusée dans cette session : liste des tournois en attente à vérifier après la première collecte. Aucune calibration sur données réelles, aucun test HTTP.

Étape 10 validée par le propriétaire le 2026-12-15 (PR 1 fusionnée dans dev/backend, commit 8edd90f).

## Étape 11/20 • Classements BCR • 2026-12-15

[Guide](docs/etape-11-classements.md). Plan validé par le propriétaire avec toutes les recommandations, puis classements par ville retirés à sa demande : cinq listes (simple et double messieurs et dames, mixte) tirées de la cote v2, sexe déduit des tableaux genrés et de la classe ABC avec correction par l'administrateur, cotes provisoires et joueurs sans match reconnu depuis 12 mois écartés, province déclarée par un titulaire majeur sinon Québec pour un membre ABC, catégorie d'âge selon les tableaux joués dans les 12 derniers mois, lecture publique. Migration 17 installée sur staging (`bcr_rankings_v1`, puis `bcr_rankings_v1_gender_fix` et `bcr_rankings_v1_province_only`), production inchangée.

Calcul à l'actualisation des statistiques, jamais pendant une lecture, avec rang de la semaine précédente et mouvement. Trois RPC publiques (`bcr_rankings_v1`, `bcr_ranking_filters_v1`, `bcr_ranking_position_v1`) et deux RPC administrateur (`bcr_admin_ranking_genders_v1`, `bcr_admin_set_ranking_gender_v1`). Une table privée `ranking_genders` sous RLS (36 tables bcr_app sous RLS), trois tables bcr_stats sous RLS.

Staging : suite 17 réussie puis annulée, rejouée après le retrait des villes, après correction d'un défaut révélé par le premier passage (sexe nul sans classe ABC). Régression 16 réussie sur l'état installé puis annulée. Seconde installation refusée, retrait refusé avec décision, retrait à vide vérifié puis annulé. Mesure ponctuelle annulée sur 6 000 fiches fictives : calcul 5,4 s, lectures de 7 à 23 ms. Après coup : zéro compte, fiche, réception, cote, rang ou décision, aucun cron. Aucune donnée réelle ni test HTTP : sexes inconnus et catégories d'âge à mesurer après la première collecte.

Ajouts validés par le propriétaire le 2026-12-15 : l'app n'affiche que le classement BCR et celui de Badminton Canada (le classement ABC n'est plus affiché, ses résultats entrent dans la cote). Général BCR `OM` / `OW` (moyenne des cotes classées, par sexe), installé sur staging (`bcr_rankings_v1_overall`), suite 17 rejouée avec succès. Migration 18 installée sur staging (`bcr_national_ranking_v1`) : collecte hebdomadaire du classement national publié sur tournamentsoftware (autorisation du site confirmée par le propriétaire), une version par édition, refus et version précédente conservée en cas d'anomalie, lien vers la fiche BCR par numéro de membre et nom, RPC publique `bcr_national_rankings_v1` et champ `national` dans « Ma position ». Suite 18 réussie sur staging sans réseau puis annulée ; seconde installation refusée, retrait refusé avec données et retrait à vide vérifiés puis annulés ; staging vide après coup ; lecteur vérifié sur deux vraies pages du site. **Aucun cron créé.** Première collecte réelle depuis staging (accord du propriétaire), annulée : publiée, 2 005 entrées, édition 51-2026, toutes les pages lues. Le site bloque l'environnement de développement après quelques lectures mais répond à Supabase. Correctif `bcr_national_ranking_v1_reason` : un refus garde le message d'erreur d'origine. **Une collecte réelle est gardée sur staging** (choix du propriétaire, pour l'affichage dans l'app) : 2 005 entrées, édition 51-2026. Les gardes de toutes les suites acceptent des lectures `bc` ; la suite 18 les met de côté dans sa transaction. Étape 11 validée par le propriétaire le 2026-12-15 ; collecte hebdomadaire non programmée (pg_cron absent de staging, les gardes de test l'exigent). Suite 17 complète non rejouée après 18 : 18 ne fait qu'ajouter un champ à « Ma position », dont les contrôles de 17 sont des inclusions.

## Classement BCR rempli sur staging • 2026-12-16

[Guide](docs/historique-ts.md). À la demande du propriétaire, reprise des vrais matchs tournamentsoftware depuis le 1er septembre 2025, tournois de Badminton Canada (canadiens), Badminton Québec (ABC) et RSEQ seulement. Outil non numéroté `db/historique.sql` (le 19 est réservé à l'étape 12), installé sur staging, production inchangée. Les tournois « Badminton Canada International » à l'étranger sont exclus de la cote (`rating_body_rule` redéfinie).

Collecte : 72 recherches, 98 tournois reconnus, 198 journées lues sans erreur, une seconde entre deux pages, 26 013 matchs lus, 17 862 validés par le circuit existant, 2 670 fiches, 2 592 cotes v2, 530 joueurs classés (MS 275 au Canada). Classement ABC rechargé (886 lignes) pour la province et le sexe. Classements : `ages` matérialisée dans 17 (plus de 15 min → 11 s). Suite `historique` réussie sur staging puis annulée, sauf le dernier cas d'essai ([Q]) ajouté après la création d'un compte sur staging. Le staging n'est plus vide : les suites existantes doivent tourner sur une base locale jetable.

## Étape 12/20 • Chaîne de montage des shorts • 2026-12-16

[Guide](docs/etape-12-video.md). Plan présenté le 2026-12-15 ; le propriétaire a choisi les lives officiels sur YouTube (lecteur intégré dans l'app), les noms automatiques et le score saisi à la main, l'IA réservée au choix des meilleurs moments dans une étape à part, et accepté les recommandations A à E (fond flouté, 5 à 60 s, logo BCR, demandes système et administrateur, aucun extrait visible avant l'étape 17). Les conditions de YouTube interdisant de télécharger ses vidéos, les shorts sont tirés de la copie locale enregistrée par OBS, effacée au plus tard 72 h après sa déclaration.

Migration 19 installée sur staging (`bcr_video_clips_v1`) : conteneur privé `bcr-clips` (MP4 et WebP, 50 Mio), trois tables privées sous RLS (`video_limits`, `video_recordings`, `video_clips` ; 39 tables bcr_app sous RLS), quinze RPC (trois pour l'administrateur ou le service, quatre administrateur, huit service). Service média : module `video.mjs` (ffmpeg, 1080×1920 H.264, logo, aperçu WebP 540×960, aucune métadonnée), route d'aperçu administrateur `bcr_video_url_v1`, commandes `clips`, `sources` et `clips-cleanup`, jamais planifiées.

Staging : suite 19 réussie puis annulée avant l'installation (dans la même transaction que la migration) et après l'installation, sans toucher au compte réel apparu sur staging pendant l'étape ni aux données sportives chargées en parallèle. Retrait exécuté puis annulé sur l'état installé ; il exige `storage.allow_delete_query` limité à la transaction pour retirer le conteneur vide. Node : 35 tests réussis (dont 6 vidéo sur de vraies vidéos de synthèse et 1 route d'aperçu). Aucun enregistrement, extrait ni fichier conservé. Production inchangée.

Non vérifié : aucun vrai match filmé, service média non hébergé, aucun dépôt réel dans Storage depuis le service, copie du fichier OBS vers la machine de traitement à organiser.

Étape 12 validée par le propriétaire le 2026-12-15 à 22 h 22, heure de Montréal (PR 5, fusionnée dans dev/backend le même soir après les PR 3 et 6, à sa demande).

## Recherche des fiches par mots • 2026-12-16

À la demande du propriétaire, `bcr_find_profiles_v1` cherche chaque mot au début d'un mot du nom, dans n'importe quel ordre, accents et traits d'union ignorés (avant : début du nom complet seulement, « normandin » ne trouvait rien). Fichier 10 mis à jour, installé sur staging (`bcr_profiles_v1_search_words`). Suite `db/tests/recherche.sql` réussie sur staging puis annulée ; suite 10 complète non rejouée (staging rempli, un compte existe). Même correctif dans la reprise : un identifiant local (club, école) ne bloque plus le numéro provincial du même joueur (`bcr_historique_ts_rapprocher_local_ids`) : 2 756 fiches, 612 joueurs classés.

## Étape 13/20 • Moments forts • 2026-12-16

[Guide](docs/etape-13-moments-forts.md). Plan validé par le propriétaire avec les recommandations A à E : attribution automatique depuis le match tournamentsoftware lié à l'enregistrement (1 à 4 joueurs, côtés conservés), correction par l'administrateur, retrait de son nom par le titulaire sans réattribution possible ; candidats déposés par la future IA (clé de service) à approuver ou écarter, moments de l'administrateur approuvés directement ; lecture publique vide tant que le consentement à l'image (étape 17) n'existe pas ; six types bilingues, titre généré, légende facultative ; aucune publication Instagram.

Migration 20 installée sur staging (`bcr_highlights_v1`), production inchangée. Quatre tables privées sous RLS (`highlights`, `highlight_players`, `highlight_tag_blocks`, `highlight_log` ; 43 tables bcr_app sous RLS), huit RPC : trois lectures ouvertes aux invités (`bcr_highlights_v1` avec curseur pour l'accueil, la fiche joueur, le tournoi et le match, `bcr_highlight_v1`, `bcr_highlight_access_v1`), le dépôt (administrateur ou service), quatre fonctions d'administration et de retrait. Porte unique `bcr_app.highlight_consented`, qui renvoie toujours `false` et sera remplacée à l'étape 17. Service média : route `bcr_highlight_url_v1` (invités compris, lien signé de 60 s sur `bcr-clips`, plafond invité partagé avec les photos).

Staging : suite 20 réussie dans la même transaction que la migration puis annulée, installation, version abrégée de la suite et retrait vérifiés sur l'état installé puis annulés. Fixtures fictives seulement, compte réel et données sportives non touchés. Après coup : zéro moment fort, extrait, fixture ou compte de test, lecture Storage réelle, aucun cron. 37 tests Node réussis. Suite 19 complète non rejouée (20 n'ajoute qu'une clé étrangère en cascade, purge rejouée par la suite 20). Aucun vrai extrait ni test HTTP.

Étape 13 validée par le propriétaire le 2026-12-15 à 22 h 49, heure de Montréal (PR 9, fusionnée dans dev/backend à sa demande).

## Divisions et jalons de la cote BCR • 2026-12-16

[Guide](docs/divisions.md). Plan validé par le propriétaire avec le tampon de descente de 25 points : Divisions v1 (Bronze < 1400, Argent, Or 1550, Platine 1700, Diamant 1850, Élite ≥ 2000) par discipline, sur la cote v2 arrondie, aucune division sous 15 matchs, noms dans une table, pas de division sur le Général BCR. Jalons : première division, promotion, record personnel, top 100 / 50 / 10 / N° 1 au Canada. Migration 22 (21 réservée aux notifications, numérotation convenue avec ce fil).

Staging : migration et suite 22 exécutées dans une même transaction puis annulées, toutes les vérifications réussies (règle du tampon, arrondi au seuil, aucune division sous 15 matchs, correction tardive qui déplace les jalons, rejeu idempotent, jalons de rang sans doublon, fiche masquée, refus, privilèges, renommage, garde des paliers incohérents). Sur les vraies cotes du staging, l'installation calcule 6 440 semaines de division et 4 027 jalons (805 de rang, 353 promotions, 1 604 records). Seuils contrôlés sur 491 joueurs en simple, 492 en double, 282 en mixte (voir le guide). Installée sur staging le 2026-12-16 avec l'accord du propriétaire (`bcr_divisions_v1`) : 6 440 semaines de division, 4 027 jalons, aucune table bcr_app ou bcr_stats sans RLS. Actualisation des divisions seule : 612 ms sur les données réelles. Sur l'état installé, en transaction annulée : garde du retrait vérifiée (refus avec jalons de rang), puis retrait des objets de 22 et restauration de l'actualisation de 17 sans dépendance restante. Échelle actuelle en simple : 69 Bronze, 111 Argent, 162 Or, 97 Platine, 39 Diamant, 13 Élite. Noms des divisions (métaux) confirmés par le propriétaire le 2026-12-16. Aucun test HTTP. Production inchangée.

## Étape 14/20 • Notifications • 2026-12-16

[Guide](docs/etape-14-notifications.md). Plan validé par le propriétaire avec toutes les recommandations : seul le titulaire de la fiche est prévenu ; événements retenus : photo publiée où il est identifié (regroupées par heure), moment fort diffusé (muet jusqu'à l'étape 17), changement de cote après une actualisation (une seule notification), décision sur un signalement de match ou un dossier d'association ; push direct par APNs sans Firebase ; courriel par un pilote journal, coupé par défaut, choisi par catégorie, avec lien de désabonnement (LCAP) ; aucun push entre 22 h et 8 h, heure de Montréal ; aucun nom d'une autre personne ni lieu dans les textes.

Migration 21 (`bcr_notifications_v1`) : neuf tables privées sous RLS sans droit client (52 tables bcr_app sous RLS), sept déclencheurs dont les erreurs sont journalisées sans bloquer l'action d'origine, onze RPC (six pour le compte, désabonnement ouvert aux invités, trois pour le service, `bcr_notify_ratings_v1` pour l'administrateur ou le service). Service média : module `notify.mjs` (APNs HTTP/2, jeton ES256, pilote courriel journal) et commandes `notify` et `notify-cleanup`, jamais planifiées. Aucune fonction des migrations précédentes ni de la migration 22 modifiée.

Staging : suite 21 complète réussie dans la même transaction que la migration, puis annulée ; elle a révélé et fait corriger un lot d'envois mal formé (appareils ajoutés comme élément séparé). Fixtures fictives seulement, compte réel et données sportives non touchés. Node : 46 tests réussis, dont 9 pour les notifications avec un faux serveur Apple local. Production inchangée, aucun cron, aucun fournisseur activé, aucun coût.

Installée ensuite sur staging le 2026-12-16 à 14 h, heure de Montréal (`bcr_notifications_v1`) : 9 tables sous RLS, 52 tables bcr_app sous RLS et aucune sans, 7 déclencheurs, 11 RPC, aucun droit sur le schéma privé pour anon ou authenticated, file d'envoi refusée aux clients, zéro notification, appareil ou envoi.

Non vérifié : aucun push réel (compte Apple Developer et clé .p8 absents), aucun courriel réel, aucun test HTTP avec un vrai compte.

Étape 14 validée par le propriétaire le 2026-12-16 à 14 h 12, heure de Montréal (PR 12, fusionnée dans dev/backend à sa demande).

## Étape 15/20 • Joueurs favoris et partage • 2026-12-16

[Guide](docs/etape-15-favoris.md). Le propriétaire a écarté le fil d'actualité, les J'aime et les commentaires. Retenu : tout compte (joueur, parent, entraîneur, photographe) met des fiches en favori ; les favoris s'affichent dans « Trouve un joueur » ; les tournois du joueur puis ceux de ses favoris passent en tête s'ils sont en cours ou terminés depuis 14 jours au plus (fenêtre validée) ; une carte publique sert au partage Instagram, dessiné par l'app.

Migration 23 (`bcr_favorites_v1`) installée sur staging le 2026-12-16 : table privée `favorite_requests` sous RLS (53 tables bcr_app, toutes sous RLS), cinq RPC (`bcr_favorite_set_v1`, `bcr_favorites_v1`, `bcr_favorite_state_v1` pour les sessions ; `bcr_find_events_v2` et `bcr_profile_card_v1` ouvertes aux invités). Correctif de `bcr_app.can_follow` (étape 1), qui refusait toute fiche sans réglage public explicite : il suit maintenant le répertoire public de l'étape 5. Suite 06 adaptée (non rejouée : elle exige un staging vide). `bcr_find_events_v1`, `bcr_profile_v1` et `bcr_ranking_position_v1` ne sont pas modifiées ; la migration 22 (PR 11) n'est pas touchée.

Staging : suite 23 réussie dans la même transaction que la migration puis après l'installation, chaque fois annulée ; retrait protégé vérifié (refus avec un favori, retrait à vide, règle de 06 restaurée), annulé. Mesure avec 500 favoris sur les données réelles de staging : tournois 72 ms, liste 16 ms, carte 17 à 21 ms à chaud. Après coup : 0 favori, aucun compte de test. Production inchangée, aucun cron, aucun coût.

Limite : sans collecte des inscriptions, un tournoi n'est reconnu qu'à partir d'un match publié du joueur. Non vérifié : appel HTTP avec un vrai JWT, rendu et envoi réel vers Instagram (côté app).

Étape validée par le propriétaire le 2026-12-17 (PR 13).

## Annonces « à la une » de l'accueil • 2026-12-17

[Guide](docs/annonces-accueil.md). Demande du propriétaire, hors numérotation des étapes : publier des actualités sur l'accueil après le lancement. Choix du propriétaire : annonces gérées dans BCR par l'administrateur, sans publication par les utilisateurs ni notification push. L'ancienne route `/news` de `api/main.py` n'est pas reprise.

Migration 27 (`bcr_announcements_v1`, puis `bcr_announcements_v1_now` : « maintenant » pris à l'heure de la demande) installée sur staging le 2026-12-17. Numéro 27 convenu avec le fil de l'étape 16 (22 à 26 pris, 16 prendra 28). Deux tables privées sous RLS (`announcements`, `announcement_log` ; 56 tables bcr_app sur staging, toutes sous RLS). RPC `bcr_home_announcements_v1` (invités et sessions) ; `bcr_admin_announcements_v1`, `bcr_admin_announcement_save_v1`, `bcr_admin_announcement_state_v1`, `bcr_admin_announcement_log_v1` (administrateur). Fonctions internes `bcr_app.announcement_save` et `bcr_app.announcement_state` fermées aux clients, utilisables depuis l'éditeur SQL. Aucune fonction ni table existante modifiée.

Staging : suite 27 réussie après installation, annulée ; retrait protégé vérifié à vide, annulé ; lecture de l'accueil 4,9 ms avec 2 000 annonces (annulé). Après coup : 0 annonce, aucun compte de test, aucun administrateur. Avertissements Supabase identiques aux autres RPC (SECURITY DEFINER voulu, RLS sans politique voulue). Production inchangée, aucun cron, aucun coût.

Non vérifié : appel HTTP avec un vrai JWT administrateur (aucun administrateur sur staging) ; affichage dans l'app (carrousel et écran d'administration à faire côté frontend).

## Carte de partage : libellé du meilleur classement • 2026-12-17

Groupe C de TASKS.md, demandé par le propriétaire : le texte de la carte doit décrire le vrai meilleur classement (exemple signalé : « #1 aux Cabanes » au lieu de « #1 au Québec »). Le texte « aux Cabanes » ne vient pas du backend : aucune donnée « Cabanes » sur staging, et la carte de 23 ne renvoyait que des rangs du Canada sans libellé. L'app iPhone en cours (PR 15 et 18) affiche « Rang BCR au Canada » au-dessus du plus petit rang canadien.

Migration 29 (`bcr_profile_card_headline_v1`) installée sur staging : `bcr_profile_card_v1` renvoie `headline` avec le meilleur rang (BCR Canada ou province, toutes catégories ou âge, et Badminton Canada), sa portée et des libellés français et anglais prêts à afficher. Exemple réel : Yanqing Wang obtient « #1 au Canada · Simple messieurs · Classement BCR » (il est aussi #1 au Québec ; à rang égal, le Canada l'emporte).

Staging : suite 29 réussie dans la même transaction que la migration (après correction de deux attentes du test lui-même), puis après l'installation ; retrait vérifié (carte de 23 rétablie à l'identique, empreinte du corps égale) puis annulé. Sur 300 fiches réelles : 109 ont un libellé, dont 25 provinciaux, 41 par catégorie d'âge et 55 Badminton Canada. Production inchangée, aucun cron, aucun coût.

Reste côté app : afficher `headline.label` et `headline.detail` sur la story au lieu de « Rang BCR au Canada ». Non vérifié : appel HTTP réel.

## Administrateurs • 2026-12-17

À la demande du propriétaire : son compte de test staging (makebettertrade) a reçu le rôle `admin` en plus de joueur et parent. Migration 30 (`bcr_admins_v1`, installée sur staging) : retrait de l'index `single_launch_admin` de 07 pour permettre un second administrateur (njeannicolas, à activer dès que ce compte existera sur staging). Aucune fonction ne lit l'administrateur comme valeur unique. Retrait protégé : refusé s'il y a plus d'un administrateur. Attention : les suites 23 et 27 (et d'autres) exigent un staging sans administrateur ; retirer le rôle le temps de les rejouer.

## Classements des doubles et du mixte par paires • 2026-12-20

Demande du propriétaire. [Guide](docs/classements-paires.md). Migration 42 (`bcr_pair_rankings_v1`) installée sur staging : en MD, WD et XD chaque rang est une paire (deux partenaires établis et actifs, au moins un match reconnu ensemble dans les 12 mois, cote = moyenne des deux), simple et Général inchangés. Table privée `bcr_stats.ranking_pairs_v1` (matchs ensemble par semaine) sous RLS, colonne `partner` dans `rankings_v1`, jalons de rang pour le partenaire. Contrats compatibles : `players`, `kind`, `entry`, `partner`, état `no_ranked_pair`. Dépend de 22 (divisions, PR 11, fusionnée le 2026-12-20).

Staging : suite 42 réussie deux fois, dans la transaction de la migration (avec comparaison : simple et Général identiques à 17 le même jour) puis sur l'état installé, chaque fois annulée. Contrôles : forme des listes, règles de chaque paire, aucune paire admissible perdue, province et âge, rejeu identique, contraintes, lecture invité, « Ma position », jalons idempotents, droits. Carte de partage vérifiée sur le n° 1 du mixte. Classements recalculés au 2026-12-20 (comparaison au 2026-12-13). Production inchangée, aucun cron, aucun coût.

Non vérifié : le retrait (testé dans une transaction, mais la question de confirmation de Supabase est restée sans réponse : rien n'a été exécuté) ; appel HTTP réel ; affichage dans l'app.

## Changements faits hors dépôt, rendus officiels • 2026-12-20

[Guide](docs/changements-hors-depot-2026-12.md). Du 17 au 19 décembre, le propriétaire a fait appliquer sur staging, avec un autre assistant, six migrations et une fonction Edge, sans commit. À sa demande, elles sont versées telles quelles dans `dev/backend` : 31 liaison avec l'ordre ABC « Nom, Prénom », 32 accès à l'offre analyste (analyse de partie par IA, payante, essai gratuit, ni IA ni paiement branchés), 33 photo des annonces, 34 publication d'un moment fort par un administrateur qui atteste les droits, 35 édition d'un moment fort, 36 `pg_cron` sur staging avec la tâche quotidienne des tournois à venir (10 h 40 UTC). Fonction Edge `bcr-media` (import vidéo et liens signés de 60 s, staging seulement).

Vérifié le 2026-12-20 : SQL des fichiers identique à l'octet près à l'historique de staging (9 tests Node) ; 15 contrôles en lecture seule sur staging réussis (empreintes des fonctions, droits, RLS des tables bcr_app, schéma privé fermé, tâche cron unique et active). Staging : 2 comptes administrateurs, 1 compte analyste, 1 annonce publiée sans photo, 0 moment fort, 0 extrait. Cron : une exécution réussie le 2026-12-19. Production inchangée (5 tâches bcr-*, pas de schéma bcr_app). Aucun coût.

Non vérifié : suites comportementales de 31 à 35, retraits, appel HTTP réel à `bcr-media`, affichage côté app.

## Étape 16/20 • Outils des photographes • 2026-12-17

[Guide](docs/etape-16-photographes.md). Plan validé par le propriétaire sans les parents (étape 17). Migration 28 (`bcr_photo_tools_v1`) installée sur staging le 2026-12-17, puis deux correctifs de `bcr_event_matches_v2` (`bcr_photo_tools_v1_matches_fast`, `bcr_photo_tools_v1_matches_discipline`) ; le fichier contient l'état final. Numéro 28 choisi car 22 à 27 sont pris ou réservés par d'autres travaux (divisions, favoris, face-à-face, avatars, circuits, tournois à venir, annonces). Quatre tables privées sous RLS (60 tables bcr_app, toutes sous RLS), douze RPC pour les sessions, service média étendu (`POST /bcr_photo_session_reserve_v1`).

Staging : suite 28 réussie dans une transaction annulée (droits, séances, lot avec doublon et lots invalides, recherche, lots d'attribution et de publication, retrait avec masquage d'un mineur, annulation, refus, acceptation, notifications, plafond quotidien, purge en cascade). La vérification d'égalité avec v1 a été jouée à part (retirée de la suite le 2026-12-27 : elle l'arrêtait sur un refus de droits). `bcr_event_matches_v2` sans recherche identique à v1 sur les cinq plus gros tournois (deux pages) et avec filtre de jour ; recherche sur le plus gros tournoi (2 432 places) en 10 ms environ, contre 200 ms avant correctif. Retrait protégé vérifié : refus avec une séance ; retrait à vide rendant `notification_text`, `bcr_media_upload_v1`, `bcr_media_publish_v1` et `bcr_media_ready_v1` identiques (md5) à l'état d'avant 28, annulé. Après coup : un administrateur, aucune séance, demande, photo ni compte de test. Node : `media.test.mjs` 24/24, `npm test` 49/49. Production inchangée, aucun cron, aucun coût.

Non vérifié : suites 11 à 13 (elles exigent un staging vide), appel HTTP avec un vrai JWT, transfert TUS réel d'un lot vers Storage.

Étape validée par le propriétaire le 2026-12-20 (PR 22).

## Taxes incluses dans les tarifs de BCR • 2026-12-22

Décision de JN. [Guide](docs/taxes-bcr.md). Aucun prix, code ni contrat changé. Le calcul des taxes en plus, préparé le même jour, a été retiré avant fusion et n'a jamais été installé. Aucun coût.

Constat au même moment, en lecture seule : compte Stripe live activé (paiements et virements permis, virements manuels). le formulaire de Stripe sur le modèle d'affaires est envoyé, réponse attendue (échéance du 2027-01-05). Les trois secrets ont été posés par JN à 18 h 01 UTC : `bcr-stripe` et `bcr-web` ne répondent plus 503. Aucune vente réelle encore. Défaut connu : un achat d'invité ne relit pas l'abonnement Pro, donc un photographe renouvelé peut payer 11 % jusqu'à sa prochaine visite.

## Site web d'administration • 2026-12-20

[Guide](docs/site-admin.md). Demande du propriétaire : contrôler l'app depuis un site web séparé et retirer l'administration de l'app iPhone (le compte reste administrateur en base et s'utilise comme athlète dans l'app ; le retrait des écrans se fait dans le fil iPhone). Hébergement choisi : Cloudflare Pages + Cloudflare Access, gratuits. Site `admin-web/` (React, TypeScript, Vite) : connexion, 2FA TOTP, tableau de bord, courtes vidéos (import, attribution, publication avec attestation des droits), annonces, fiches et usurpation, signalements, photos, comptes, réglages sportifs, santé de la collecte, journal des actions, section Journal BCR en attente de son backend.

Migration 38 (`bcr_admin_mfa_v1`) installée sur staging : `bcr_app.usage_admin()` exige une session `aal2`, donc toute l'administration exige la 2FA ; une session de l'app (`aal1`) n'a plus aucun droit administrateur. Nouvelle RPC `bcr_admin_session_v1`. Migration 39 (`bcr_admin_console_v1`) installée : `bcr_admin_accounts_v1`, `bcr_admin_activity_v1`, `bcr_admin_collection_health_v1`, lecture seule. Fonction Edge `bcr-media` version 4 : CORS limité à `http://localhost:5173`, `https://bcr.makebettertrade.workers.dev` (site déployé sur le Worker Cloudflare `bcr`) et `BCR_ADMIN_ORIGINS` (non définie). Suites SQL existantes : JWT de test avec `aal2`.

Staging : suite 38-39 réussie dans la transaction des migrations puis après installation, annulée ; mesure ponctuelle des trois lectures de 39 : 80 ms ensemble. Après coup : aucun compte de test, 2 administrateurs, 0 facteur 2FA. `npm test` 25/25, `npm run build` réussi. Production inchangée, aucun cron, aucun coût.

Non vérifié : connexion réelle avec 2FA et écrans dans un navigateur, import vidéo réel, préflight CORS réel (environnement sans accès à `supabase.co`), aperçu des photos (service média Node non hébergé). Site pas encore en ligne : compte Cloudflare à créer par le propriétaire.

## Live YouTube et tableau de score • 2026-12-20

Demande du propriétaire : contrôler le live depuis le site admin (noms, score, logo) ; diffusion sur la chaîne YouTube de BCR avec OBS (choix du propriétaire), vidéo retransmise dans l'app. Migration 40 (`bcr_live_v1`) installée sur staging. Site : section « Live YouTube » (préparer, démarrer, +1 / −1, service, annuler, masquer le tableau, terminer) et page publique `/overlay` (tableau transparent pour OBS, relecture toutes les 1,5 s). Icône officielle de l'app à gauche du tableau (`admin-web/public/bcr-icon.png`) ; filigrane blanc transparent en bas à droite, même logo que les photos (`admin-web/public/bcr-watermark.png`).

Tests : suite 40 réussie sur staging dans la transaction de la migration, annulée ; après installation, `bcr_live_v1` renvoie `live: null`, 0 ligne. `npm test` 34/34 (règles de score et liens YouTube), build réussi, rendu du tableau vérifié en navigateur (fond transparent). Non vérifié : OBS réel, connexion admin réelle, lecture dans l'app (à faire dans le fil iPhone avec `bcr_live_v1`).

## Fiche de tournoi et tableaux • 2026-12-20

Groupe A de TASKS.md, go du propriétaire le 2026-12-20. [Guide](docs/tournois-tableaux.md). Migration 37 (`bcr_event_draws_v1`) installée sur staging : `bcr_event_v1` (infos, état, liens tournamentsoftware, tableaux avec tours et vainqueurs) et `bcr_event_draw_v1` (rencontres validées d'un tableau, tour par tour). La fiche joueur mène déjà au tournoi et au tableau par `tournament` et `discipline` de la chronologie. Sans match validé, `has_draws:false` et le lien Badminton Canada.

Staging : suite 37 réussie dans la même transaction que la migration puis après l'installation ; retrait vérifié puis annulé. Première version trop lente (750 ms sur le plus gros tournoi), réécrite avant l'installation : 79 ms pour la fiche, 58 ms pour le plus gros tableau. Avertissements Supabase identiques aux autres lectures publiques. Production inchangée, aucun cron, aucun coût.

Non vérifié : appel HTTP réel ; liens tournamentsoftware (le site répond 404 au conteneur de travail) ; affichage dans l'app. Seuls les matchs validés apparaissent : 55 tournois sur 863 en ont sur staging.

## Collecte en direct des tournois principaux • 2026-12-20

Demande du propriétaire : l'ABC 4 en cours affichait « Aucun match publié dans BCR » ; publier les matchs des seuls tournois principaux. [Guide](docs/tournois-tableaux.md#collecte-en-direct-des-tournois-principaux-migration-43). Cause : staging n'avait aucune lecture en direct des journées de tournoi (calendrier badminton.ca vide, pas de tâche `bcr-matchs-ca`, reprise de l'historique arrêtée le 16 décembre).

Migration 43 installée sur staging (`bcr_main_live_collection_v1`, tâches par `bcr_main_live_collection_v1_cron`) : `bcr_actif.collecter_principaux()` lit une journée par minute des tournois de l'onglet « Principaux » (circuit ABC, Badminton Canada, RSEQ universitaire), par le circuit existant `publier` sans règle assouplie ; `bcr_stats.refresh_if_new_v1()` n'actualise les statistiques que si un match a été validé. Tâches pg_cron : lecture chaque minute, `rapprocher()` toutes les 5 minutes, statistiques toutes les 15 minutes. Aucune fonction existante modifiée. Production inchangée, aucun coût.

Staging : suite 43 réussie avec la migration dans la même transaction, annulée. Premier passage réel sur l'ABC 4 : 489 rencontres lues sur trois journées, 375 intégrées, 96 en attente d'identité, 18 statuts spéciaux ; premier `rapprocher()` : 21 fiches créées, 65 rencontres validées de plus.

Première actualisation planifiée (16 h 30 UTC) : 95 s, l'ABC 4 a ensuite 108 tableaux avec les noms (`bcr_event_v1`). Non vérifié : tenue sur une journée complète de tournoi (rythme, erreurs).

Validé par le propriétaire le 2026-12-20 à 14 h 20, heure de Montréal (PR 31, fusionnée dans dev/backend à sa demande).

## Fusion des PR en attente • 2026-12-20

À la demande du propriétaire : PR 11 (divisions, 22), 29 (paires, 42), 24 (suite 33) et 27 (site admin, 38 à 40) fusionnées dans `dev/backend`, conflits de documentation résolus en gardant les deux côtés. Le SQL des migrations 23 (face-à-face), 24, 25, 26 et 41, écrit avec l'app et resté sur `dev/frontend`, est versé dans `dev/backend` tel quel. Vérifié sur staging : toutes ces migrations figurent dans `supabase_migrations.schema_migrations`, `bcr_head_to_head_v1` compte le simple seulement et `valid_profile_patch` accepte `idol`. Aucune migration rejouée, production inchangée.

## Journal BCR v1 • 2026-12-20

Demande du propriétaire : « faisons le journal et pouvoir l'éditer sur le site admin ». [Guide](docs/journal-bcr.md). Migration 44 installée sur staging (`bcr_journal_v1`, puis `bcr_journal_v1_rankings`) : éditions mensuelles générées sur les données validées puis figées (classements, mentions, moments forts), édition par l'administrateur 2FA (titre, introduction, couverture, masqués, légendes, heure de parution), programmation, retrait, historique ; lectures publiques pour l'accueil (compte à rebours), l'édition, l'archive, le badge du profil et « Ton mois en chiffres ». Site admin : section « Journal BCR » branchée.

Tests : suite 44 réussie sur staging après installation, annulée (droits, 2FA, génération de novembre 2026, conflits, champs invalides, aperçu, programmation, parution, gel, retrait, historique) ; génération 0,6 s (première version des classements 8,3 s, réécrite en une requête, contenu identique vérifié). Compilation de la migration et du retrait vérifiée sur un PostgreSQL 16 local. `npm test` 50/50, build réussi. Avertissements Supabase identiques aux autres RPC. Aucune édition créée sur staging, aucun cron, aucun coût, production inchangée.

Non vérifié : retrait sur staging (contrôle interrompu, à refaire), écran du site dans un navigateur avec une vraie session 2FA, écrans de l'app (fil iPhone). Notifications de parution, votes, commandites et cartes Story non faits.

## Notifications du Journal • 2026-12-20

Accord du propriétaire (« oui ») : PR 35 fusionnée et notifications « Tu es dans le Journal » ajoutées. Migration 45 installée sur staging (`bcr_journal_notifications_v1`) : catégorie `journal`, tâche pg_cron `bcr-staging-journal` (toutes les 5 minutes), présents dans l'édition notifiés dès la parution, tous les autres comptes 15 minutes plus tard, une fois par mois et par compte. Site admin : état des envois sous chaque édition.

Tests : suite 45 réussie sur staging avec la migration dans la même transaction, puis après installation (annulées). `npm test` 54/54, build réussi. Aucune édition ni notification réelle créée, aucun coût, production inchangée. Non vérifié : retrait de 45 sur staging (non lancé, script symétrique), envoi push réel (service Node et APNs), affichage dans l'app.

## Mes tournois (groupe B) • 2026-12-20

PR 36 (notifications du Journal) fusionnée sur l'accord du propriétaire. Groupe B : le propriétaire a choisi le bouton « J'y participe » plutôt que la collecte des inscriptions. Migration 46 installée sur staging (`bcr_event_plans_v1`) : enregistrement par le joueur, rappel sur l'accueil jusqu'à la fin du tournoi, plus les tournois en cours où une de ses fiches a un match publié. [Guide](docs/mes-tournois.md).

Tests : suite 46 réussie sur staging dans la transaction de la migration (deux contrôles du test corrigés : même instantané dans une seule requête, code du compte suspendu), puis après installation, annulée ; accueil 4 ms. Retrait vérifié sur PostgreSQL 16 local. Non vérifié : plafond de 50 (4 tournois à venir sur staging), écrans de l'app. Production inchangée, aucun coût.

## BCR Photos : vente sans filigrane avec Stripe Connect • 2026-12-21

Demande du propriétaire : « connectons le Stripe sur BCR Photos… je veux que ce soit les photographes qui paient Stripe ». Elle remplace, pour la vente des photos, la règle « l'achat sans filigrane viendra après le lancement ». Choix du propriétaire : prix fixé par le photographe (3 $ à 100 $ CA), commission BCR de 10 %. [Guide](docs/bcr-photos-stripe.md).

Migration 47 installée sur staging (`bcr_photo_sales_v1`) : comptes Stripe des photographes, prix, commandes figées, événements Stripe idempotents, téléchargement réservé à l'acheteur payé. Fonction Edge `bcr-stripe` v1 déployée sur staging (inscription Stripe hébergée, Checkout en charge directe avec `application_fee_amount`, webhook signé). Accounts v2 avec `fees_collector` et `losses_collector` à `stripe` : frais, remboursements et litiges à la charge du photographe. Service média : route `bcr_photo_download_v1`, JPEG pleine définition sans logo ni métadonnées, rendu à la demande, rien de stocké. Ajout de la clause 7 (vente) au brouillon de contrat.

Tests : suite 47 sur staging en transaction annulée, 69 contrôles, aucun échec. Retrait vérifié sur staging puis annulé. `bcr-stripe` 13/13 (Node, Stripe et Supabase simulés). Service média 52/52.

Non vérifié : aucun appel réel à Stripe. La clé secrète de test n'est pas encore posée par le propriétaire, et le conteneur de travail ne joint pas `api.stripe.com`. Le connecteur Stripe ne voit que le compte live BCR, auquel rien n'a été fait. La clé publique fournie appartient à un autre compte de test. Pas d'essai de bout en bout ni de webhook réel. Pages de retour à créer. Production inchangée, aucun coût.

Mise à jour : le connecteur Stripe voit le bac à sable de BCR (Connect déjà actif). Claude y a créé le webhook Connect et la destination d'événements v2 vers `bcr-stripe` (identifiants dans le [guide](docs/bcr-photos-stripe.md)). `bcr-stripe` v3 déployée : elle lit `STRIPE_WEBHOOK_SECRET` et `STRIPE_WEBHOOK_SECRET_V2`. Supabase a suspendu l'enregistrement de secrets par outil : le propriétaire pose lui-même les deux secrets des webhooks et vérifie `STRIPE_SECRET_KEY`. Essai de bout en bout ensuite. `bcr-stripe` v6 : journal `bcr.stripe.configuration` qui nomme le réglage fautif sans sa valeur. Premier essai : la fonction refuse de démarrer, car `STRIPE_SECRET_KEY` sur staging est une clé **live**. Le garde-fou a fonctionné : aucun appel à Stripe. Le propriétaire doit la remplacer par la clé `sk_test_` du bac à sable. Clé remplacée : la fonction démarre (webhook à signature fausse refusé en 400). Essai sur staging avec un photographe et un acheteur fictifs (`e2e-stripe-1/2@example.invalid`, contrat `e2e-stripe`, photo à 15 $, mot de passe aléatoire gardé dans la table privée `bcr_app.e2e_stripe_secret`, tout à supprimer après l'essai). Compte connecté créé (`acct_1Uov4GDo8zxXUOs4`) ; l'événement v2 des comptes est arrivé signé et a mis staging à jour. Correction v10 : `configurations` retiré du lien d'inscription (refusé par Stripe, `invalid_fields`). Journal des erreurs Stripe limité au code et aux noms de champs. Lien d'inscription obtenu. Inscription hébergée terminée par le propriétaire avec les données de test Stripe : `bcr_stripe_status_v1` renvoie `charges_ready: true`. Achat de bout en bout réussi le 2026-12-21 (UTC) : caisse 15 $ créée par `bcr_photo_checkout_v1`, payée avec la carte 4242, webhook `checkout.session.completed` reçu et signé, commande `paid` (montant 1500, commission 150, compte et PaymentIntent liés). Côté Stripe : frais de plateforme de 1,50 $ CA reçus par BCR, sans frais Stripe pour BCR (`fee: 0`, charge directe sur le compte du photographe). L'acheteur voit l'achat, obtient le chemin du fichier original par `bcr_photo_download_v1`, et un second achat est refusé (`already_purchased`, 409). Non vérifié : téléchargement réel par le service média (pas encore hébergé), remboursement et litige réels.

Nettoyage de staging : commandes, événements, compte Stripe, prix, photo, rôles, acheteur et table du mot de passe supprimés. Le contrat `e2e-stripe` et l'acceptation du photographe fictif restent, car l'historique contractuel est en lecture seule par conception (déclencheur `preserve_contract`). Ce photographe fictif est bloqué, banni et sans mot de passe connu. Le contrat `e2e-stripe` reste le « dernier contrat » de staging jusqu'à la publication d'un vrai contrat. Le compte connecté de test (`acct_1Uov4GDo8zxXUOs4`) reste dans le bac à sable Stripe, sans effet.

## Service média : conteneur pour Cloud Run • 2026-12-21

Choix du propriétaire : Google Cloud Run. `backend/Dockerfile` (Node 24, dépendances de production, utilisateur `node`) et `listenAddress()` dans `server.mjs` (`PORT`, `BCR_MEDIA_HOST`). Vérifié en local : l'image se construit, écoute sous `node`, répond 401 sans session, et `renderClean` donne un JPEG 4000 × 3000 sans EXIF. 53/53 tests média. Pas encore déployé : le propriétaire doit créer le projet Google Cloud avec facturation, le budget, le secret et le service ([guide](docs/hebergement-service-media.md)). Pages de retour Stripe : app publique, hors de ce dépôt.

Déploiement : `bcr-media` en ligne sur Cloud Run (`https://bcr-media-471983012835.northamerica-northeast1.run.app`). Le Dockerfile a été rendu compatible avec Cloud Build (PR 40). Essai réel : un original avec EXIF est déposé par la politique RLS. L'acheteur payé et l'auteur obtiennent un JPEG 1600 × 1200 sans EXIF, en pièce jointe. Le compte sans achat reçoit 402, et la requête sans session 401. Fonction d'essai `bcr-e2e-media` neutralisée (410), original et données fictives effacés. Reste : brancher l'adresse dans les clients et planifier `process` (avec accord).

## Traitement automatique des photos et retours Stripe • 2026-12-21

Suite de BCR Photos (PR 39 à 41 fusionnées). Choix du propriétaire : « Supabase réveille Cloud Run ». [Guide](docs/hebergement-service-media.md#traitement-automatique-des-photos-déposées-migration-48-2026-12-21).

Service média : route `POST /bcr_media_process_v1` (sans session ni paramètre, vide la file 40 s au plus, une passe à la fois, 429 sous 5 s) ; sur Cloud Run (`K_SERVICE`), plus de traitement en arrière-plan après la confirmation, puisque le processeur y est coupé après la réponse ; CORS facultatif par `BCR_MEDIA_ORIGINS`, vide par défaut. Migration 48 installée sur staging (`bcr_media_process_wake_v1`) : tâche pg_cron `bcr-staging-media-process` chaque minute, qui n'appelle Cloud Run que si une photo attend. Pages de retour Stripe décrites dans le [guide Stripe](docs/bcr-photos-stripe.md#pages-de-retour-sur-bcrappca).

Tests : `npm test` du service média 56/56 (dont réveil, espacement, refus GET, absence de traitement en arrière-plan sur Cloud Run, CORS). Suite 48 réussie sur staging dans la transaction de la migration, annulée : droits, contraintes, désactivé, file vide sans appel, photo due avec appel tracé (`network_error` vers un hôte `.invalid`), aucune tentative consommée, photo en pause ou à bout d'essais ignorée. Dans la même transaction, un appel réel au service actuel a répondu `http_400` (route pas encore déployée) : staging joint bien Cloud Run. Production inchangée, aucun coût (aucun appel sans photo en attente).

Suite 48 rejouée sur la migration installée, annulée : réussie. Tâche pg_cron exécutée chaque minute avec succès, sans appel (file vide, `last_wake_at` vide). Aucune donnée de test restante.

PR 42 fusionnée sur l'accord du propriétaire. Cloud Run redéployé : depuis staging, `POST /bcr_media_process_v1` répond 200 `{"ok":true}` (2026-12-21, 03 h 35 UTC).

Non vérifié : retrait de 48 sur staging (le connecteur Supabase demande une confirmation pour les `drop`, restée sans réponse ; script symétrique de trois lignes) ; traitement réel d'une photo par le réveil, après le déploiement de la PR ; adresse du service dans l'app (frontend, accord du propriétaire requis).

## Fluidité du backend • 2026-12-21

Demande du propriétaire : améliorer la fluidité sans changer les fonctions ni le frontend. [Guide](docs/fluidite-backend.md). Migration 49 installée sur staging (`bcr_fluidite_v1`) : aucune RPC, aucun contrat, aucune table ni aucun droit modifié. `bcr_actif.rapprocher()` (pg_cron, 5 min) : requête de choix des identités réécrite (NOT EXISTS scindés), 23,6 s → 0,26 s, mêmes 1 102 choix ; premier passage planifié réel 3,3 s au lieu de 20 à 33 s, et la collecte en direct, qui partage son verrou, n'est plus bloquée. Chaîne des classements (`ranking_item`, `ranking_member`, `division_card`, `division_name`, `national_item`, `national_players`) passée en plpgsql : page de 50 du classement BCR 3,5 fois plus rapide (simple 244 → 66 ms, double 341 → 102 ms), national 31 → 25 ms.

Tests : suite 49 en quatre transactions annulées sur l'état installé, réussie : réponses identiques aux anciennes versions sur les 5 880 lignes de classement, 1 307 couples de divisions, 2 005 lignes nationales, mêmes choix d'identités, cas limites NULL, `rapprocher()` complet annulé en 420 ms. Retrait vérifié puis annulé. Production inchangée (même requête lente de `rapprocher()` en production, correction sur autorisation distincte), aucun cron ajouté, aucun coût.

Non vérifié : latence HTTP de bout en bout depuis l'app ; effet sur une vraie journée de tournoi en direct.

Validé par le propriétaire le 2026-12-21 à 10 h 04, heure de Montréal (PR 44, fusionnée dans dev/backend).

## Achat de photos par les invités • 2026-12-21

Numéro de migration : 50 (le numéro 49 est pris par la fluidité, PR 44). Le nom installé sur staging reste `bcr_photo_guest_sales_v1`.

Demande du propriétaire : « il faut que les utilisateurs puissent aller sur le site acheter des photos, même les invités ». [Guide](docs/bcr-photos-stripe.md#achat-par-un-invité-migration-50-2026-12-21). Migration 50 installée sur staging (`bcr_photo_guest_sales_v1`) : commande d'invité liée à l'empreinte d'une clé aléatoire de 256 bits, rendue à l'acheteur dans l'adresse de retour de Stripe ; téléchargement 30 jours, 20 fois au plus ; plafond de 30 caisses d'invités par minute ; aucun courriel ni nom stocké. `bcr-stripe` v11 déployée : route `bcr_photo_guest_checkout_v1` sans session, et CORS pour l'origine de `BCR_PUBLIC_URL` (bcrapp.ca) ou `BCR_SITE_ORIGINS`. Service média : route `bcr_photo_guest_download_v1` (en ligne après fusion dans dev/backend).

Tests : suite 50 réussie sur staging dans la transaction de la migration, annulée (droits, empreinte seule, contrainte membre ou invité, avant et après paiement, compteur, plafond, expiration, photo suspendue, remboursement, historique du photographe, plafond par minute, fermeture, parcours membre inchangé). `bcr-stripe` 18/18, service média 57/57. Appel réel à `bcr-stripe` v11 depuis l'origine bcrapp.ca : 409 `not_for_sale` sur une photo inexistante. Production inchangée, aucun coût.

Non vérifié : achat réel d'un invité de bout en bout avec Stripe et téléchargement réel ; suite 47 rejouée après 50 ; retrait de 50 sur staging. À poser par le propriétaire : `BCR_MEDIA_ORIGINS=https://bcrapp.ca` dans Cloud Run quand le site sera en ligne.

## Photos attribuées une à une, logo rouge, photographes seulement • 2026-12-21

Demande du propriétaire : dans un lot, attribuer chaque photo à ses propres joueurs (aujourd'hui toutes les photos publiées allaient sur tous les comptes choisis) ; logo rouge, plus visible ; seuls les photographes peuvent publier. Migration 51 installée sur staging (`bcr_media_attribute_each_v1`) : un appel pour tout le lot, une liste de joueurs par photo, une erreur par photo sans bloquer les autres ([contrat](docs/etape-16-photographes.md#attribuer-chaque-photo-à-ses-joueurs-migration-51-2026-12-21)). Service média : logo des photos rouge à 80 %, 18 % de la largeur (blanc à 45 %, 14 % avant) ; vidéos inchangées ; en ligne sur Cloud Run après fusion dans dev/backend. Les photos déjà traitées gardent l'ancien logo.

Tests : suite 51 réussie sur staging, annulée (droits, une liste par photo, nom retiré respecté, liste vide, correction journalisée, entrées invalides, fiche inconnue, date impossible, photo d'un autre photographe). Suite `publication_photographes` réussie sur staging, annulée, 0 échec : un joueur est refusé au dépôt (galerie et fiche), à l'attribution, à la publication (une ou en lot), à l'écriture directe dans `bcr_app.media` et au dépôt direct d'un original dans `bcr-originals` ; un photographe au contrat dépassé est refusé au dépôt ; un photographe en règle (témoin) dépose. Service média 58/58 (logo rouge sur les photos, blanc sur les vidéos). Production inchangée, aucun coût.

Non vérifié : retrait de 51 sur staging ; logo rouge sur une vraie photo traitée par Cloud Run (après fusion). Remarque : tout compte adulte peut devenir photographe en signant le contrat ; c'est le contrat signé, pas le mode affiché, qui ouvre le dépôt.

## Suppression du compte • 2026-12-22

Demande du propriétaire : app prête pour l'App Store (règle Apple 5.1.1(v)). [Guide](docs/suppression-compte.md). Migration 52 installée sur staging (`bcr_account_delete_v1`), fonction Edge `bcr-account-cleanup` v1 déployée sur staging, tâche `bcr-staging-account-cleanup` chaque minute (aucun appel si la file est vide). `bcr_account_delete_v1()` supprime le compte de connexion et les données de l'appelant ; la fiche sportive reste et n'est pas libérée.

Tests : suite 52, 59 contrôles sur staging, annulée, aucun échec, avant et après installation. Retrait rejoué dans une transaction annulée : fonctions, contraintes, index, colonnes et tâches identiques à l'état d'origine. `bcr-account-cleanup` 8/8 (Node, Supabase et Stripe simulés). Essai HTTP réel sur staging : connexion, association, « À propos », photo de profil, suppression ; ensuite jeton, renouvellement et reconnexion refusés, photo effacée et caisse d'abonnement du bac à sable fermée en moins d'une minute. Données d'essai retirées. Suites 23, 24, 41, 46, 48, 51 et publication des photographes réussies après 52. Suites 47 et 50 : mêmes échecs avant et après 52 (elles attendent une commission de 10 %, staging est à 11 %).

Non vérifié : arrêt réel d'un abonnement Stripe déjà payé (simulé seulement) ; suites 06 à 15 et 28, qui exigent un staging vide. Aucun coût.

Production, 2026-12-22, avec l'accord de JN (« Installer, garder les photos vendues ») : PR 59 fusionnée, `bcr-account-cleanup` v1 déployée, migration `bcr_prod_52_suppression_compte` installée, tâche `bcr-account-cleanup` chaque minute. Avant l'installation, la suite 52 y a réussi 59/59 dans une transaction annulée. Après : compte fictif créé, inscrit puis supprimé par HTTP, reconnexion refusée, aucune trace.

## Site admin relié à la production • 2026-12-22

Accord de JN. Le site en ligne (`admin-web/`) utilise la production au lieu du staging : adresse et clé publiable, CSP, garde-fou limité aux deux projets de BCR, environnement affiché. Tests du site 56/56, build réussi. Aucune migration ni écriture en production, aucun coût. Reste : compte administrateur de JN en production (aucun n'existe), essai réel d'un live, Cloudflare Access ([guide](docs/site-admin.md)).

## Faux « N° 1 au Canada » • 2026-12-22

Constat en production, en lecture seule : 15 jalons `number_1` pour la semaine du 2026-12-21, dont 7 pour des joueurs classés 2e à 6e dans cette même liste (toutes catégories d'âge). Top 10 : 67 sur 135 ne sont plus justifiés, top 50 : 123 sur 418, top 100 : 60 sur 599. Cause : `refresh_divisions_v1` (22) et `refresh_partner_milestones_v1` (42) ajoutent des jalons à chaque actualisation sans retirer ceux de la précédente ; la reprise de l'historique du 21 décembre (18 h 00 à 21 h 45 UTC) en a enregistré trois séries. Le classement lui-même est juste.

Correction : migration 53, jalons provisoires pendant la semaine en cours ([règle](docs/divisions.md#jalons)).

Tests : suite 53 réussie sur un PostgreSQL 16 local avec les tables et fonctions réelles de 16, 17, 22 et 42 (les fonctions de jalons ont la même empreinte qu'en production ; calcul des cotes et des classements remplacé par des données fictives). La suite échoue bien quand la règle est neutralisée ; retrait puis réinstallation vérifiés. Staging : tous les contrôles de la suite 53 réussis dans la transaction de la migration, annulée, puis une actualisation complète `refresh_v1()` (88 s ; staging a déjà connu 95 s sans la correction, la nouvelle étape prend moins de 0,5 s).

Installée sur staging, puis en production sur accord de JN (PR 63 fusionnée) : 257 jalons injustifiés retirés, aucun restant, 8 « N° 1 » justes. Non vérifié : première actualisation planifiée en production avec de nouveaux matchs. Aucun coût.

## Classement Badminton Canada en production • 2026-12-22

Accord de JN pour la première collecte en production. `bcr_sync.refresh_national()` lancée une fois : lot 51 publié, 2 005 entrées, édition 51-2026 (MS 571, WS 207, MD 498, WD 252, XD 477), mêmes volumes que sur staging. Avant : aucune lecture `bc`, code identique à staging à un commentaire près. 1 096 joueurs sur 1 238 numéros de membre distincts sont reliés à leur fiche BCR (numéro et nom).

Vérifié par l'API publique, sans compte : les cinq listes, la deuxième page et le filtre Québec répondent 200 en 0,2 à 0,4 s. Non vérifié : affichage dans l'app iPhone, qui appelle cette même RPC. Aucun coût.

Collecte hebdomadaire, sur accord de JN : migration [54](db/backend/54_national_ranking_cron.sql) installée en production seulement (`bcr_prod_54_classement_national_hebdo`), tâche `bcr-national-weekly`, mercredi 10 h UTC (5 h à Montréal en hiver, 6 h en été). Non vérifié : première exécution planifiée, le 2026-12-23. Staging n'a pas cette tâche.

## Contrat des photographes publié • 2026-12-22

[Version 1](docs/contrat-photographe-v1.txt) insérée dans `bcr_app.photographer_contracts` en production, version `1`, à 12:15 UTC. Texte lu au commit `0ad8fae`, SHA-256 `1568a365a47a379d7aeca2ff374a290f7074b62e9e33fd4ab0d04260f12d4b18`, identique en base. Français en premier, anglais ensuite. La table est en lecture seule : une correction passe par une nouvelle version. Non testé : signature avec un vrai compte dans l'app. Staging inchangé.

La vente reste fermée en pratique : `bcr-stripe` répond 503 `configuration` en production tant que ses secrets Stripe ne sont pas valides.

## Achats Analyste dans l'app iPhone • 2026-12-22

Demande de JN : abonnements Analyste dans la 2.0. [Guide](docs/abonnements-analyste.md). Migration 55 installée sur staging (`bcr_analyst_billing_v1`) et, sur accord de JN, en production (`bcr_prod_54_achats_analyste` : numérotée 54 à l'installation) : jeton par compte, reçus Apple, débit unique par rapport. Routes `/analyst/v1/…` dans le service média, avec la bibliothèque officielle d'Apple. Essai abandonné en fonction Edge : `X509Certificate.verify` manque dans le moteur de Supabase.

Tests : suite 55, 49 contrôles sur staging et en production, annulée ; sur staging après installation, retrait et réinstallation dans la même transaction. Service média 72/72 en local, dont 14 pour l'Analyste avec une chaîne de certificats d'essai (signature modifiée, mauvaise racine, autre app, Sandbox et production).

Non vérifié : achat Sandbox réel signé par Apple, contrôle de révocation en ligne, notifications réelles, construction de l'image Docker. Aucun coût.

## Matchs du premier import remis dans les statistiques • 2026-12-22

Constat de JN : 0 % de victoires sur la fiche de Nathan Bédard, aucune cote de double pour Yanqing Wang. Cause : `bcr_stats.eligible_v1` n'accepte une rencontre `lot1-…` qu'avec une preuve dans `reviewed_rosters`, vide en production. Les 8 280 rencontres du premier import restaient hors des statistiques, et leur présence bloque l'intégration de la version tournamentsoftware des mêmes journées. Staging n'a pas de lot1 et ne montrait donc rien.

Correction, sur accord de JN : [migration 56](db/backend/56_reviewed_history.sql), installée en production seulement (`bcr_prod_56_matchs_premier_import_confirmes`). 3 899 rencontres validées, chacune confirmée par une observation tournamentsoftware unique : tournoi, jour, tableau, numéros de membre dans l'ordre, manches et gagnant. Sauvegarde des cotes, classements, divisions et jalons d'avant dans le schéma privé `bcr_sauvegarde_20261222`.

Tests : essai complet en production dans une transaction annulée (86 s), mêmes chiffres qu'après installation. Après `refresh_v1()` : 21 223 matchs retenus (17 324 avant), 603 joueurs classés (431), 235 joueurs ont une première cote de double, aucune cote perdue, 47 faux 0 % ramenés à 8 dans les 12 tournois, aucune notification envoyée. API publique : Nathan Bédard 10 victoires sur 26 en 2026, Yanqing Wang 1838 en double (21 matchs). Non vérifié : affichage dans l'app iPhone, qui lit ces mêmes RPC ; retrait de 56 non rejoué. Aucun coût.

Reste de côté : 615 rencontres des 12 tournois reconnus sans correspondance exacte, et les tournois du premier import que la collecte n'a pas relus (aucune preuve disponible).

## Sauvegarde de la production sur le Mac • 2026-12-26

La production est au forfait gratuit, sans sauvegarde automatique. JN a choisi une copie sur son Mac « pour l'instant », pas le forfait Pro. Scripts dans [tools/sauvegarde-mac](tools/sauvegarde-mac/README.md) : `pg_dump` en lecture seule, mot de passe dans le trousseau, copie rejetée si elle est illisible ou incomplète, essai de restauration local.

Tests sur PostgreSQL 16 local avec une base fictive : copie, second passage sans effet, rotation, restauration (comptes identiques), table manquante refusée. Base inchangée, aucun coût.

Activée par JN le 2026-12-26 : première copie réelle à 10 h 35 (18,8 Mo). Essai de restauration local : 192 tables avec données sur 192, comptes identiques à la production (59 comptes, 38 fiches associées, 75 940 participations, 17 669 résultats, 24 715 cotes). Deux index `pg_trgm` manquaient dans l'essai ; il active maintenant cette extension. Non vérifié : première copie automatique du lendemain et restauration dans un projet Supabase.

## Purge des tests • 2026-12-27

À la demande de JN. Aucune migration ni fonction ne change, rien n'est exécuté sur staging ou en production (lectures seules sur staging).

- Retirés : `api/test_scraping.py` (aucune vérification, réseau réel), empreintes figées de 31 à 36 (en échec permanent depuis que `bcr-media` accepte la production), mesures de volume 01, 03 et 09, course à deux connexions `profile_race` (l'index unique `one_owner` la garantit), comparaison de 49 avec ses anciennes versions.
- Corrigés : 12 suites SQL affichaient leurs échecs mais se terminaient comme réussies ; 55 et 57 annonçaient leur succès par une erreur ; 47 et 50 dépendaient du taux de commission du moment ; 28 s'arrêtait avant la fin ; 61 échouait si la base était lente. Une suite SQL réussit maintenant si et seulement si `psql -v ON_ERROR_STOP=1` sort avec 0.
- Accélérés : suite 18, 21 s à 0,3 s ; vidéo, environ 20 s à 6 s, avec le même rendu réel par ffmpeg.
- Vérifié sur PostgreSQL 16 local jetable (migrations 01 à 63), trois passages. Suite 15 : tout passe sauf le dernier contrôle, qui demande le déclencheur RLS de Supabase, absent en local. Non rejouées faute de données réelles : 25, 37, 42, 44, 45, 46, 59 et 61. Pour 37, 44, 45 et 46, seule la nouvelle fin de suite a été essayée.

## Recalcul des statistiques sans relecture du registre • 2026-12-27

Constat : à chaque nouveau résultat, `bcr_stats.refresh_v1()` refait tout (cinq passages de 67 à 80 s en production le 25 décembre, pour 8 matchs). Plus de la moitié du temps allait à `eligible_v1`, qui relisait tout le registre pour chaque match : PostgreSQL suppose 100 joueurs par match et choisit une lecture complète.

Correction, sur accord de JN (« si rien ne change ») : [migration 64](db/backend/64_stats_refresh.sql), installée sur staging (`bcr_stats_refresh_v1`), même code de départ qu'en production (empreintes égales).

Mesures sur staging : vérification des matchs 42,8 s → 4,6 s ; `rankings_at_v1` 6,2 s → 1,3 s (deux appels par actualisation) ; actualisation complète réelle 88 s (mesure du 22 décembre) → 52 s, deux fois. Les temps varient beaucoup : le processeur du staging est partagé et ralentit après un usage soutenu.

Tests : suite 64 réussie sur staging, annulée : ancienne et nouvelle vue comparées sur 381 matchs réels et 12 cas modifiés (numéro absent ou différent, ordre, version bloquante, correction, premier import avec et sans preuve), classements identiques à deux dates, droits inchangés. Après l'actualisation réelle : places, cotes v1 et v2 et divisions identiques, empreinte par empreinte. Suites 02, 03, 04 et 05 réussies avant et après la nouvelle vue sur un PostgreSQL 16 local. Retrait vérifié puis annulé : objets d'origine rétablis à l'identique.

Production, 2026-12-27, sur accord de JN (« Install and merge ») : migration `bcr_prod_64_recalcul_statistiques`, puis une actualisation complète lancée à la main. 21 223 matchs, comme avant ; places, cotes v1 et v2, divisions et classements identiques à l'état d'avant, empreinte par empreinte ; 4 095 jalons, aucune notification. Durée : 49,6 s, contre 67 à 80 s pour les cinq passages planifiés du 25 décembre. Un seul passage après migration, et un passage isolé avait déjà pris 42 s avant : gain à confirmer sur les prochaines actualisations planifiées. Lecture seule de `eligible_v1` en production après migration : 7,3 s.

Non vérifié : première actualisation planifiée avec de nouveaux matchs ; suites 16 et 17 (staging vide exigé), remplacées par la comparaison des classements. Aucun coût.
