# Étape 11/20 • Classements BCR • 2026-12-15

Migration [17](../db/backend/17_rankings.sql), [retrait protégé](../db/rollback/17_rankings.down.sql), [tests](../db/tests/17_rankings.sql). Installée sur staging (`bcr_rankings_v1`, puis `bcr_rankings_v1_gender_fix` et `bcr_rankings_v1_province_only`), production inchangée.

## Décisions du propriétaire (recommandations retenues le 2026-12-15)

- **Cinq listes** à partir de la cote publiée (v2) : simple messieurs `MS`, simple dames `WS`, double messieurs `MD`, double dames `WD`, mixte `XD`. Le double messieurs et le double dames partagent la cote « double » du joueur ; la liste dépend de son sexe.
- **Sexe** déduit des tableaux genrés joués (« SM », « simple dames », « DD »… règle de l'étape 8, tous les matchs validés) et de la classe ABC (« A mas », « B fem »). Un seul sexe indiqué : retenu. Deux : conflit. Aucun : inconnu. Dans les deux derniers cas, la fiche reste hors des listes simple et double jusqu'à la décision de l'administrateur. Le mixte n'en a pas besoin.
- **Écartés** : cote provisoire (moins de 15 matchs dans la discipline) et **joueur inactif**, c'est-à-dire sans match reconnu dans la discipline depuis **12 mois**. La semaine du dernier match compte en entier. La cote reste visible sur la fiche. Une fiche suspendue (`player_settings.is_public = false`) est aussi retirée.
- **Province** : celle déclarée sur la fiche par un titulaire **majeur**, sinon `QC` pour un membre présent au classement ABC. Jamais déduite du tournoi. Les renseignements d'un compte mineur ou bloqué ne sont jamais utilisés (même règle que la fiche publique).
- **Pas de classement par ville.** Prévu dans le plan, retiré à la demande du propriétaire le 2026-12-15 : les classements par province suffisent. La ville déclarée sur la fiche n'est pas lue.
- **Catégorie d'âge** : un joueur figure dans la liste U15, U17, O35… s'il a joué un tableau de cette catégorie (match validé) dans les 12 derniers mois. Aucun âge n'est demandé ni affiché. Sa cote est la même que dans la liste générale.
- **Lecture publique**, sans compte, comme les fiches.

## Calcul

`bcr_stats.refresh_v1()` reste le seul point d'entrée : places, v1, v2 puis classements, dans la même transaction et sous le même verrou. Rien n'est calculé pendant une lecture.

- Jour de référence `as_of` : date de Montréal de l'actualisation.
- Rang unique par liste : cote décroissante, puis incertitude (RD) croissante, puis nombre de matchs, puis identifiant.
- Variation : rang à la fin de la semaine précédente (`compared_to`, le dimanche), calculé avec les mêmes règles à cette date. `movement` vaut `up`, `down`, `same` ou `new` (absent la semaine dernière).
- Une décision de l'administrateur sur le sexe s'applique à l'actualisation suivante.

## RPC publiques (invités et comptes)

`POST /rest/v1/rpc/<nom>` avec `apikey` publiable. Vérifier `ok`. Les erreurs portent `code` et `message.fr` / `message.en`.

### `bcr_rankings_v1`

Demande `{"p_board":"MS","p_scope":"province","p_area":"QC","p_age":null,"p_limit":50,"p_offset":0,"p_snapshot":null}`.

| Paramètre | Valeurs |
| --- | --- |
| `p_board` | `MS`, `WS`, `MD`, `WD`, `XD` |
| `p_scope` | `canada` (défaut, `p_area` nul) ou `province` (`p_area` = code `QC`, `ON`…) |
| `p_age` | `null` (toutes) ou `U15`, `U17`, `O35`… |
| `p_limit` / `p_offset` | 1 à 100 / 0 à 100 000 ; une page suivante exige `p_snapshot` |

```json
{"ok":true,"snapshot":"2026-…","as_of":"2026-12-15","compared_to":"2026-12-13","version":"bcr-glicko2-v2",
 "board":"MS","scope":"province","area":"QC","age":null,
 "rules":{"min_matches":15,"inactive_after_months":12},"total":214,"next_offset":50,
 "items":[{"rank":1,"previous_rank":2,"movement":"up","id_bcr":"BCR-…","name":"…","province":"QC",
           "rating":1874.3,"uncertainty":62.1,"matches":48,"last_week":"2026-12-07"}]}
```

Erreurs : `invalid_input`, `conflict` (instantané changé, recharger la première page).

### `bcr_ranking_filters_v1`

Demande `{"p_board":"WS"}`. Réponse : `provinces` (`province`, `players`) et `ages` (`age`, `players`). Sert à construire les pastilles de filtre ; n'afficher que les listes non vides.

### `bcr_ranking_position_v1`

Demande `{"p_player":"BCR-…"}`. Pour « Ma position » et la fiche publique.

```json
{"ok":true,"snapshot":"…","as_of":"2026-12-15","compared_to":"2026-12-13","id_bcr":"BCR-…","province":"ON",
 "positions":[{"board":"MS","scope":"canada","area":null,"age":null,"rank":12,"previous_rank":12,"movement":"same","of":340},
              {"board":"MS","scope":"province","area":"ON","age":null,"rank":3,"previous_rank":null,"movement":"new","of":41}],
 "pools":[{"pool":"singles","board":"MS","state":"ranked","matches":48,"last_week":"2026-12-07"},
          {"pool":"doubles","board":"MD","state":"provisional","matches":6,"last_week":"2026-11-30"},
          {"pool":"mixed","board":"XD","state":"no_rating","matches":null,"last_week":null}]}
```

`state` explique une absence : `ranked`, `provisional` (« encore N matchs avant d'être classé »), `inactive`, `gender_unknown` (en attente de vérification), `no_rating`, `pending_refresh` (rare, entre deux actualisations). Erreurs : `invalid_input`, `player_unavailable`.

## RPC d'administration (session administrateur)

| RPC | Demande | Effet |
| --- | --- | --- |
| `bcr_admin_ranking_genders_v1` | `{"p_status":"review","p_limit":50,"p_offset":0}` | Fiches à trancher (`review` : conflit ou inconnu avec une cote simple ou double), ou `unknown`, `conflict`, `admin`, `all`. Chaque élément : `id_bcr`, `name`, `gender`, `state`, `men_draws`, `women_draws`, `abc_gender`, `decision`, `note`, `decided_at`, `matches`. |
| `bcr_admin_set_ranking_gender_v1` | `{"p_player":"BCR-…","p_gender":"women","p_note":"Tableaux dames"}` | `men` ou `women` : sexe retenu ; `none` : hors listes simple et double ; `reset` : retour à la règle. Réponse `{"ok":true,…,"applies_at_next_refresh":true}`. Erreurs `role_denied`, `invalid_input`, `player_unavailable`. |

## Tests

- Suite `db/tests/17_rankings.sql` réussie sur staging puis annulée : listes par sexe et mixte ; ordre ; provisoires et inactifs exclus (y compris dans toutes les sous-listes) ; tournoi non reconnu sans effet ; province déclarée par un majeur, province ABC, déclaration d'un mineur ignorée ; aucune liste par ville (portée `city` refusée) ; catégorie U17 ; conflit et sexe inconnu ; variation (`new`, rang précédent recalculé à la date de comparaison) ; inactivité future ; relecture identique ; RPC invitées, pagination avec instantané, paramètres refusés, filtres, positions et raisons (`ranked`, `provisional`, `inactive`, `gender_unknown`, `no_rating`) ; fiche suspendue retirée ; décisions de l'administrateur (refus non-administrateur, conflit tranché, exclusion, retour à la règle) ; correction tardive et reconstruction vide ; privilèges, RLS, fonctions sécurisées.
- Un premier passage a révélé un défaut : sans classe ABC, un joueur aux seuls tableaux messieurs restait sans sexe (comparaison avec une valeur nulle). Corrigé par `bcr_rankings_v1_gender_fix`, intégré au fichier de migration. Le retrait des villes (`bcr_rankings_v1_province_only`) est aussi intégré au fichier ; la suite 17 a été rejouée avec succès après ce changement.
- Régression 16 (cote v2) réussie sur l'état installé puis annulée.
- Seconde installation refusée, retrait refusé avec une décision, retrait à vide vérifié (actualisation de 16 restaurée, cote v2 intacte) puis annulé.
- Mesure ponctuelle sur données fictives, avant le retrait des villes (6 000 fiches, trois cotes chacune, annulée) : calcul complet 5,4 s pour 40 500 rangs, première page 22 ms, page profonde 7 ms, filtres 23 ms, position 22 ms. Hors réseau et sans charge concurrente. Sans les villes, le volume calculé est plus petit.
- Après coup : zéro compte, fiche, réception, cote, rang ou décision sur staging, aucun cron. Outil de sécurité Supabase : aucun nouvel avertissement de chemin de recherche ; les RPC publiques sont signalées comme exécutables par `anon`, ce qui est voulu.

## Limites

- Aucune donnée réelle : la part de fiches au sexe inconnu et les catégories d'âge réelles sont à mesurer après la première collecte.
- Le sexe est un indice tiré des tableaux, pas une donnée déclarée : un joueur peut demander une correction à l'administrateur.
- Les libellés « Simple A » sans genre (tableaux ouverts) ne donnent aucun indice.
- Un mineur sans classe ABC n'a pas de province (sa déclaration est ignorée) : il figure au Canada et dans ses catégories d'âge seulement.
- Calibrations de l'étape 10 (moyenne d'équipe, seuil de 15) toujours à faire sur de vrais tournois avant d'ouvrir les classements au public.
- Le calcul complet (5,4 s pour 6 000 fiches) reste hors des lectures ; l'optimiser si le volume réel le justifie. Aucun test HTTP.
