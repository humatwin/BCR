# BCR Android · Reprise du travail

**Étape 0 validée. Étape 1 documentée. Arrêt avant l’étape 2, en attente de l’accord explicite du propriétaire.**

26 décembre 2026 · `/Users/jeen.nico/BCR-android` · branche locale `android`

[Plan proposé](PLAN.md) · [Tableau des écrans](AUDIT.md) · [Tests et captures](VERIFICATIONS.md) · [Textes FR/EN](TEXTES-FR-EN.md) · [Appels serveur](CONTRATS.md) · [Besoins serveur](BESOINS-SERVEUR.md) · [Décisions](DECISIONS.md)

## Fait

### Étape 0 · Audit validé au commit `33445d0`

- Clone limité à `dev/frontend`, vérification de la [PR 88](https://github.com/humatwin/BCR/pull/88) et création de la branche `android` au commit de fusion `5b7cb5a69e3c8e9a4c6b3c951996d3a970d18618`. Aucune fusion locale ni publication.
- Lecture initiale de [AGENTS.md](../../AGENTS.md), [PROJECT.md](../../PROJECT.md), [STATE.md](../../STATE.md), [DATABASE.md](../../DATABASE.md), [TASKS.md](../../TASKS.md) et [DECISIONS.md](../../DECISIONS.md), puis [guide iPhone](../../ios/README.md), [inventaire historique](../../ios/FONCTIONS.md) et sources de l’app, des widgets et des tests. Recoupement en lecture seule avec [les notes du serveur](https://github.com/humatwin/BCR/blob/dev/backend/STATE.md).
- Audit de 61 lignes de parcours et états, index de 929 clés bilingues, vérification sur staging des 45 noms de fonctions RPC repérés dans le Swift. Les routes des deux signatures média, Auth et Storage sont traitées séparément.
- Export iOS temporaire, compilation de BCR-Staging, **236 tests réussis, 0 échec, 0 ignoré**. 29 captures de référence retenues. Aucun test Android possible à ce stade. Le simulateur temporaire dédié a été retiré après vérification.
- Revue des tests par un agent distinct, puis revue sécurité et performance des livrables. Deux renvois de traduction corrigés. Risques précisés pour la reprise de compte, le trousseau, la résolution des avatars et les lectures de chronologie. Aucune modification du code iPhone ou serveur.

### Étape 1 · Plan documentaire

- Après validation de l’audit, lecture des six documents de référence dans ce clone. [Plan](PLAN.md) et [décisions](DECISIONS.md) mis à jour sur `android`. Seuls ces deux documents et le présent état sont concernés.
- Proposition de minimum Android 8.0, API 26. Somme vérifiée de 99,0 % dans la distribution Google datée du 1er octobre 2026. Le plan détaille la méthode, les limites, les sources et les conditions de sortie des étapes 2 à 12.
- Avis séparés des cinq premiers rôles. Relectures indépendantes des tests et de la sécurité. Précisions intégrées sur les cinq piles, la chronologie sans relecture, les annonces non traduites, les accès au match, les mesures comparables, la récupération, l’effacement et les signatures expirées.
- Contrôles documentaires et Git uniquement. Aucun essai applicatif, accès staging, appel de production ou modification de service à l’étape 1. Les résultats de tests ci-dessus restent ceux de l’étape 0.

## En cours

Aucun développement. Le plan est soumis au propriétaire. Les choix techniques sont des propositions.

## Bloqué ou à confirmer

- Aucun blocage pour présenter le plan. **L’étape 2 attend un nouvel accord explicite.** Android Studio et le SDK n’avaient pas été trouvés aux emplacements usuels lors de l’audit. Vérifier l’outillage avant la première compilation. Aucune installation à l’étape 1.
- Les [dépendances de staging](BESOINS-SERVEUR.md) concernent les courriels et la suppression (3), les réponses groupées et signatures (4 à 7), le site Photos isolé (5), le palmarès et la source du direct (6) et les liens publics (8). La présence d’une RPC au catalogue ne valide aucun parcours complet.
- Périmètre à confirmer avant réalisation des éléments concernés, notamment Journal, parcours photographe, widgets, mentions Apple et éventuel direct généralisé. Les achats et l’Analyste restent en V2.

## Organisation locale

Le responsable travaille dans le clone principal sur `android`. Les agents utilisent chacun leur propre dossier et leur branche. Pour l’étape 1, ils ont lu les documents dans le clone principal, sans aucune édition. Les sept dossiers Git sont conservés sous `/Users/jeen.nico/BCR-android-audit/`, à la révision de départ. Les analyses ont été menées par groupes de trois agents au maximum. Le responsable a réuni les observations et intégré uniquement la documentation.

| Rôle | Sous-dossier | Branche locale |
|---|---|---|
| 1 · Analyse iPhone | `iphone` | `audit/android-iphone` |
| 2 · Architecture et appels | `architecture` | `audit/android-architecture` |
| 3 · Design et langues | `design` | `audit/android-design` |
| 4 · Données et comptes | `donnees` | `audit/android-donnees` |
| 5 · Écrans sportifs et médias | `ecrans` | `audit/android-ecrans` |
| 6 · Contrôle indépendant des tests | `tests` | `audit/android-tests` |
| 7 · Revue sécurité et performance | `securite` | `audit/android-securite` |

## Prochaine étape autorisable

Après accord explicite pour **l’étape 2 seulement**, annoncer les fichiers prévus, vérifier l’outillage et réaliser les fondations décrites dans le [plan](PLAN.md). Projet compilable, variantes séparées, thème BCR, navigation, FR/EN et tests automatiques. Revue indépendante, comparaison sur émulateur, bilan et commit local sur `android`, puis nouvel arrêt.

Reprendre dans ce clone sans le recréer. Préserver les worktrees d’audit à leur révision de référence. Préparer les futurs travaux d’écriture sur des branches et dossiers distincts issus de la révision Android validée. Aucun changement iPhone, serveur, production ou `main`. Aucune intervention dans l’autre clone. Aucun envoi distant, fusion, achat ou publication.
