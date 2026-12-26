# BCR Android · Reprise du travail

**Étape 0 terminée. Arrêt avant l’étape 1, en attente de l’accord explicite du propriétaire.**

26 décembre 2026 · `/Users/jeen.nico/BCR-android` · branche locale `android`

[Tableau des écrans](AUDIT.md) · [Tests et captures](VERIFICATIONS.md) · [Textes FR/EN](TEXTES-FR-EN.md) · [Appels serveur](CONTRATS.md) · [Besoins serveur](BESOINS-SERVEUR.md) · [Décisions](DECISIONS.md)

## Fait

- Clone limité à `dev/frontend`, vérification de la [PR 88](https://github.com/humatwin/BCR/pull/88) et création de la branche `android` au commit de fusion `5b7cb5a69e3c8e9a4c6b3c951996d3a970d18618`. Aucune fusion locale ni publication.
- Lecture initiale de [AGENTS.md](../../AGENTS.md), [PROJECT.md](../../PROJECT.md), [STATE.md](../../STATE.md), [DATABASE.md](../../DATABASE.md), [TASKS.md](../../TASKS.md) et [DECISIONS.md](../../DECISIONS.md), puis [guide iPhone](../../ios/README.md), [inventaire historique](../../ios/FONCTIONS.md) et sources de l’app, des widgets et des tests. Recoupement en lecture seule avec [les notes du serveur](https://github.com/humatwin/BCR/blob/dev/backend/STATE.md).
- Audit de 61 lignes de parcours et états, index de 929 clés bilingues, vérification sur staging des 45 noms de fonctions RPC repérés dans le Swift. Les routes des deux signatures média, Auth et Storage sont traitées séparément.
- Export iOS temporaire, compilation de BCR-Staging, **236 tests réussis, 0 échec, 0 ignoré**. 29 captures de référence retenues. Aucun test Android possible à ce stade. Le simulateur temporaire dédié a été retiré après vérification.
- Revue des tests par un agent distinct, puis revue sécurité et performance des livrables. Deux renvois de traduction corrigés. Risques précisés pour la reprise de compte, le trousseau, la résolution des avatars et les lectures de chronologie. Aucune modification du code iPhone ou serveur.

## En cours

Aucun développement. Seule l’autorisation de passer au plan est attendue.

## Points ouverts

Aucun blocage pour terminer l’audit. Les [besoins de staging](BESOINS-SERVEUR.md) concernent les lots de données, les signatures, le palmarès, les courriels, la suppression, l’origine du site Photos, le direct et le partage par lien. L’audit ne démontre pas le fonctionnement de ces parcours de bout en bout. Android Studio et le SDK n’ont pas été trouvés aux emplacements usuels. Aucune installation n’a été effectuée.

## Organisation locale

Le responsable travaille dans le clone principal sur `android`. Chaque agent a examiné sa propre copie, sans éditer de fichier. Les sept dossiers Git sont conservés sous `/Users/jeen.nico/BCR-android-audit/`, à la révision de départ. Les analyses ont été menées par groupes de trois agents au maximum. Le responsable a réuni les observations et intégré uniquement la documentation.

| Rôle d’audit | Sous-dossier | Branche locale |
|---|---|---|
| 1 · Analyse iPhone | `iphone` | `audit/android-iphone` |
| 2 · Architecture et appels | `architecture` | `audit/android-architecture` |
| 3 · Design et langues | `design` | `audit/android-design` |
| 4 · Données et comptes | `donnees` | `audit/android-donnees` |
| 5 · Écrans sportifs et médias | `ecrans` | `audit/android-ecrans` |
| 6 · Contrôle indépendant des tests | `tests` | `audit/android-tests` |
| 7 · Revue sécurité et performance | `securite` | `audit/android-securite` |

## Prochaine étape autorisable

Après accord seulement, présenter le plan d’architecture, les bibliothèques justifiées, la version Android minimale avec une couverture sourcée et datée, l’ordre du travail, les risques et les critères de vérification. Attendre un second accord avant toute fondation logicielle. La suite demandée est conservée ci-dessous pour la reprise.

| Étape | Mandat du propriétaire |
|---|---|
| 2 | Projet compilable, thème BCR, navigation, FR/EN, environnements séparés et tests. |
| 3 | Client typé, erreurs, comptes, courriels, sessions, déconnexion et suppression. |
| 4 | Accueil, annonces, classements, recherche et filtres. |
| 5 | Fiches, historique, statistiques, favoris et association. |
| 6 | Matchs, face-à-face, tournois et résultats en direct selon les sources disponibles. |
| 7 | Moments forts, lecture, préparation des médias et miniatures. |
| 8 | Story, partage par lien, ouverture dans l’app et notifications. |
| 9 | Hors ligne, états d’écran, accessibilité, tablettes et performance. |
| 10 | Sécurité, stockage, permissions et confidentialité. |
| 11 | Préparation Google Play, règles officielles à jour, visuels, textes FR/EN, sécurité des données, signature et guide interne. Aucune publication. |
| 12 | Version 2, sur nouvel accord seulement. Abonnements Google Play puis étude de l’Analyste avant toute réalisation. |

Pour chaque étape ultérieure, annoncer les fichiers touchés, isoler les agents, faire contrôler les travaux par un autre agent, tester et comparer sur appareils, mettre à jour les documents, faire un commit local clair sur `android`, puis attendre l’accord suivant. Toute intervention serveur reste hors mandat. Le dossier iPhone d’origine, la branche principale et la production restent exclus.
