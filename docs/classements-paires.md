# Classements BCR des doubles et du mixte par paires • 2026-12-20

Demande du propriétaire : en double messieurs (`MD`), double dames (`WD`) et double mixte (`XD`), chaque position du classement BCR est une **paire** et non un joueur seul. Le simple (`MS`, `WS`) et le Général BCR (`OM`, `OW`) restent individuels. Migration [42](../db/backend/42_pair_rankings.sql), [retrait](../db/rollback/42_pair_rankings.down.sql), [tests](../db/tests/42_pair_rankings.sql).

## Règles d'une paire classée

- Les deux partenaires ont joué **ensemble** au moins un match reconnu (tournoi reconnu, discipline classée, comme la cote v2) dans les 12 derniers mois, dans la discipline.
- Chacun figure lui-même dans la discipline : cote établie (15 matchs ou plus), actif depuis moins de 12 mois, fiche publique. En double, même sexe de classement pour les deux (sinon la paire attend la décision de l'administrateur sur le sexe, comme le simple).
- **Cote de la paire = moyenne des deux cotes individuelles** (décision de l'étape 10 : la force d'une paire est la moyenne de ses partenaires). Incertitude = racine de la somme des deux variances, divisée par deux.
- Ordre : cote décroissante, puis incertitude croissante, puis matchs joués ensemble, puis identifiants.
- Province : la paire figure dans la liste de la province de **chacun** de ses partenaires (même logique que le filtre du classement national). Catégorie d'âge : les **deux** partenaires ont joué un tableau de la catégorie dans les 12 derniers mois.
- `matches` = matchs reconnus joués ensemble ; `last_week` = dernière semaine jouée ensemble.
- Un joueur peut figurer dans **plusieurs paires** (un rang par partenaire), comme au classement de Badminton Canada.
- Variation : rang de la **même paire** à la fin de la semaine précédente.
- Jalons de rang (22, divisions) : les deux partenaires reçoivent le jalon (`refresh_partner_milestones_v1`, appelée par `refresh_v1` après les divisions).

## Contrats (compatibles avec l'app actuelle)

`bcr_rankings_v1` : nouveau champ `entry` (`pair` ou `player`) ; `rules` ajoute `pair_rating: "average"`, `pair_min_matches_each: 15`, `pair_together_within_months: 12` pour MD, WD et XD. Chaque item ajoute `kind` (`pair` ou `player`) et, pour une paire, `players` : deux objets `{id_bcr, name, province, rating, division}` dans l'ordre alphabétique. Pour les anciennes versions de l'app, `id_bcr` reste rempli (premier joueur) et `name` vaut « A / B » ; `division` vaut `null` pour une paire (elle est dans `players`), `province` vaut la province commune ou `null`.

`bcr_ranking_position_v1` : une position de double ou de mixte ajoute `partner` `{id_bcr, name}`. Un joueur peut avoir plusieurs positions dans une même liste (une par partenaire). Nouvel état de discipline `no_ranked_pair` : joueur établi et actif, sans paire classée.

`bcr_ranking_filters_v1` : `entry` ajouté ; chaque compte (`players`, doublé par `entries`) compte des paires pour MD, WD et XD.

La carte de partage (23, 29) lit les positions : le meilleur rang d'un joueur en double est celui de sa meilleure paire.

## À faire côté app (hors backend)

Afficher les deux noms et deux liens de `players` pour une paire, utiliser `rank` (et non `id_bcr`) comme identifiant de ligne, montrer le partenaire dans « Ma position ».

## Mesures sur staging (2026-12-20)

Paires classées au Canada : MD 269, WD 237, XD 276 (avant : 290, 202 et 282 joueurs). 7 968 semaines-paires. 156 joueurs figurent dans plus d'une paire de mixte. Actualisation des classements : environ 5 s de plus (lecture des places de la cote v2). Page de 50 paires : environ 350 ms, contre 300 ms pour une page de simple (la division par joueur coûte déjà l'essentiel).
