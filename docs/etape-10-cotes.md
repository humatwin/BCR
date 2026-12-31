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

## Équité entre provinces • 2026-12-31 (migration 67, non installée)

Question de JN : les ABC n'existent qu'au Québec, la cote est-elle juste partout ? Lecture de la production, sans écriture :

- Règle : Badminton Québec compte (ABC et Junior), aucune autre fédération provinciale. Dix tournois de l'Ontario, de la C.-B., de l'Alberta, du Manitoba et de l'Î.-P.-É. (décembre 2026, environ 2 000 matchs) restent en attente. Ceux de la saison 2025-2026 n'ont jamais été lus : la reprise de l'historique ne lit que les tournois reconnus.
- Simple, matchs Québec contre hors Québec entre joueurs d'au moins 8 matchs cotés (340 matchs) : 46,5 % de victoires pour le Québec, contre environ 58 % attendues par la cote, sans tenir compte de l'incertitude des cotes. À confirmer avec un groupe témoin.
- Joueurs cotés en simple ayant 15 matchs : Québec 33 %, Ontario 22 %, C.-B. 10 %, Alberta 8 %.

La [migration 67](../db/backend/67_provincial_events.sql) ([retrait](../db/rollback/67_provincial_events.down.sql), [suite](../db/tests/67_provincial_events.sql)) reconnaît chaque fédération par son nom exact, organisme `provincial`. Clubs, circuits privés et échelles restent en attente partout. Elle ne corrige pas à elle seule l'écart mesuré : le départ de tous à 1500, quel que soit le niveau du tableau, est à simuler.
