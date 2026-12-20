# Fiche de tournoi et tableaux (groupe A)

Demande du propriétaire du 2026-12-17 (groupe A de TASKS.md) : dans les matchs de la fiche joueur, chaque tournoi est cliquable et ouvre ses tableaux (draws) et ses infos ; l'onglet Tournois montre les tableaux, ou à défaut un lien vers le site de Badminton Canada.

La migration [37](../db/backend/37_event_draws.sql) ajoute deux lectures publiques (invités et sessions). Installée sur staging le 2026-12-20 (`bcr_event_draws_v1`). Aucune table, aucun cron, aucun appel réseau, aucun coût.

## Parcours dans l'app

- **Fiche joueur → tournoi** : chaque ligne `match` de `bcr_profile_timeline_v1` porte `tournament` (identifiant du tournoi) et `discipline` (le nom du tableau). Toucher le tournoi ouvre `bcr_event_v1` ; toucher le tableau ouvre directement `bcr_event_draw_v1` avec ces deux valeurs.
- **Onglet Tournois** : la liste (`bcr_find_events_v2`/`v3`) donne `id`. La fiche appelle `bcr_event_v1`. Si `has_draws` est faux (tournoi à venir, ou pas encore de match validé), afficher « Voir les tableaux sur le site de Badminton Canada » avec `event.links.draws`.

## `bcr_event_v1`

Demande `{"p_event":"<uuid>"}`.

```json
{"ok":true,
 "event":{"id":"f749460f-…","title":"Junior 5 - Sherbrooke 2026 - Yonex","starts_on":"2026-12-12","ends_on":"2026-12-13",
   "organizer":"Badminton Québec","city":"Sherbrooke","state":"finished",
   "links":{"tournament":"https://badmintoncanada.tournamentsoftware.com/sport/tournament.aspx?id=f749460f-…",
            "draws":"https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id=f749460f-…"}},
 "has_draws":true,
 "draws":[{"draw":"GD U19 - Groupe A","event_label":"GD U19","kind":"doubles","gender":"women","age":"U19",
   "matches":6,"days":["2026-12-12"],
   "rounds":[{"round":"Round 1","stage":"group","order":101,"label":{"fr":"Tour 1","en":"Round 1"}}],
   "champions":null}],
 "snapshot":"2026-12-16T03:27:39Z"}
```

- `state` : `upcoming`, `ongoing` ou `finished` (date de Montréal) ; `null` si la date est inconnue.
- `draws` trié par épreuve (`event_label`, partie du nom avant « - ») puis par tableau. Les poules d'une même épreuve (« GD U19 - Groupe A », « - Groupe B ») partagent leur `event_label` : l'app peut les regrouper.
- `champions` : le côté gagnant de la finale du tableau principal (`[{"id_bcr","name"}]`), sinon `null` (poules, finale pas encore validée).
- Erreurs : `invalid_input`, `event_unavailable` (tournoi absent du calendrier lu).

## `bcr_event_draw_v1`

Demande `{"p_event":"<uuid>","p_draw":"MS U17"}` (le nom exact du tableau, tel que renvoyé dans `draws[].draw` ou `discipline`).

```json
{"ok":true,"event":{…},"draw":"MS U17","event_label":"MS U17","kind":"singles","gender":"men","age":"U17",
 "rounds":[{"round":"Semi final","stage":"main","order":360,"label":{"fr":"Demi-finales","en":"Semi-finals"},
   "matches":[{"day":"2026-12-13","match":"off-ts-…","winner":"A","games":[[21,15],[21,18]],
     "sides":{"A":[{"id_bcr":"BCR-…","name":"…"}],"B":[{"id_bcr":null,"name":null,"hidden":true}]}}]}],
 "snapshot":"…"}
```

- Tours dans l'ordre de la compétition : poules (`group`, « Tour 1 »…), qualifications, tableau principal (64es, 32es, 16es, 8es, quarts, demi-finales, finale, puis match pour la 3e place), consolante. Un libellé inconnu garde le texte de la source, à la fin (`other`).
- Manches dans l'ordre A puis B, comme la source. `match` ouvre `bcr_match_v1`.
- Erreurs : `invalid_input` (nul, plus de 200 caractères, caractère de contrôle), `event_unavailable`, `draw_unavailable` (aucun match validé dans ce tableau).

## Règles

- Seulement les **matchs validés** (`bcr_stats.seats_v1`), comme les autres lectures publiques. Un match en attente ou non résolu n'apparaît pas : le tableau se remplit au fil des validations.
- Une fiche suspendue ou retirée du répertoire public apparaît `hidden`, sans nom ni identifiant. Aucun numéro de membre n'est renvoyé.
- Le tour vient de la dernière observation de la rencontre. Les infos (organisateur, ville, dates) viennent du calendrier tournamentsoftware déjà lu, y compris celui des tournois à venir (cron quotidien de 36).
- Les liens suivent le format des pages tournamentsoftware déjà utilisé par le dépôt (`sport/tournament.aspx?id=`, `sport/draws.aspx?id=`). Le site répond 404 à notre conteneur de travail (même la page d'accueil) : à vérifier une fois en touchant le lien depuis un iPhone.

## Mesures (staging, 2026-12-20)

Plus gros tournoi validé du staging (709 rencontres, 47 tableaux) : `bcr_event_v1` 79 ms, plus gros tableau 58 ms (19 Ko). Une première version, qui cherchait le tour et les noms rencontre par rencontre, prenait 750 ms : elle a été réécrite en requête ensembliste avant l'installation. Sur staging, 55 des 863 tournois du calendrier ont des matchs validés ; les autres renvoient `has_draws:false` et le lien.

## Tests

[`db/tests/37_event_draws.sql`](../db/tests/37_event_draws.sql), en lecture seule sur les données réelles, transaction annulée : libellés et ordre des tours (poules, qualifications, principal, 3e place, consolante, inconnu, nul) ; refus (nuls, trop long, contrôle, tournoi ou tableau inconnu) ; tournoi sans match (liens, état, aucun tableau) ; plus gros tournoi : nombre de tableaux et de matchs égal à la source, champs de chaque tableau, chaque tableau lisible avec le même nombre de matchs, tours triés, aucun numéro de membre, deux côtés de même taille, masquage conforme au répertoire, vainqueurs égaux à la finale ; droits (lectures ouvertes à `anon` et `authenticated`, fonctions internes fermées) ; appel invité. Réussie dans la même transaction que la migration puis après l'installation. Retrait vérifié puis annulé.

## Collecte en direct des tournois principaux (migration 43) • 2026-12-20

Demande du propriétaire : l'ABC 4 (Québec SJE, 18–20 décembre) affichait « Aucun match publié dans BCR ». Cause : sur staging, aucune journée de tournoi n'était lue pendant le tournoi. Le collecteur en direct de la production (`bcr_actif.collecter`, tâche `bcr-matchs-ca`) n'a jamais tourné sur staging et lit le calendrier badminton.ca, vide sur staging ; la reprise de l'historique s'est arrêtée le 16 décembre.

[Migration 43](../db/backend/43_main_live_collection.sql) (`bcr_main_live_collection_v1` et `bcr_main_live_collection_v1_cron`, staging seulement) :

- **Seulement les tournois principaux** : ceux de l'onglet « Principaux » (`bcr_app.event_circuit` non nul : circuit ABC, Badminton Canada, RSEQ universitaire), non annulés, de 8 jours au plus, du jour − 7 au lendemain. Les autres tournois ne sont pas lus.
- `bcr_actif.collecter_principaux()` : une page `/tournament/<id>/matches/AAAAMMJJ` par appel, puis exactement le circuit existant (`bcr_actif.publier` : observations, réception, intégration). Aucune règle de validation assouplie : un joueur sans numéro de membre reconnu reste « identités à rapprocher » jusqu'à `rapprocher()`, jamais par le nom seul.
- Rythme : le jour même relu chaque minute de 7 h à 23 h (Montréal), le lendemain chaque heure, la veille toutes les 12 h, avant tous les 10 jours. Arrêt de 24 h sur 401, 403 ou 429. Une page vide (tableaux pas encore publiés) n'est pas une erreur, contrairement à `collecter()` qui abandonnait la journée après cinq essais.
- `bcr_stats.refresh_if_new_v1()` : actualisation complète des statistiques (environ 50 s) seulement si un match a été validé depuis la précédente.
- Tâches pg_cron (UTC, gratuites) : `bcr-staging-principaux-matchs` chaque minute, `bcr-staging-identites` toutes les 5 minutes (`rapprocher()`), `bcr-staging-stats` toutes les 15 minutes. La migration refuse de s'installer sur une base qui a les tâches de la production.

Dans l'app, rien à changer : la fiche du tournoi lit déjà les journées et rencontres (`bcr_event_status_v1`, `bcr_event_day_v1`) et les tableaux (`bcr_event_v1`, `bcr_event_draw_v1`). Les rencontres apparaissent dès la lecture ; les noms et le tableau tour par tour suivent la validation et l'actualisation des statistiques (15 minutes au plus).

Premier passage sur l'ABC 4 le 2026-12-20 vers 11 h 20 (Montréal) : 18 déc. 141 rencontres, 19 déc. 334, 20 déc. 14 (en cours). 375 intégrées tout de suite, 96 en attente d'identité, 18 statuts spéciaux ; le premier `rapprocher()` a créé 21 fiches et validé 65 rencontres de plus.

Tests : [`db/tests/43_main_live_collection.sql`](../db/tests/43_main_live_collection.sql), sans réseau, pages d'essai et numéros fictifs, sur les données réelles de staging dans une transaction annulée, avec la migration dans la même transaction : planification (principaux seulement, annulé, trop long, ancien, sans doublon), HTTP 429, échec réseau, page d'un autre tournoi, page vide le lendemain et le jour même, simple, double, match à venir, statut spécial, identités inconnues mises de côté, visibilité par `bcr_event_day_v1` et `bcr_event_status_v1`, relecture sans doublon, correction de score (nouvelle version), page partielle refusée, bornes de date, pause après 403, actualisation conditionnelle, droits fermés aux clients, trois tâches actives. Réussie avant l'installation.

Retrait : [`db/rollback/43_main_live_collection.down.sql`](../db/rollback/43_main_live_collection.down.sql) (tâches puis fonctions ; les données lues restent).
