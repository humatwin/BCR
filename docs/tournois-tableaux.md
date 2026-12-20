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
