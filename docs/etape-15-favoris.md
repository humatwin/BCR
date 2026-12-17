# Étape 15/20 • Joueurs favoris et carte de partage

La migration [23](../db/backend/23_favorites.sql) permet à tout compte BCR de mettre des fiches joueurs en favori, place les tournois du joueur et de ses favoris en tête de la liste des tournois et fournit une carte publique pour partager une fiche sur Instagram. Elle réutilise la table `bcr_app.favorites` de l'étape 1. Aucun cron, fournisseur ni coût. Installée sur staging le 2026-12-16 (`bcr_favorites_v1`).

## Décisions du propriétaire • 2026-12-16

Le plan initial (fil d'actualité, J'aime, commentaires) a été écarté par le propriétaire. L'étape retenue :

1. **Favoris** : un joueur, un parent, un entraîneur ou un photographe peut mettre une fiche joueur en favori. Un favori ne donne aucun droit sur la fiche (la tutelle garde sa propre preuve, étape 1). Le nombre d'abonnés d'une fiche n'est ni calculé ni affiché.
2. **Trouve un joueur** : les favoris s'affichent pour ouvrir la fiche plus vite.
3. **Tournois** : les tournois du joueur d'abord, puis ceux où jouent ses favoris, puis les autres. La priorité vaut pour un tournoi en cours ou terminé depuis 14 jours au plus (heure de Montréal), fenêtre validée par le propriétaire. Les plus anciens restent à leur date avec la mention des favoris.
4. **Partage Instagram** : l'app dessine l'image en format story (1080 × 1920) à partir d'une seule fonction publique, pour sa propre fiche comme pour celle d'un autre.

Limite connue : les inscriptions aux tournois ne sont pas collectées. Un tournoi n'est donc reconnu comme « le mien » ou « celui d'un favori » qu'à partir d'un match publié du joueur (`bcr_actif.participations`), jamais avant le premier match.

Correctif : la règle de suivi de l'étape 1 (`bcr_app.can_follow`) exigeait un réglage public explicite, alors que l'étape 5 a rendu le répertoire public par défaut. Presque toutes les fiches étaient donc refusées. La règle suit désormais `bcr_app.directory` : seule une suspension explicite (`player_settings.is_public=false`) refuse une fiche, sauf pour un parent qui en a la tutelle vérifiée. La suite 06 a été adaptée en conséquence.

## Transport

Comme les étapes précédentes : `POST /rest/v1/rpc/<nom>` avec la clé publiable et, pour les fonctions de compte, `Authorization: Bearer <JWT>`. Vérifier le statut HTTP et le champ `ok`. Les refus sont des réponses `{"ok":false,"code":…,"message":{"fr":…,"en":…}}`. Les identifiants ci-dessous sont fictifs.

## Fonctions

| RPC | Accès | Usage dans l'app |
| --- | --- | --- |
| `bcr_favorite_set_v1` | session | Étoile sur une fiche : ajouter ou retirer |
| `bcr_favorites_v1` | session | « Trouve un joueur » : liste des favoris |
| `bcr_favorite_state_v1` | session | État des étoiles d'une fiche ou d'une page de résultats |
| `bcr_find_events_v2` | invités et sessions | Onglet Tournois : remplace `bcr_find_events_v1` (qui reste disponible) |
| `bcr_profile_card_v1` | invités et sessions | Bouton « Partager sur Instagram » d'une fiche |

### `bcr_favorite_set_v1`

Demande `{"p_player":"BCR-…","p_favorite":true}` (`p_favorite` vaut `true` par défaut ; `false` retire). Répéter la même demande ne change rien.

```json
{"ok":true,"id_bcr":"BCR-00000000-0000-4000-8000-000000000002","favorite":true,"count":12,"limit":500}
```

| Code | Cas |
| --- | --- |
| `session_required` | Sans session confirmée, ou compte suspendu |
| `onboarding_required` | Inscription BCR non terminée |
| `invalid_input` | Fiche absente ou trop longue (60 caractères), `p_favorite` nul |
| `rate_limited` | Plus de 60 ajouts ou retraits par minute |
| `unavailable` | Fiche inconnue ou suspendue (sauf tutelle vérifiée) |
| `own_profile` | Sa propre fiche (officielle ou amateur) |
| `favorites_full` | 500 favoris atteints |

Le retrait d'une fiche devenue suspendue reste possible.

### `bcr_favorites_v1`

Demande `{"p_limit":50,"p_offset":0}` (limite 1 à 100). Ordre alphabétique. Une fiche suspendue disparaît de la liste sans perdre le favori, et revient si la suspension est levée. `avatar` est l'identifiant de la photo de profil publiée d'un titulaire majeur, à charger avec `bcr_media_url_v1` comme sur la fiche ; sinon `null`.

```json
{"ok":true,"total":12,"limit":500,"items":[
 {"id_bcr":"BCR-00000000-0000-4000-8000-000000000002","name":"Éloïse Jean-Pierre","kind":"competition",
  "avatar":null,"since":"2026-12-16T20:10:00Z"}]}
```

### `bcr_favorite_state_v1`

Demande `{"p_players":["BCR-…","BCR-…"]}` (1 à 50 fiches). Renvoie celles qui sont en favori : `{"ok":true,"favorites":["BCR-…"]}`. Un parent voit l'étoile d'une fiche suspendue dont il a la tutelle.

### `bcr_find_events_v2`

Mêmes paramètres et mêmes bornes que v1 : `{"p_query":null,"p_limit":20,"p_offset":0}` (recherche de 2 à 100 caractères dans le titre). Un invité ou un compte sans favori ni match récent reçoit exactement l'ordre de v1 (date de début décroissante).

```json
{"ok":true,"priority_days":14,"items":[
 {"id":"…","title":"Élite ABC #3","starts_on":"2026-12-13","ends_on":"2026-12-14","relation":"mine",
  "favorites":[],"favorites_count":0},
 {"id":"…","title":"Circuit junior","starts_on":"2026-12-06","ends_on":"2026-12-07","relation":"favorite",
  "favorites":[{"id_bcr":"BCR-…","name":"Éloïse Jean-Pierre"}],"favorites_count":1},
 {"id":"…","title":"Tournoi de Noël","starts_on":"2026-12-20","ends_on":"2026-12-21","relation":null,
  "favorites":[],"favorites_count":0}]}
```

- `relation` : `mine` (une de ses fiches y a un match publié), `favorite` (un de ses favoris), `null` sinon. Seulement pour un tournoi en cours ou terminé depuis 14 jours au plus.
- `favorites` : au plus 5 noms, par ordre alphabétique ; `favorites_count` donne le total. Présents aussi pour les tournois plus anciens.
- Suggestion d'affichage : une section « Mes tournois » pour `mine`, puis « Mes favoris » pour `favorite`, puis la liste habituelle.

### `bcr_profile_card_v1`

Demande `{"p_player":"BCR-…"}`. Lecture publique qui reprend `bcr_profile_v1` et `bcr_ranking_position_v1` : les champs personnalisés d'un compte mineur restent masqués aux tiers, une fiche suspendue est refusée, et les divisions de la migration 22 apparaîtront dans `ratings` dès son installation. Aucun numéro de membre, biographie, révision ni droit d'édition.

```json
{"ok":true,"id_bcr":"BCR-…","name":"Éloïse Jean-Pierre","kind":"competition",
 "avatar":"00000000-0000-4000-8000-0000000000aa","cover":null,"club":"Club de Sherbrooke","city":"Sherbrooke",
 "province":"QC","instagram":"https://instagram.com/eloise",
 "ratings":[{"pool":"doubles","rating":1712.4,"uncertainty":61.2,"matches":48,"version":"bcr-glicko2-v2","provisional":false}],
 "rankings":[{"board":"WD","scope":"canada","area":null,"age":null,"rank":12,"previous_rank":14,"movement":"up","of":340}],
 "national":[{"board":"WD","rank":31,"previous_rank":31,"movement":"same","points":5200,"week":"51-2026"}],
 "season":{"since":"2025-12-16","matches":24,"wins":17,"losses":7},
 "snapshot":"2026-12-15T09:00:00Z"}
```

#### `headline` : meilleur classement à afficher (migration 29, 2026-12-17)

La carte renvoie aussi `headline`, le texte à mettre en gros sur la story. Il décrit le **meilleur** classement de la fiche avec sa vraie portée, pour éviter un « #1 » ambigu (demande du propriétaire : un joueur #1 au Québec ne doit pas paraître #1 d'un club ou d'une ville).

```json
"headline":{"rank":1,"of":308,"board":"MS","scope":"canada","area":null,"age":null,"source":"bcr","week":null,
  "label":{"fr":"#1 au Canada","en":"#1 in Canada"},
  "detail":{"fr":"Simple messieurs · Classement BCR","en":"Men's singles · BCR ranking"}}
```

- Candidats : tous les rangs de `bcr_ranking_position_v1` (BCR, Canada ou province, toutes catégories ou catégorie d'âge) et les rangs officiels de Badminton Canada (`source:"badminton_canada"`, `of` nul, `week` = édition).
- Choix : le plus petit rang. À rang égal : Canada avant province, toutes catégories avant une catégorie d'âge, Badminton Canada avant BCR, puis simple, double, mixte et général.
- Libellés prêts à afficher en français et en anglais, avec la bonne préposition (« au Québec », « en Ontario », « à l'Île-du-Prince-Édouard ») et la catégorie d'âge (« #1 U15 en Ontario »). Jamais de club ni de ville : les classements BCR n'en ont pas.
- `headline` vaut `null` sans aucun rang ; l'app affiche alors la meilleure cote, comme aujourd'hui.
- Usage conseillé : `label` en très gros, `detail` en dessous. Les autres champs de la carte ne changent pas.

Codes : `invalid_input` (paramètre nul ou trop long), `unavailable` (fiche inconnue ou suspendue). `season` compte les matchs validés des 365 derniers jours (heure de Montréal). `rankings` ne garde que les rangs du Canada toutes catégories d'âge ; `national` vient du classement de Badminton Canada.

### Partage sur Instagram (côté app)

L'app compose l'image (par exemple avec `ImageRenderer` en SwiftUI) puis l'envoie à Instagram Stories par le schéma `instagram-stories://share` et le presse-papiers, comme le décrit la documentation de Meta. Meta exige un identifiant d'app Facebook, gratuit. Le logo BCR et les mentions provisoires (cote provisoire sous 15 matchs) restent visibles. Un lien de retour vers BCR dans la story exigera une page web publique, non prévue à cette étape.

## Performance (staging, 2026-12-16, sans charge concurrente)

Compte fictif avec 500 favoris parmi les joueurs les plus actifs, données réelles de staging (848 tournois, 58 092 participations), mesure dans une transaction annulée : `bcr_find_events_v2` première page 72 ms (49 ms en page profonde ; v1 : 2 ms), `bcr_favorites_v1` 100 lignes 16 ms, `bcr_profile_card_v1` 17 à 21 ms une fois le cache chaud (233 ms au premier appel à froid). Un compte avec quelques favoris coûte bien moins.

## Tests

- Suite [`db/tests/23_favorites.sql`](../db/tests/23_favorites.sql) réussie sur staging, d'abord dans la même transaction que la migration, puis après l'installation, chaque fois annulée : droits (invités, tables fermées, RLS) ; sessions refusées (invité, sans inscription, compte suspendu) ; ajout sans réglage public, répétition, propre fiche officielle et amateur, fiche suspendue ou inconnue, paramètres invalides ; liste alphabétique, pagination, fiche suspendue masquée puis retirée, aucun numéro de membre ; état des étoiles ; parent avec tutelle d'une fiche suspendue, entraîneur, mineur, aucun droit créé ; plafond de 500 (refus, favori existant, retrait puis ajout) ; débit de 60 par minute puis rétabli ; tournois pour un invité (ordre identique à v1), priorité « les miens », puis favoris, limite de 14 jours incluse et 15 jours exclue, tournoi ancien mentionné sans priorité, favori suspendu ignoré, six favoris pour cinq noms, pagination, recherche ; carte publique (club, ville, province, bilan de l'année sur trois matchs dont un trop ancien), aucun champ privé, mineur masqué pour un tiers mais visible pour lui-même, fiche suspendue ou inconnue ; règle de suivi et vue `visible_favorites`.
- Retrait protégé : refusé avec un favori, retrait à vide réussi, règle de l'étape 1 restaurée (une fiche sans réglage redevient refusée), le tout annulé.
- Staging après coup : 0 favori, 53 tables bcr_app, toutes sous RLS.

Non vérifié : appel HTTP avec un vrai JWT, rendu de l'image et envoi réel vers Instagram (côté app).
