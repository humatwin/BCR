# Divisions et jalons de la cote BCR • 2026-12-16

Migration [22](../db/backend/22_divisions.sql), [retrait protégé](../db/rollback/22_divisions.down.sql), [tests](../db/tests/22_divisions.sql). Installée sur staging le 2026-12-16 (`bcr_divisions_v1`), production inchangée. La migration 21 est réservée aux notifications (étape 14). Étape 3 du plan « Repenser l'app iPhone autour de la cote BCR », choix du propriétaire : divisions calculées dans le backend, versionnées.

## Divisions v2 : seuils de la saison (2026-12-31, staging seulement)

Migration [69](../db/backend/69_season_divisions.sql), [retrait](../db/rollback/69_season_divisions.down.sql), [suite](../db/tests/69_season_divisions.sql). Acceptée par JN après [les mesures](etape-10-cotes.md). Installée sur le staging (`bcr_season_divisions_v1`), corps identiques au dépôt. Production : toujours v1.

- **Parts visées**, toutes disciplines ensemble : Bronze 15 %, Argent 25 %, Or 30 %, Platine 20 %, Diamant 8 %, Élite 2 % (`bcr_stats.division_shares`). Tampon de 25 points et minimum de 15 matchs inchangés.
- **Saison** : à partir du premier lundi de septembre. À la première actualisation qui contient un match de la saison, les seuils sont calculés sur la dernière cote d'avant la saison, arrondis à la dizaine et enregistrés (`bcr_stats.division_seasons`). Ils ne bougent plus : personne ne change de division sans jouer.
- Un joueur qui n'a pas encore joué dans la nouvelle saison garde son palier et ses anciens seuils, sur sa fiche aussi.
- La première saison connue reprend les seuils de la suivante. Moins de 200 cotes, ou paliers trop serrés pour le tampon : rien n'est enregistré, les seuils voisins servent.
- **Aucun changement dans l'app** : mêmes champs, `version` vaut `divisions-v2`. Les jalons de division de v1 sont remplacés par ceux de v2 pour éviter les doublons.
- **À installer après 67, 68 et la collecte.** Si l'échelle de la cote change après l'installation : `delete from bcr_stats.division_seasons where version='divisions-v2'; select bcr_stats.refresh_v1();`

Seuils du staging pour 2026-2027, avec la formule de départ actuelle : 1390, 1550, 1700, 1840, 2010 (1 404 cotes). 2 050 divisions actuelles, dont 35 Élite (1,7 %). Ils seront refaits quand 68 et les autres provinces seront en place.

Vérifié : suite 69 sur PostgreSQL 16 local avec un simulacre des dépendances, seconde installation refusée, retrait puis réinstallation (divisions, jalons et fiches v1 identiques avant et après).

## Décisions du propriétaire (2026-12-16)

- **Divisions v1** sur la cote publiée (v2), par discipline (simple, double, mixte) : Bronze < 1400, Argent 1400–1549, Or 1550–1699, Platine 1700–1849, Diamant 1850–1999, Élite ≥ 2000.
- **Aucune division sous 15 matchs** reconnus dans la discipline (même seuil que le statut provisoire).
- **Tampon de descente de 25 points** : on monte dès qu'on atteint le seuil, on ne redescend que sous le seuil moins 25 (Or perdu sous 1525). Avec une incertitude moyenne d'environ 100 points, un seuil sec ferait changer de division chaque semaine les joueurs proches d'un seuil.
- **Noms confirmés** par le propriétaire le 2026-12-16 (les métaux). Ils vivent dans `bcr_stats.division_tiers` (`name_fr`, `name_en`). Renommer = modifier une ligne ; les réponses et les titres de jalons suivent aussitôt. L'app ne doit garder que le **palier** (`tier`, 1 à 6) pour la couleur et l'icône.
- **Pas de division sur le Général BCR** (`OM`, `OW`) : c'est une moyenne de disciplines.

### Contrôle des seuils sur les vraies cotes du staging (2026-12-16)

Dernière cote de chaque joueur à 15 matchs et plus, avant tampon :

| Discipline | Joueurs | Bronze | Argent | Or | Platine | Diamant | Élite | Médiane |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Simple | 491 | 15 % | 24 % | 32 % | 19 % | 7 % | 2 % | 1598 |
| Double | 492 | 18 % | 21 % | 30 % | 20 % | 8 % | 3 % | 1607 |
| Mixte | 282 | 13 % | 23 % | 30 % | 25 % | 7 % | 1 % | 1604 |

Des seuils fixes restent stables quand la population grandit ; une version `divisions-v2` pourra les recalibrer sans toucher aux jalons de la v1.

## Calcul

`bcr_stats.refresh_v1()` reste le seul point d'entrée : places, v1, v2, classements puis `refresh_divisions_v1()`, dans la même transaction et sous le même verrou consultatif. Rien n'est calculé pendant une lecture.

- Cote comparée : cote v2 **arrondie à l'entier**, comme elle est affichée.
- Chaque semaine jouée à partir du 15e match reçoit un palier, du plus ancien au plus récent, avec le tampon (`bcr_stats.division_step_v1`). Résultat dans `bcr_stats.divisions_v1` (une ligne par joueur, discipline et semaine), reconstruit en entier à chaque actualisation : une correction tardive de résultat se propage.
- Seule la version active (`bcr_stats.division_versions.active`) est calculée. L'actualisation refuse des paliers incohérents (trou, seuils non croissants, écart inférieur ou égal au tampon).

## Jalons

Table `bcr_stats.milestones_v1` sous RLS, sans droit client. Clé primaire (joueur, discipline, type, version, semaine), semaine = lundi.

| Type | Version | Quand |
| --- | --- | --- |
| `division_first` | `divisions-v1` | Semaine de la première division (15e match) |
| `division_up` | `divisions-v1` | Palier supérieur à celui de la semaine jouée précédente |
| `personal_best` | `bcr-glicko2-v2` | Cote entière au-dessus de toutes les précédentes depuis la première division (au plus une par semaine) |
| `top_100`, `top_50`, `top_10`, `number_1` | `rankings-v1` | Entrée dans ce seuil de la liste canadienne toutes catégories de la discipline (`MS`, `WS`, `MD`, `WD`, `XD`), ou première fois qu'on l'observe |

- Les jalons tirés de la cote sont **recalculés** à chaque actualisation : un jalon qui n'est plus justifié est retiré, un jalon déplacé change de semaine. `recorded_at` est conservé pour un jalon inchangé (rejeu idempotent).
- Les jalons de rang sont notés **à partir de l'installation** : l'historique des rangs n'est pas conservé, ils ne sont jamais inventés pour le passé.
- Depuis la migration 53, un jalon de rang est **provisoire jusqu'à la fin de la semaine** (dimanche, Montréal) : à chaque actualisation, il est retiré si le joueur n'est plus sous le seuil, et `rank` suit son meilleur rang (seul ou en paire). Une semaine terminée n'est plus modifiée. Deux partenaires peuvent être n° 1 ensemble. Les rangs par âge ou par province ne donnent aucun jalon.
- Les jalons d'une ancienne version de divisions restent tels quels si la version active change.
- Pour l'étape 14 (notifications) : un nouveau jalon se repère par `recorded_at` après la dernière lecture.

## RPC publiques (invités et comptes)

`POST /rest/v1/rpc/<nom>` avec la clé publiable. Vérifier `ok`. Erreurs : `code` et `message.fr` / `message.en` (`invalid_input`, `player_unavailable`).

### Objet `division`

Présent dans le profil, le classement et « Ma position ». `null` sans division (moins de 15 matchs, ou Général BCR).

```json
{"version":"divisions-v1","tier":3,"name":{"fr":"Or","en":"Gold"},
 "min_rating":1550,"rating":1612,"demotion_below":1525,"since":"2026-11-02",
 "next":{"tier":4,"name":{"fr":"Platine","en":"Platinum"},"min_rating":1700,"points_to_go":88}}
```

- `rating` : cote entière utilisée pour la division (la cote affichée arrondie).
- `demotion_below` : on descend si la cote passe **sous** cette valeur (`null` en Bronze).
- `since` : lundi de la première semaine de la série actuelle dans ce palier.
- `next` : `null` au palier le plus haut.

### Ajouts à signature constante

- `bcr_profile_v1(p_player)` : chaque élément de `ratings` reçoit `division` et `matches_to_division` (matchs qui manquent, 0 si atteint).
- `bcr_rankings_v1(...)` : chaque élément de `items` reçoit `division` (`null` pour `OM` / `OW`).
- `bcr_ranking_position_v1(p_player)` : chaque élément de `pools` reçoit `division` et `matches_to_division` (`null` sans cote).

### `bcr_divisions_v1(p_pool default null)`

Échelle de la version active, avec le nombre de joueurs (fiches visibles) par palier selon leur division actuelle. `p_pool` : `singles`, `doubles`, `mixed` ou nul (les trois).

```json
{"ok":true,"snapshot":"…","version":"divisions-v1",
 "rules":{"min_matches":15,"demotion_buffer":25,"rating":"bcr-glicko2-v2","rounding":"integer"},
 "pool":"singles",
 "tiers":[{"tier":1,"name":{"fr":"Bronze","en":"Bronze"},"min_rating":null,"max_rating":1399,"players":{"singles":75}}, …]}
```

### `bcr_player_milestones_v1(p_player, p_pool default null, p_limit default 20, p_offset default 0)`

`p_limit` 1 à 50, `p_offset` 0 à 10 000. Du plus récent au plus ancien (à semaine égale : N° 1, top 10, top 50, top 100, promotion, première division, record).

```json
{"ok":true,"id_bcr":"…","pool":null,"total":7,"next_offset":2,
 "items":[{"pool":"singles","kind":"number_1","version":"rankings-v1","week":"2026-12-14",
   "title":{"fr":"N° 1 au Canada","en":"No. 1 in Canada"},"division":null,
   "rating":null,"rank":1,"board":"MS","recorded_at":"…"}, …]}
```

`division` (`tier`, `name`) est rempli pour `division_first` et `division_up` ; `rating` pour ces deux types et `personal_best`.

## Retrait

[22_divisions.down.sql](../db/rollback/22_divisions.down.sql) restaure l'actualisation de 17 et les contrats antérieurs. Il est refusé dès qu'un jalon de rang existe, car ceux-ci ne se recalculent pas.
