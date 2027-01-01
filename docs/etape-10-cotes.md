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

## Équité entre provinces • 2026-12-31 (67 et 68 sur le staging seulement)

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
- Les jalons de rang des semaines terminées (53) ne sont pas réécrits.
- Schéma d'essai `bcr_essai_cote` supprimé du staging le 2026-12-31 : les simulations ci-dessous sont à refaire à partir des observations si on veut les revoir.

### Avec toutes les provinces (67 et 68 ensemble)

251 tournois provinciaux de septembre 2025 à décembre 2026 lus sur le staging ([collecte](historique-ts.md)). Les identités ont été reliées dans le schéma d'essai seulement, avec les règles de `rapprocher_historique` : 54 978 matchs cotés au lieu de 20 351. Niveaux calibrés avant le 1er septembre 2026, mesures sur les matchs suivants.

| 6 276 matchs de Badminton Canada et du Québec | Aujourd'hui | 67 | 67 et 68 |
| --- | ---: | ---: | ---: |
| Erreur (plus bas est mieux) | 0,5466 | 0,5349 | **0,5165** |
| Bon gagnant prédit | 70,6 % | 72,3 % | **74,0 %** |
| Écart Québec, mêmes 231 matchs entre joueurs établis | −93 | −19 | **+1** |

Écart de chaque province dans la même échelle, joueurs d'au moins 8 matchs. Positif : sous-évaluée.

| | Québec | Ontario | C.-B. | Alberta | Autres |
| --- | ---: | ---: | ---: | ---: | ---: |
| Simple, aujourd'hui | −76 | +21 | +53 | +20 | −18 |
| Simple, 67 et 68 | +35 | +29 | +14 | −1 | −95 |
| Double, aujourd'hui | 0 | +18 | +55 | −85 | +12 |
| Double, 67 et 68 | +127 | +55 | −15 | −38 | −131 |
| Mixte, aujourd'hui | −77 | +38 | +36 | −7 | +10 |
| Mixte, 67 et 68 | +7 | +26 | +23 | +23 | −80 |

Au moins 15 matchs : 1 873 joueurs au lieu de 625. Moyennes de l'Alberta 1505, du Québec 1512, de l'Ontario 1527 et de la C.-B. 1533, au lieu de 1559 au Québec contre 1661 à 1717 ailleurs. Québécois dans le top 20 : 4 en simple, 3 en double, 3 en mixte (5, 12, 9 aujourd'hui).

**Ce qui reste injuste :**

- Tous les matchs entre le Québec et les autres comptés, joueurs récents compris, le Québec devient un peu sous-évalué : +67 (663 matchs), contre +7 aujourd'hui, où deux erreurs opposées s'annulaient (−93 entre joueurs établis, +70 pour les autres).
- Adultes du Québec : +314 contre les autres provinces, contre +102 aujourd'hui. 90 matchs seulement, donc peu de joueurs.
- Double : le Québec reste sous-évalué. Petites provinces (Manitoba, Atlantique, Saskatchewan) : surévaluées d'environ 100 points, trop peu de matchs avec le reste du pays.
- U11 : aucune version ne prédit mieux que le hasard (538 matchs).

### Mesure sur la version installée • staging, 2026-12-31

67, 68 et 74 à 76 installées, 340 tournois de toutes les provinces comptés depuis l'archive. Même méthode, sur les matchs depuis le 31 août 2026 ([script](../db/replay/mesure_justesse.sql), annulé à la fin).

| 6 347 matchs de Badminton Canada et du Québec | Formule d'aujourd'hui | Installée |
| --- | ---: | ---: |
| Erreur (plus bas est mieux) | 0,5490 | **0,5172** |
| Bon gagnant prédit | 71,3 % | **74,3 %** |

Écart de chaque province contre les autres, joueurs d'au moins 8 matchs. Positif : sous-évaluée.

| | Québec | Ontario | C.-B. | Alberta | Autres |
| --- | ---: | ---: | ---: | ---: | ---: |
| Matchs | 228 | 424 | 126 | 142 | 36 |
| Formule d'aujourd'hui | −78 | +35 | +61 | −14 | −44 |
| Installée | **+19** | **−6** | **+27** | **−1** | −128 |
| Installée, tournois provinciaux compris | +68 | +21 | −17 | −18 | −171 |

**Ce qui reste injuste.** Avec les tournois provinciaux (20 322 matchs, 69,0 % de bons gagnants), le Québec reste sous-évalué en double (+184, 76 matchs) et en mixte (+141, 35 matchs). Les petites provinces restent surévaluées (−171, 186 matchs) : leurs joueurs croisent trop peu le reste du pays. Ces deux groupes sont petits, donc les chiffres sont peu précis.

### Correction annuelle : essayée, non retenue

Mesures sur les 17 175 matchs depuis le 1er septembre 2026.

| Variante | Erreur | U11 | U13 | U17 et U19 | Adultes |
| --- | ---: | ---: | ---: | ---: | ---: |
| 67 et 68 | 0,5766 | 0,7516 | 0,6018 | 0,5684 | 0,5521 |
| Décalage par âge au 1er septembre | 0,5722 | 0,9620 | 0,6642 | 0,5386 | 0,5328 |
| Demi-décalage | 0,5677 | 0,8467 | 0,6262 | 0,5483 | 0,5387 |
| Incertitude des juniors relevée à 200 | 0,5734 | non mesurée | non mesurée | 0,5633 | 0,5518 |
| Âge dans le calcul des départs, sans saut annuel | **0,5621** | 0,8599 | 0,6075 | 0,5449 | 0,5421 |
| Le même, plus un demi-décalage annuel | 0,5626 | 0,9007 | 0,6214 | 0,5405 | 0,5370 |

Un saut annuel aide les plus vieux et nuit aux plus jeunes. Tenir compte de l'âge dès le départ prédit mieux, sans rien changer d'une saison à l'autre, et rend alors le saut inutile. Cette variante ne réduit presque pas les écarts entre provinces (+51 au lieu de +59 pour le Québec) et nuit aux U11 : gardée comme amélioration possible, 68 reste telle quelle.

### Divisions en pourcentage : seuils refaits une fois par saison

Parts essayées : Élite 2 %, Diamant 8 %, Platine 20 %, Or 30 %, Argent 25 %, Bronze 15 %, par discipline. Cotes de 67 et 68, du 24 août à la fin de décembre 2026.

| | Seuils actuels | Rang de la semaine | Seuils de la saison |
| --- | ---: | ---: | ---: |
| Élite / Diamant / Platine | 160 / 274 / 501 | 75 / 294 / 733 | 65 / 231 / 638 |
| Or / Argent / Bronze | 755 / 867 / 1 115 | 1 101 / 917 / 552 | 957 / 895 / 886 |
| Changements de division | 818 | 1 918 | 785 |
| dont sans avoir joué | 0 | 746 | 0 |

Conseil : seuils de la saison, calculés au début de septembre et fixes ensuite. En simple, au début de septembre 2026 : 1351, 1508, 1690, 1923, 2131 (double et mixte à moins de 50 points). Accepté par JN le 2026-12-31 et écrit : migration 69, [divisions](divisions.md).

### Avant toute installation en production

- **Place.** Un match complet prend environ 10 Ko (283 Mo pour 22 574 matchs en production). Les 34 600 matchs provinciaux en ajouteraient environ 350 Mo. Le plan gratuit permet 500 Mo en moyenne par mois pour toute l'organisation, et le staging en utilise déjà 543. JN a choisi le stockage compact, à 0 $, pour garder tous les matchs publiés, anciennes saisons comprises (scores et numéros lisibles sur trois tournois de 2010, 2015 et 2019). À prouver sur le staging.
- **Durée.** L'actualisation complète a pris 116 s sur le staging avec 29 473 matchs, pour une limite de 120 s. Elle doit être allégée avant d'ajouter 34 600 matchs, surtout avec la calibration hebdomadaire de 68.
- La même collecte provinciale est à faire en production, et le post Instagram sur la cote est à corriger.

### Saisons et règles françaises : essais et version retenue (79) • staging, 2026-12-31

JN : « fais comme la France » (la cote continue d'une saison à l'autre) et les anciennes saisons doivent servir à la cote. Mêmes 20 423 matchs depuis le 31 août 2026, niveaux calibrés avant cette date. Erreur / bon gagnant prédit.

| Version | Tous | Badminton Canada et Québec (6 378) | Entre provinces (1 577) | Adultes (4 049) |
| --- | ---: | ---: | ---: | ---: |
| 67, 68, 74 à 76 | 0,5727 / 69,1 % | 0,5165 / 74,4 % | 0,5313 / 73,7 % | 0,5508 / 72,3 % |
| Malus français (moins de 5 matchs) | 0,5694 / 69,3 % | 0,5145 / 74,5 % | 0,5295 / 73,7 % | 0,5488 / 72,3 % |
| Ajustement annuel français | 0,5650 / 69,9 % | 0,5097 / 75,1 % | 0,5274 / 74,2 % | 0,5452 / 72,9 % |
| Les deux | 0,5642 / 70,0 % | 0,5090 / 75,2 % | 0,5263 / 74,3 % | 0,5444 / 72,9 % |
| 2024-2025 en plus | 0,5488 / 70,7 % | 0,4847 / 75,9 % | 0,4919 / 75,7 % | 0,5135 / 74,5 % |
| Depuis 2022 | 0,5650 / 69,8 % | 0,5013 / 74,8 % | 0,5422 / 72,1 % | 0,5039 / 74,6 % |
| 2024-2025 et les deux règles | 0,5394 / 71,6 % | 0,4743 / 77,1 % | 0,4804 / 76,3 % | 0,5072 / 75,4 % |
| Depuis 2022, règles, incertitude d'au moins 150 | 0,5445 / 71,2 % | 0,4799 / 76,1 % | 0,5008 / 74,2 % | 0,4973 / 75,4 % |
| **79 installée** | **0,5383 / 71,6 %** | **0,4765 / 76,7 %** | **0,4856 / 76,4 %** | **0,5089 / 75,0 %** |

Une dizaine de variantes comparées sur la même période : le gain exact est un peu flatté.

**79** ([migration](../db/backend/79_rating_seasons.sql), [retrait](../db/rollback/79_rating_seasons.down.sql), [suite](../db/tests/79_rating_seasons.sql), [état de départ](../db/replay/etat_de_depart.sql)) : chacun part de sa cote de la fin d'août 2025 (12 837 états) ; un nouveau est ramené vers la moyenne de la saison finie, ce qui remplace l'ajustement annuel sans déplacer personne. Le malus est laissé de côté : 0,1 à 0,2 point, et il pénalise un joueur blessé.

**Ce qui reste injuste** (joueurs d'au moins 8 matchs, positif : sous-évalué) : Québec en double +134 (76 matchs), adultes du Québec +284 (58), Québec en tout +68 (423), petites provinces −188 (186). U11 : pas mieux que le hasard.

**À surveiller.** La moyenne baisse d'environ 70 à 120 points par saison, parce que les nouveaux sont plus faibles : les seuils de division suivent (saison 2026 : 1220, 1450, 1680, 1920, 2170). Actualisation complète avec calibration : 292 s au repos relatif, limite de 600 s ; sans nouveau match : 54 s. En septembre 2027, avancer l'état de départ d'une saison pour garder cette durée.

Classés : 2 123 joueurs sur le staging, 615 en production. Québécois dans le top 20 canadien, production puis staging : simple hommes 7 → 5, simple femmes 7 → 3, double hommes 11 → 2, double femmes 14 → 4, mixte 11 → 3.

### Calcul plus léger (80, 81)

[80](../db/backend/80_calibration_space.sql) vide les niveaux de calibration au lieu de les effacer ; [81](../db/backend/81_rating_space.sql) remplace les identifiants de 40 caractères par des rangs dans la table de travail. Staging : mêmes empreintes de cotes et de niveaux, calcul complet en 85 s au lieu de 274 s, 46 Mo de travail. Retraits dans `db/rollback`, [suite](../db/tests/80_calibration_space.sql).

### Double et adultes du Québec : pas de correction • staging, 2026-12-31

Demande de JN : réduire l'écart en double et chez les adultes, par une règle identique pour tous. Essai : ajustement global de tous les matchs reconnus depuis 2022 (Bradley-Terry, poids divisé par e après un an, rappel de chaque discipline vers la moyenne du joueur), arrêté fin août, puis prédiction de l'automne. Joueurs d'au moins 8 matchs. Points à ajouter au Québec, ± erreur type.

| | Automne 2024, global | Automne 2025, global | Automne 2026, global | Automne 2026, cote installée |
| --- | ---: | ---: | ---: | ---: |
| Québec en tout | +12 ± 16 | +4 ± 15 | +87 ± 19 | +74 ± 20 |
| Double | +23 ± 38 | −8 ± 39 | +170 ± 41 | +159 ± 45 |
| Adultes | +78 ± 38 | +1 ± 44 | +220 ± 49 | +251 ± 52 |

- L'écart n'existe pas les deux automnes d'avant avec la même méthode, et aucune des deux méthodes ne pouvait prévoir celui de 2026 : ce n'est pas un défaut de formule mesurable.
- Adultes : 75 des 79 matchs viennent de deux tournois (Atlantic Junior/Senior Elite, Québec Open). Erreur type par tournoi : ± 180 points.
- L'autre moitié de l'écart vient des joueurs de l'Atlantique, surévalués : −191 ± 37 (global), −280 ± 38 (installée).
- Mélange moitié-moitié des deux méthodes, mêmes 10 556 matchs : erreur 0,4983 au lieu de 0,5015, 75,4 % au lieu de 75,2 % ; entre provinces 0,4784 au lieu de 0,4895. L'écart du Québec ne bouge pas (+77). Gain faible, non installé.
- Non fait : la même mesure par région sur 2024 et 2025, et la cote installée rejouée sur ces deux automnes.

Décision proposée : ne rien corriger, mesurer de nouveau au printemps 2027 avec les championnats nationaux.

### 82 • Un match par ligne • staging, 2027-01-01

`seats_v1` répétait tout le match pour chacun de ses joueurs. [82](../db/backend/82_seats_space.sql) range le match dans `matches_v1` et la place de chacun dans `places_v1` ; `seats_v1` devient une vue de mêmes colonnes et de mêmes valeurs. Seule `refresh_seats_v1` change d'écriture. Le retrait est dans `db/rollback/82_seats_space.down.sql`.

- **Place** : 135 Mo avant, 60 après, pour 190 244 places et 66 841 matchs. Base du staging : 355 Mo avant, 276 après.
- **Mêmes lignes** : la migration compare les empreintes des 190 244 lignes avant de retirer l'ancienne table.
- **Mêmes cotes** : calcul forcé au complet avec l'ancienne table (retrait appliqué) puis la nouvelle : cotes, rangs, divisions et paires identiques. 2 min 52 s puis 2 min 05 s. Un calcul ajoute encore 60 Mo pendant son travail.
- **Mêmes pages** : 17 fiches et 15 tournois, 15 sortes de lectures, mêmes empreintes. Seule la carte de profil diffère, car sa date « depuis » a changé à minuit entre les deux mesures. Temps hors charge égaux ou plus courts (duels : 603 ms puis 359 ms en moyenne).
- **Suite** [82](../db/tests/82_seats_space.sql) réussie, retrait essayé, le tout dans des transactions annulées.
- **Production, non installée** : installation estimée à une minute et 65 Mo de plus pendant ce temps ; base attendue de 374 à environ 300 Mo.
