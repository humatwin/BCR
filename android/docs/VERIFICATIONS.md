# Vérifications de l’étape 0

[Retour à l’audit](AUDIT.md) · 26 décembre 2026 · Référence iPhone `5b7cb5a`

## Bilan observé

| Contrôle | Résultat | Portée |
|---|---|---|
| Base Git | Branche de fusion `dev/frontend`, sommet du clone identique au commit de la PR 88 | Vérifié avec les métadonnées GitHub, Git et les huit dossiers de travail. |
| Compilation de référence | Réussite, Xcode 27.3, configuration Debug de BCR-Staging | Export temporaire du seul dossier iOS à la révision auditée. Aucune édition du projet du dépôt. |
| XCTest | **236 réussis, 0 échec, 0 ignoré**, 36 classes dont 60 tests Analyste | Simulateur iPhone 17 Pro, iOS 26.2 arm64. Exécution des tests en 20,063 s hors compilation et démarrage. Résultat relu dans le journal et le rapport Xcode. |
| Titres des tournois de la PR 88 | **4/4 réussis** | Chaque titre inconnu une fois, une page en un appel, aucun appel si tout est connu, autre lot conservé en cas d’échec partiel. Appels contrôlés par le test, sans chronométrage serveur. |
| Traductions | Six fichiers valides avec `plutil`. FR et EN ont 921 clés communes pour l’app et 8 pour les widgets, aucune valeur vide. Mêmes paramètres de format dans 76 et 2 entrées respectivement. | [Index bilingue](TEXTES-FR-EN.md). Cela ne valide pas la qualité linguistique ni le rendu de tous les textes. |
| Métadonnées de staging | 45/45 noms de RPC du Swift présents et fonctions Edge de référence actives | [Détail et limites](CONTRATS.md). Aucun parcours d’écriture ou essai de paiement réel. |
| Contrôle visuel | 29 captures retenues pour 15 vues. Classements observé en plus dans les deux langues. | Le sélecteur de langue a une seule capture. Les captures du classement avec noms de joueurs sont exclues du dépôt. |
| Android | Sans objet à l’étape 0 | Aucun projet Android généré. Pas de compilation, d’émulation, de test Android ou de comparaison entre plateformes. |

Extrait du journal XCTest et du résumé de `xcresulttool` pour la session de contrôle du 26 décembre.

> Executed 236 tests, with 0 failures (0 unexpected) in 19.219 (20.063) seconds
>
> **TEST SUCCEEDED**
>
> passedTests = 236 · failedTests = 0 · skippedTests = 0 · totalTestCount = 236

Le journal contient des avertissements de compilation, dont une dépréciation dans les en-têtes StoreKitTest et la conservation de symboles des binaires signés. Aucun avertissement d’exécution n’est répertorié dans le résumé Xcode. Les journaux bruts et les fichiers de construction sont exclus du dépôt.

## Captures de référence BCR-Staging

Images PNG du simulateur, 1206 × 2622 pixels, sans retouche. Les raccourcis Debug ouvrent directement l’état souhaité. Voir [WelcomeViews.swift](../../ios/BCR/Screens/WelcomeViews.swift#L117), [Account.swift](../../ios/BCR/Data/Account.swift#L101) et [RootView.swift](../../ios/BCR/App/RootView.swift#L28). Aucun formulaire envoyé. Les contrôles portent sur l’apparence au lancement de chaque vue, sans validation des transitions ni du serveur de bout en bout.

| Écran | Français | Anglais | Argument de lancement |
|---|---|---|---|
| Choix de langue | [FR](captures/langue-fr.png) | Sélecteur commun | `-BCRWelcome language` |
| Bienvenue et quatre modes | [FR](captures/modes-fr.png) | [EN](captures/modes-en.png) | `-BCRWelcome modes` |
| Joueur | [FR](captures/joueur-fr.png) | [EN](captures/joueur-en.png) | `-BCRWelcome athlete` |
| Coach ou parent | [FR](captures/coach-fr.png) | [EN](captures/coach-en.png) | `-BCRWelcome follower` |
| Photographe | [FR](captures/photographe-fr.png) | [EN](captures/photographe-en.png) | `-BCRWelcome photographer` |
| Avant de commencer | [FR](captures/admissibilite-fr.png) | [EN](captures/admissibilite-en.png) | `-BCRWelcome eligibility` |
| Inscription | [FR](captures/inscription-fr.png) | [EN](captures/inscription-en.png) | `-BCRWelcome signup` |
| Connexion | [FR](captures/connexion-fr.png) | [EN](captures/connexion-en.png) | `-BCRWelcome signin` |
| Récupération, première étape | [FR](captures/recuperation-fr.png) | [EN](captures/recuperation-en.png) | `-BCRWelcome recover` |
| Association de fiche | [FR](captures/association-fr.png) | [EN](captures/association-en.png) | `-BCRWelcome claim` |
| Ma fiche en invité | [FR](captures/profil-fr.png) | [EN](captures/profil-en.png) | `-BCRTab me` |
| Plus et Explorer | [FR](captures/plus-fr.png) | [EN](captures/plus-en.png) | `-BCRTab more` |
| Notifications en invité | [FR](captures/alertes-fr.png) | [EN](captures/alertes-en.png) | `-BCRTab alerts` |
| Tournois, filtre initial | [FR](captures/tournois-fr.png) | [EN](captures/tournois-en.png) | `-BCRTab tournaments` |
| Accueil en invité | [FR](captures/accueil-fr.png) | [EN](captures/accueil-en.png) | `-BCRTab home` |

**Observations visuelles.** Les captures Tournois montrent « Principaux / Main » actif devant « Tous / All ». Celles de l’accueil montrent une annonce de staging dont le contenu est en anglais dans les deux langues, tandis que les commandes changent de langue. La cause de cette différence de contenu n’a pas été vérifiée. Les cartes « Bientôt » visibles en staging lorsque la liste des extraits est vide sont masquées dans la configuration de distribution selon le Swift. Les captures de Plus et Notifications incluent l’Analyste de l’iPhone, différé sur Android.

## Reproduire le contrôle

1. Dans le clone Android, vérifier que la révision de référence de `ios/` est celle de la [PR 88](https://github.com/humatwin/BCR/pull/88). Pour préserver ce dossier, utiliser une copie temporaire issue de cette révision.
2. Ouvrir uniquement le projet **BCR-Staging.xcodeproj** de la copie, choisir le schéma **BCR-Staging** en Debug et un simulateur iPhone 17 Pro sous iOS 26.2. Lancer **Produit → Tester** avec ⌘U. Les [quatre tests de la PR](../../ios/BCRTests/EventTitlesTests.swift) sont dans la classe EventTitlesTests.
3. Pour une capture, ajouter aux arguments de lancement `-BCRNoSplash`, `-bcr.language fr` ou `-bcr.language en` et un seul raccourci du tableau. Pour le premier choix de langue, utiliser `-BCRWelcome language`. Le raccourci `modes` ouvre le choix des modes en passant la sélection de langue.
4. Attendre la fin des transitions et des chargements. Comparer avec la capture correspondante. Les événements et les annonces peuvent changer. Les liens publics, le studio, les achats et les confirmations réelles n’ont pas été ouverts pour ce contrôle.

## Détail des tests exécutés

| Classe XCTest | Réussis | Classe XCTest | Réussis |
|---|---:|---|---:|
| AboutMeTests | 5 | FormatTests | 4 |
| AnalystAllowanceTests | 6 | HighlightStoreTests | 9 |
| AnalystCameraTests | 6 | JournalTests | 17 |
| AnalystReplayTests | 4 | MilestoneCollapseTests | 2 |
| AnalystShuttleTests | 32 | MyRatingTests | 6 |
| AnalystStoreKitTests | 1 | PasswordRecoveryTests | 10 |
| AnalystTests | 11 | PhotoGalleryTests | 5 |
| AnnouncementPhotoTests | 5 | PlayerPreferencesTests | 12 |
| AnnouncementTests | 4 | PlayerUpdatesTests | 7 |
| AppLanguageTests | 2 | ProfileMediaTests | 3 |
| AvatarTests | 4 | RankMoveTests | 6 |
| CrystalTests | 1 | RatingHistoryTests | 6 |
| DivisionTests | 7 | ScoreTests | 5 |
| EnvironmentTests | 9 | SearchCircuitTests | 6 |
| EventDrawTests | 5 | ShareHeadlineTests | 4 |
| EventPlanTests | 4 | SignUpTests | 4 |
| EventTimingTests | 7 | SplashVideoTests | 6 |
| EventTitlesTests | 4 | YouTubeLiveTests | 7 |

## Limites à conserver pour la reprise

- Les tests de récupération utilisent des réponses interceptées, les tests de cache utilisent des fichiers de test et les achats sont simulés par StoreKit Test. Les tests n’établissent ni livraison de courriel ni suppression effective d’un compte.
- Aucune cible automatisée d’interface repérée dans le projet de référence. Fiche nominative, duel, détails de match, parution du Journal, vrai direct, vidéo publiée, partage effectif et écrans authentifiés restent à comparer dans des conditions autorisées.
- Pas d’essai sur téléphone physique, tablette, lecteur d’écran ou réseau dégradé. Aucune mesure de charge, de fluidité vidéo ou de confidentialité de bout en bout. Les captures et la lecture du code ont des portées différentes.
- Android Studio et le SDK Android n’étaient pas présents aux emplacements habituels de ce Mac. Aucune installation ni dépense à cette étape.
