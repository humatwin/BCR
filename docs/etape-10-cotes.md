# Étape 10/20 • Cote BCR Glicko-2 v2 • 2026-12-15

Migration [16](../db/backend/16_ratings_v2.sql), [retrait protégé](../db/rollback/16_ratings_v2.down.sql), [tests](../db/tests/16_ratings_v2.sql). Installée sur staging (`bcr_ratings_v2`, puis `bcr_ratings_v2_path_fix`), production inchangée.

## Décisions du propriétaire

- **Trois cotes par joueur** : simple, double et mixte, indépendantes. La v1 mélangeait double et mixte.
- **Force d'une paire = moyenne des deux partenaires** (demande initiale), au lieu du modèle additif de la v1.
- **Statut provisoire sous 15 matchs**, compté séparément dans chaque discipline. Le chiffre reste affiché avec la mention « provisoire ». Les cotes provisoires seront écartées des classements de l'étape 11.
- **Seuls les tournois de Badminton Canada, Badminton Québec (ABC) et RSEQ comptent.** Règle prudente plus validation de l'administrateur (voir plus bas).
- Seuls les matchs tournamentsoftware validés comptent, comme avant : forfaits, abandons et statuts particuliers exclus, matchs amateurs filmés jamais. Une correction à la source relance un recalcul complet.
- Inactivité : la cote ne baisse pas, son incertitude grandit chaque semaine sans match (comme en v1). « Inactif, donc absent des classements » sera traité à l'étape 11.

## Ce qui change

| Élément | v1 (`bcr-glicko2-v1`) | v2 (`bcr-glicko2-v2`) |
| --- | --- | --- |
| Disciplines | `singles`, `doubles` (mixte inclus) | `singles`, `doubles`, `mixed` |
| Double | rival équivalent = somme des adversaires − partenaire, incertitude = racine de la somme des trois variances | rival équivalent = ma cote + (moyenne adverse − moyenne de ma paire), incertitude = racine de la somme des trois variances ÷ 2 |
| Tournois | tous les matchs validés | tournois reconnus seulement |
| Discipline à classer | comptée en double si quatre joueurs | exclue jusqu'au classement (règle ou administrateur, étape 8) |
| Provisoire | non | `total < 15` dans la discipline |

Paramètres identiques : départ 1500, RD 350, volatilité 0,06, tau 0,5, semaines lundi-dimanche de Montréal, RD augmentée pendant les semaines sans match (plafond 350). En simple, la formule est inchangée : les tests vérifient des valeurs identiques à la v1 pour les mêmes matchs.

La v1 reste calculée à chaque actualisation, pour comparaison et pour `bcr_ratings_v1`, qui ne change pas. La v2 devient la version publiée : vues `bcr_app.rating_history` et `bcr_app.ratings` (colonne `provisional` ajoutée), donc `bcr_profile_v1` (champ `ratings`) et la chronologie.

Les deux formules de double sont des extensions BCR. Elles doivent être calibrées sur de vrais tournois avant d'ouvrir des classements publics.

## Tournois reconnus

Ordre de décision pour chaque tournoi :

1. Décision de l'administrateur (`bcr_app.rating_events`), prioritaire.
2. Règle sur le calendrier collecté (`bcr_sync.tournaments`, titre et organisateur, accents et majuscules ignorés) :
   - organisateur contenant « Badminton Canada » → `canada` ;
   - organisateur contenant « Badminton Québec », ou mot « ABC » dans le titre → `quebec` ;
   - mot « RSEQ » dans l'organisateur ou le titre → `rseq`.
3. Matchs historiques (lot1) : compétitions tirées des classements ABC et canadiens, reconnues (`ranking_history`) sauf exclusion.
4. Sinon : **en attente**, donc exclu de la cote jusqu'à la décision de l'administrateur.

Sur tournamentsoftware, l'organisateur affiché est souvent le club hôte, même pour une étape ABC. Les noms réels n'ont pas encore été lus (production inaccessible ici, staging vide) : vérifier la liste en attente après la première vraie collecte.

## RPC

### `bcr_ratings_v2` (session requise, comme la v1)

Demande `{"p_player":"BCR-…","p_pool":"mixed","p_limit":25,"p_offset":0,"p_snapshot":null}`. `p_pool` : `singles`, `doubles` ou `mixed`. Pagination et erreurs identiques à `bcr_ratings_v1` (`22023` paramètre invalide, `PT409` instantané changé).

```json
{"player":"BCR-…","snapshot":"2026-…","pool":"mixed","version":"bcr-glicko2-v2","provisional_below":15,
 "current":{"rating":1562.31,"rd":201.4,"matches":2,"provisional":true,"week":"2025-01-13"},
 "next_offset":null,
 "items":[{"period_start":"2025-01-13","rating":1562.31,"rd":201.4,"volatility":0.05999,"played":1,"total":2,"provisional":true}]}
```

`current` vaut `null` tant que le joueur n'a aucun match reconnu dans la discipline : afficher « pas encore de cote », jamais 1500.

### `bcr_profile_v1` et `bcr_profile_timeline_v1` (invités)

Mêmes signatures. `ratings` liste maintenant jusqu'à trois cotes (`pool` : `singles`, `doubles`, `mixed`) avec `version` = `bcr-glicko2-v2` et `matches` ; une cote est provisoire si `matches < 15`. Les périodes de la chronologie portent `"provisional": true|false`.

### `bcr_admin_rating_events_v1` (administrateur)

Demande `{"p_status":"pending","p_limit":50,"p_offset":0}`. `p_status` : `pending`, `included`, `excluded` ou `all`. Chaque élément : `event`, `title`, `organizer`, `first_day`, `last_day`, `matches`, `included`, `body`, `decided_by` (`admin`, `rule`, `ranking_history` ou `null`), `status`.

### `bcr_admin_set_rating_event_v1` (administrateur)

| Demande | Effet |
| --- | --- |
| `{"p_event":"<uuid>","p_action":"include","p_body":"quebec","p_note":"Étape ABC"}` | Le tournoi compte. Organisme obligatoire : `canada`, `quebec` ou `rseq`. |
| `{"p_event":"<uuid>","p_action":"exclude","p_note":"Tournoi de club"}` | Le tournoi ne compte pas, même si la règle le reconnaît. |
| `{"p_event":"<uuid>","p_action":"reset"}` | Retour à la règle automatique. |

Réponse `{"ok":true,"event":"…","action":"include","applies_at_next_refresh":true}`. L'effet s'applique à la prochaine actualisation des statistiques (`bcr_stats.refresh_v1()`). Erreurs : `role_denied`, `invalid_input`, `event_unavailable`.

## Tests

- Suite `db/tests/16_ratings_v2.sql` réussie sur staging puis annulée : règle des tournois (accents, majuscules, mot ABC partiel, vide), seuil de 15, historique reconnu ; v1 complète et v2 filtrée (tournoi non reconnu et libellé à classer exclus) ; simple identique à la v1 ; mixte séparé ; moyenne d'équipe vérifiée par calcul indépendant en semaine 1 (nouveaux joueurs) et semaine 2 (cotes différentes) ; v1 et v2 différentes en double ; relecture identique ; passage du provisoire à 15 matchs ; RPC, pagination, discipline invalide, chronologie et fiche publique ; décisions de l'administrateur (refus non-administrateur, validations, inclusion, exclusion, application à l'actualisation, retour à la règle) ; correction tardive et reconstruction vide ; privilèges, RLS, fonctions sécurisées.
- Régressions rejouées sur l'état installé et annulées : 03 (Glicko-2 v1, cas de référence de Glickman), 04 (API joueur) et 10 (profils). La suite 10 donne désormais un organisateur reconnu à son tournoi d'essai, sinon la chronologie n'a plus de cote.
- Seconde installation refusée, retrait refusé avec une décision, retrait à vide vérifié (actualisation v1, vues, chronologie de 14 et droits restaurés) puis annulé.
- Après coup : zéro compte, fiche, réception, cote ou décision, aucun cron, 35 tables bcr_app sous RLS. Outil de sécurité Supabase : seul nouvel avertissement (chemin de recherche de `provisional_v2`) corrigé par `bcr_ratings_v2_path_fix`.
- Suite 14 non rejouée : elle ne contrôle aucune cote et 16 garde les champs de match de la chronologie.

## Limites

- Aucune calibration sur des données réelles : la moyenne d'équipe et le seuil de 15 restent à valider sur de vrais tournois avant les classements publics.
- Noms d'organisateurs réels non lus. Un tournoi reconnu à tort par le mot « ABC » peut être exclu par l'administrateur.
- La fiche publique ne porte pas de champ `provisional` explicite (seulement `matches`) pour ne pas réécrire `bcr_profile_v1` ; la règle est `matches < 15`.
- Aucun test HTTP réel.

## Équité entre provinces • 2026-12-31 (migrations 67 et 68, non installées)

Question de JN : les ABC n'existent qu'au Québec, la cote est-elle juste partout ? **Non.** Mesures sur le staging (20 351 matchs reconnus, du 13 septembre 2025 au 20 décembre 2026), dans un schéma d'essai privé. Rejouer la formule actuelle redonne exactement les 25 648 lignes publiées.

### Constat

« Écart » : points à ajouter à la cote du Québec pour que l'attendu, incertitudes comprises, égale le réel. Joueurs d'au moins 8 matchs cotés dans la discipline.

| Simple, toute la période | Matchs | Réel | Attendu | Écart |
| --- | ---: | ---: | ---: | ---: |
| Québec contre hors Québec | 376 | 46,8 % | 58,5 % | −117 (z = −5,1) |
| Témoin : favori, Québec contre Québec | 2 407 | 75,7 % | 70,5 % | +53 |
| Témoin : favori, hors Québec entre eux | 671 | 74,1 % | 69,8 % | +43 |

- Ce n'est pas l'effet des favoris : à l'intérieur de chaque groupe, ils gagnent plus que prévu, pas moins.
- Toutes disciplines, l'écart vient des tournois de Badminton Canada (−149) et des catégories juniors. Il est nul dans les tournois du Québec (+7) et chez les adultes (38 matchs seulement).
- Cause : tout nouveau joueur partait à 1500, en classe C comme dans un championnat national. Les deux circuits se croisent trop peu pour se corriger ensuite.
- Couverture : Badminton Québec compte, aucune autre fédération provinciale. En production, dix tournois de l'Ontario, de la C.-B., de l'Alberta, du Manitoba et de l'Î.-P.-É. (décembre 2026, environ 2 000 matchs) sont en attente. Ceux de 2025-2026 n'ont jamais été lus, sauf ceux affichés sous Badminton Canada. En simple, 33 % des joueurs cotés du Québec ont 15 matchs, contre 22 % en Ontario, 10 % en C.-B. et 8 % en Alberta.

### Corrections

- [67](../db/backend/67_provincial_events.sql) ([retrait](../db/rollback/67_provincial_events.down.sql), [suite](../db/tests/67_provincial_events.sql)) : chaque fédération provinciale est reconnue par son nom exact, organisme `provincial`. Clubs, circuits privés et échelles restent en attente partout.
- [68](../db/backend/68_draw_starts.sql) ([retrait](../db/rollback/68_draw_starts.down.sql), [suite](../db/tests/68_draw_starts.sql)) : le départ d'un joueur est le niveau des autres inscrits de ses premiers tableaux, ramené vers 1500 par un inscrit fictif. Les niveaux viennent de quatre passes complètes sur les semaines terminées, refaites une fois par semaine. La province n'est jamais lue.

Contrôle sur des matchs que le calcul des niveaux n'avait pas vus (calibration avant le 1er septembre 2026, 6 262 matchs ensuite) :

| Variante | Erreur, tous les matchs | Erreur, Québec contre hors Québec | Écart Québec, 8 matchs et plus (231) |
| --- | ---: | ---: | ---: |
| Actuelle | 0,5465 | 0,5617 | −93 (z = −3,2) |
| Niveau du tableau sans calibration | 0,5352 | 0,5500 | −89 |
| Cote finale du joueur comme départ, 8 passes | 0,5983 | 0,5802 | −63 |
| **Retenue (68)** | **0,5303** | **0,5200** | **−48 (z = −1,6)** |

Erreur : perte logarithmique, plus bas est mieux. Une vingtaine de variantes ont été comparées sur cette même période : le gain exact est donc un peu flatté. Second contrôle, calibration avant le 1er février 2026 puis matchs de février à août, avec une variante presque identique : écart de −175 à −105, erreur de 0,5670 à 0,5505. **La correction réduit l'écart de moitié environ, elle ne le supprime pas.**

### Effet de 68 seule sur le staging, cotes d'au moins 15 matchs

| | Avant | Après |
| --- | ---: | ---: |
| Cote moyenne, Québec (916 cotes) | | −82 |
| Ontario (271), Alberta (52), C.-B. (57) | | +71, +83, +68 |
| Bronze / Argent / Or | 214 / 303 / 396 | 364 / 254 / 306 |
| Platine / Diamant / Élite | 265 / 98 / 28 | 191 / 120 / 69 |
| Québécois dans le top 20 : simple, double, mixte | 5, 12, 9 | 5, 8, 5 |
| Québécois dans le top 100 : simple, double, mixte | 51, 61, 51 | 29, 44, 35 |

Au Québec, les cotes de 1850 et plus perdent 14 points en moyenne, celles sous 1550 en perdent 104. L'ordre entre Québécois change peu (corrélation de 0,91 à 0,94). Les seuils de divisions ne sont pas modifiés ; Élite plus que double, à revoir si 68 est installée.

### Vérifications et limites

- 68 essayée sur le staging dans une transaction annulée : mêmes cotes que la simulation indépendante (écart maximal 2·10⁻⁹ sur 25 648 lignes). Durée : 7 s aujourd'hui, 11,5 s ensuite, 28 s à la première actualisation de la semaine.
- Suites 67 et 68, secondes installations refusées, retraits et réinstallations : réussis sur PostgreSQL 16 local avec un simulacre des dépendances. La suite 68 refait le calcul à la main.
- Une fois par semaine, la cote d'un joueur qui n'a pas joué peut bouger un peu : 2 points en moyenne, 32 au plus entre deux semaines, mesuré avec une variante presque identique. Les cotes passées sont recalculées aussi.
- La suite 16 suppose un départ à 1500 et l'égalité avec la v1 en simple : elle décrit l'état d'avant 68.
- Effet de 67 non mesuré : le staging n'a aucun match de ces tournois. Les jalons de rang des semaines terminées (53) ne sont pas réécrits.
- Schéma d'essai `bcr_essai_cote` sur le staging : privé, à supprimer après la décision de JN.
