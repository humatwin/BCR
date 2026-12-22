# Étape 11/20 • Classements BCR • 2026-12-15

Migration [17](../db/backend/17_rankings.sql), [retrait protégé](../db/rollback/17_rankings.down.sql), [tests](../db/tests/17_rankings.sql). Installée sur staging (`bcr_rankings_v1`, puis `bcr_rankings_v1_gender_fix`, `bcr_rankings_v1_province_only` et `bcr_rankings_v1_overall`), production inchangée.

Classement national Badminton Canada : migration [18](../db/backend/18_national_ranking.sql), [retrait protégé](../db/rollback/18_national_ranking.down.sql), [tests](../db/tests/18_national_ranking.sql). Installée sur staging (`bcr_national_ranking_v1`), aucune collecte programmée.

**Ce que l'app affiche** (décision du propriétaire, 2026-12-15) : seulement le classement BCR (Elo, ci-dessous) et le classement national de Badminton Canada, celui que les joueurs connaissent. Le classement ABC de Badminton Québec n'est pas affiché : ses résultats entrent déjà dans la cote BCR. Il reste lu en interne (province, indice de sexe).

## Décisions du propriétaire (recommandations retenues le 2026-12-15)

- **Cinq listes** à partir de la cote publiée (v2) : simple messieurs `MS`, simple dames `WS`, double messieurs `MD`, double dames `WD`, mixte `XD`. Le double messieurs et le double dames partagent la cote « double » du joueur ; la liste dépend de son sexe.
- **Sexe** déduit des tableaux genrés joués (« SM », « simple dames », « DD »… règle de l'étape 8, tous les matchs validés) et de la classe ABC (« A mas », « B fem »). Un seul sexe indiqué : retenu. Deux : conflit. Aucun : inconnu. Dans les deux derniers cas, la fiche reste hors des listes simple et double jusqu'à la décision de l'administrateur. Le mixte n'en a pas besoin.
- **Écartés** : cote provisoire (moins de 15 matchs dans la discipline) et **joueur inactif**, c'est-à-dire sans match reconnu dans la discipline depuis **12 mois**. La semaine du dernier match compte en entier. La cote reste visible sur la fiche. Une fiche suspendue (`player_settings.is_public = false`) est aussi retirée.
- **Province** : celle déclarée sur la fiche par un titulaire **majeur**, sinon `QC` pour un membre présent au classement ABC. Jamais déduite du tournoi. Les renseignements d'un compte mineur ou bloqué ne sont jamais utilisés (même règle que la fiche publique).
- **Pas de classement par ville.** Prévu dans le plan, retiré à la demande du propriétaire le 2026-12-15 : les classements par province suffisent. La ville déclarée sur la fiche n'est pas lue.
- **Catégorie d'âge** : un joueur figure dans la liste U15, U17, O35… s'il a joué un tableau de cette catégorie (match validé) dans les 12 derniers mois. Aucun âge n'est demandé ni affiché. Sa cote est la même que dans la liste générale.
- **Lecture publique**, sans compte, comme les fiches.
- **Général BCR** (`OM` messieurs, `OW` dames) : un classement d'ensemble par sexe. La valeur est la **moyenne des cotes classées** du joueur (simple, double, mixte, seulement celles qui figurent dans une liste). Un joueur classé dans une seule discipline y figure avec cette cote. Incertitude : moyenne des RD ; matchs : somme. Mêmes règles d'exclusion, de province et de catégorie d'âge. Un joueur au sexe inconnu ou en conflit n'y figure pas.

## Calcul

> Depuis la migration 42 (2026-12-20), les listes MD, WD et XD classent des paires : voir [classements par paires](classements-paires.md).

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
| `p_board` | `MS`, `WS`, `MD`, `WD`, `XD`, `OM` (général messieurs), `OW` (général dames) |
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

## Classement national Badminton Canada

Source : le classement officiel publié chaque semaine sur `badmintoncanada.tournamentsoftware.com` (accueil `ranking.aspx?rid=22`, puis les catégories 151 à 155). Le propriétaire a l'autorisation du site pour une lecture automatisée (consigne reçue : ne pas lire le fichier robots.txt). La collecte lit les cinq listes complètes, 100 lignes par page, avec une seconde de pause entre deux pages : environ 20 pages par semaine.

- **Une version par édition** (« 51-2026 » = semaine 51). Même édition que la version publiée : rien n'est relu (`unchanged`). Édition plus ancienne, titre de colonne ou de liste changé, pagination incohérente, page incomplète, ligne d'une autre forme, site muet ou volume inférieur à 70 % de la version précédente : la lecture est refusée (`rejected`, avec la raison) et **la version précédente reste affichée**.
- Rien n'est recalculé : rang, rang précédent, points et nombre de tournois sont ceux publiés. Les égalités de rang sont conservées.
- **Lien vers la fiche BCR** seulement si le numéro de membre publié correspond à une fiche ET que le nom normalisé est le même (jamais le nom seul) ; une fiche suspendue n'est jamais liée. Les numéros de membre ne sont jamais renvoyés à l'app. La province vient du préfixe du numéro (`QC…`, `ON…`).
- Collecte : `bcr_sync.refresh_national()` (privée). En production, tâche `bcr-national-weekly` chaque mercredi à 10 h UTC (5 h à Montréal en hiver, 6 h en été), migration [54](../db/backend/54_national_ranking_cron.sql), [retrait](../db/rollback/54_national_ranking_cron.down.sql). Aucune tâche sur staging.

### `bcr_national_rankings_v1`

Demande `{"p_board":"MS","p_province":null,"p_limit":50,"p_offset":0,"p_edition":null}`. `p_board` : `MS`, `WS`, `MD`, `WD`, `XD`. `p_province` : code de province ou `null` (les entrées dont au moins un joueur porte un numéro de cette province ; le rang reste le rang national). Une page suivante exige `p_edition` (reçu avec la première page).

```json
{"ok":true,"source":"Badminton Canada","edition":55212,"week":"51-2026","collected_at":"2026-…",
 "board":"MD","province":null,"total":402,"next_offset":50,
 "items":[{"rank":1,"previous_rank":1,"movement":"same","points":9760,"tournaments":3,
           "clubs":["The Glencoe Club","Drive Sports Badminton Club"],
           "players":[{"name":"…","province":"AB","id_bcr":null},{"name":"…","province":"AB","id_bcr":"BCR-…"}]}]}
```

Afficher « Source : Badminton Canada, semaine 51-2026 ». Sans édition publiée : `edition` nul et liste vide. Erreurs : `invalid_input`, `conflict` (nouvelle édition publiée entre deux pages, recharger la première).

`bcr_ranking_position_v1` ajoute `national` : les rangs de la fiche dans l'édition publiée, `[{"board":"MS","rank":12,"previous_rank":14,"movement":"up","points":5200,"week":"51-2026"}]` (vide si absente).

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

- Général BCR (`bcr_rankings_v1_overall`) : suite 17 rejouée avec succès, dont moyenne simple et mixte, joueur classé dans une seule discipline, trois disciplines, séparation par sexe.
- Classement national, suite `db/tests/18_national_ranking.sql` réussie sur staging puis annulée, sans aucun appel réseau (pages d'essai de même structure que le site) : lecture d'une ligne de simple, de double, d'un double à un seul nom, en-tête ignoré, ligne ou numéro anormal refusé ; première édition publiée sur deux pages (108 entrées) ; même édition inchangée sans relire les listes ; édition plus ancienne, titre changé, pagination incohérente, page incomplète, structure de ligne, volume trop faible et site muet refusés, version précédente conservée ; lecture invitée, liens sûrs (numéro et nom), numéro au nom différent et fiche suspendue non liés, aucun numéro de membre renvoyé, pagination avec édition, filtre par province, mouvements, noms accentués, paramètres refusés ; « Ma position » nationale ; nouvelle édition et refus d'une page de l'ancienne ; privilèges, RLS, fonction sécurisée.
- Migration 18 : seconde installation refusée, retrait refusé avec une lecture Badminton Canada présente, retrait à vide vérifié (« Ma position » de 17 restaurée avec ses droits, source `bc` retirée) puis annulé. Après coup : aucune lecture, fiche ou compte sur staging, aucun cron. Outil de sécurité Supabase : seuls les avis attendus (RPC publique exécutable par `anon`, table privée sous RLS sans politique).
- Lecture vérifiée sur de vraies pages du site enregistrées le 2026-12-15 (simple messieurs page 1 et double messieurs page 1, édition 51-2026) : 100 lignes chacune, rangs, rangs précédents, numéros, points, tournois et clubs corrects, y compris un double publié avec un seul joueur. Une première version du lecteur échouait : en PostgreSQL, le premier quantificateur décide de la gourmandise de tout le motif ; les motifs sont maintenant entièrement paresseux.

## Limites

- Aucune donnée réelle : la part de fiches au sexe inconnu et les catégories d'âge réelles sont à mesurer après la première collecte.
- Le sexe est un indice tiré des tableaux, pas une donnée déclarée : un joueur peut demander une correction à l'administrateur.
- Les libellés « Simple A » sans genre (tableaux ouverts) ne donnent aucun indice.
- Un mineur sans classe ABC n'a pas de province (sa déclaration est ignorée) : il figure au Canada et dans ses catégories d'âge seulement.
- Calibrations de l'étape 10 (moyenne d'équipe, seuil de 15) toujours à faire sur de vrais tournois avant d'ouvrir les classements au public.
- Le calcul complet (5,4 s pour 6 000 fiches) reste hors des lectures ; l'optimiser si le volume réel le justifie. Aucun test HTTP.
- Classement national : le 2026-12-15, après quelques lectures depuis l'environnement de développement, le site a répondu « page introuvable » à toutes les adresses venant de cet environnement. Depuis Supabase, il répond normalement.
- Première collecte réelle depuis staging, avec l'accord du propriétaire, dans une transaction annulée : **publiée, 2 005 entrées, édition 51-2026** (MS 571, WS 207, MD 498, WD 252, XD 477), toutes les pages lues sans anomalie. Un essai précédent avait été refusé sur une erreur interne passagère (`XX000`) dont le message n'était pas conservé : le refus garde maintenant le message d'origine (`bcr_national_ranking_v1_reason`, intégré au fichier). Rien n'a été gardé sur staging.
- **Collecte gardée sur staging** à la demande du propriétaire (2026-12-15), pour afficher le classement dans l'app : lot publié, 2 005 entrées, édition 51-2026, lisible par `bcr_national_rankings_v1` sans compte (vérifié en invité). Les gardes des suites de tests tolèrent désormais des lectures `bc` ; la suite 18 les met de côté dans sa transaction et elles reviennent à l'annulation. Suite 18 rejouée avec succès dans cet état ; les 2 005 entrées étaient intactes après coup. Le retrait de 18 refuse désormais de s'exécuter tant que ces lectures existent, comme prévu.
- Le lien vers la fiche BCR suppose que le numéro Badminton Canada est le même que le numéro de membre enregistré (`QC…`) : en production le 2026-12-22, 1 096 joueurs sur 1 238 numéros distincts sont reliés.
- **Première collecte en production** le 2026-12-22, avec l'accord du propriétaire : 2 005 entrées, édition 51-2026, lisible sans compte.
