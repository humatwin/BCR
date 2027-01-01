# Bibliothèques

## Ajout de l’Analyste IA

| Choix | Usage |
|---|---|
| [Media3 Inspector](https://developer.android.com/jetpack/androidx/releases/media3) 1.10.2, `media3-inspector` | Lire les images d’une vidéo aux mêmes instants que le lecteur. Même version et même licence que Media3 |
| [LiteRT](https://ai.google.dev/edge/litert) 2.5.0, `litert` et `litert-gpu` | Calculer les réseaux sur le téléphone. Apache 2.0. Aucune permission, aucune mesure d’usage |

LiteRT 2.5.0 est compilé avec Kotlin 2.4. Le projet reste en 2.2.10 grâce à `-Xskip-metadata-version-check`, à retirer dès Kotlin 2.3. L’app utilise aussi `disableAutoFallbackToCpu`, une option que LiteRT réserve aux essais : à revoir à chaque nouvelle version.

| Modèle, dans `assets/analyst` | Origine et licence | SHA-256 |
|---|---|---|
| `shuttle.tflite` | TrackNetV3, MIT. Poids de l’iPhone, convertis par `outils/analyste/volant.py` | `f22e2579c99303615609b59adb49b7fb669eb21eb4468bc2b1ca33bade6a3f6c` |
| `person.tflite` et `pose.tflite` | Modèle Pose Landmarker léger de MediaPipe, Apache 2.0 | `46837eb883e6ec75b52c5f5ff6a9b78bd35e66c13f95e8c3566c582d146cb1d9` et `ad6cfd3c903eb31a4ee788b809e45ecf9fa69923b69b9f3f2d9ae616ff433e58` |
| `licences.txt` | Mentions de l’iPhone, plus MediaPipe et LiteRT | Embarqué dans l’app, comme sur iPhone |
| `shots.json` et `sample.json` | Réseaux des coups et exemple de l’iPhone | Copies de l’iPhone |

## Ajout de l’étape 12, hors de l’app normale

| Choix | Usage |
|---|---|
| [Google Play Billing](https://developer.android.com/google/play/billing/release-notes) 9.2.1 (`com.android.billingclient:billing`) | Achats. Seulement avec `-Pboutique=true`. Obligatoire pour vendre du contenu numérique sur Google Play. Licence du SDK Android. |

Elle ajoute la permission `com.android.vending.BILLING`, deux écrans de Google et une mesure d’usage de Google (`datatransport`). C’est pourquoi elle reste hors de l’app tant que la vente est fermée.

## Correctif de l’étape 10

| Choix | Usage |
|---|---|
| [Guava](https://github.com/google/guava) 33.7.2-android | Déjà amenée par Media3 en 33.3.1. Version relevée pour [CVE-2026-102554](https://osv.dev/vulnerability/GHSA-xxph-c9ww-hj94). Apache 2.0. À retirer quand Media3 demandera une version corrigée. |

Le 27 décembre 2026, aucun des 189 composants de `stagingReleaseRuntimeClasspath` n’a d’alerte dans [OSV](https://osv.dev).

## Ajout de l’étape 8

| Choix | Usage |
|---|---|
| [WorkManager](https://developer.android.com/jetpack/androidx/releases/work) 2.12.0 (`androidx.work:work-runtime`) | Relevé périodique des alertes et des widgets, conservé après un redémarrage. Dernière version stable au 27 décembre 2026, sous Apache 2.0. |

WorkManager entraîne Room, Startup et `concurrent-futures`. Il ajoute `RECEIVE_BOOT_COMPLETED` et `WAKE_LOCK`. Sa permission `FOREGROUND_SERVICE` est retirée du manifeste, car BCR n’exécute aucun travail au premier plan. Le partage et les notifications utilisent AndroidX Core, déjà présent. Les widgets utilisent les vues d’Android, sans bibliothèque.

## Ajout de l’étape 7

| Choix | Usage |
|---|---|
| [Media3](https://developer.android.com/jetpack/androidx/releases/media3) 1.10.2, `media3-exoplayer` et `media3-ui-compose` | Lire les moments forts, les garder sur l’appareil et préparer les suivants. Apache 2.0. Sa permission `WAKE_LOCK` est fusionnée au manifeste, mais l’app ne s’en sert pas pour lire. |

## Ajout de l’étape 4

| Choix | Usage |
|---|---|
| [Coil](https://coil-kt.github.io/coil/) 3.3.0, `coil-compose` et `coil-network-okhttp` | Afficher les avatars et les photos d’annonce, avec un cache de 20 Mo. Passe par le même OkHttp. Version 3.7.0 disponible, mais 3.3.0 reste alignée sur Kotlin 2.2. Apache 2.0. |

AndroidX Browser, prévu au plan, n’est pas ajouté : le navigateur du téléphone suffit.

## Ajouts de l’étape 3

| Choix | Usage |
|---|---|
| [OkHttp](https://square.github.io/okhttp/) 5.3.2 | Seul transport vers le serveur. Version 5.5.1 disponible, mais 5.3.2 reste alignée sur la famille Kotlin 2.2 du projet. Sans redirection, relance ni cache. |
| kotlinx-serialization-json 1.9.0 | Lire et écrire le JSON, même version que le cœur déjà présent. |
| mockwebserver3 5.3.2 | Tests locaux seulement. |

Toutes sous Apache 2.0. Le chiffrement utilise le Keystore d’Android, sans bibliothèque. Ni DataStore, ni kit Supabase, ni Media3 : les appels nécessaires sont peu nombreux et les petites valeurs privées passent par le même rangement chiffré.

## Étape 2

Choix avant intégration, versions fixes. Les métadonnées Maven ont été consultées pour les dépendances directes. Le minimum de l’app reste 26. Le manifeste fusionné et l’essai sur Android 8 contrôlent la compatibilité effective. Les outils de compilation ne sont pas embarqués.

| Choix | Usage et dépendances associées |
|---|---|
| JDK Temurin 17, Gradle 9.4.1, [AGP 9.2.1](https://developer.android.com/build/releases/agp-9-2-0-release-notes), Kotlin intégré et plugins Compose et Serialization 2.2.10 | Chaîne stable pour compiler avec le SDK 37.0, Build Tools 36.0.0. Lanceur et distribution Gradle vérifiés par SHA-256. JDK GPLv2 avec exception Classpath. Gradle, Kotlin et AGP sous Apache 2.0. |
| [BOM Compose](https://developer.android.com/develop/ui/compose/bom) 2026.03.01, UI, Foundation, Material 3 | Versions alignées des composants, du dessin, du texte et des animations. Couleurs et formes locales. Aucun pack d’icônes. |
| Activity Compose 1.12.4, Lifecycle Runtime Compose et ViewModel Compose 2.10.0, coroutines Android 1.10.2 | Relier l’activité et le cycle de vie à Compose, exposer StateFlow et annuler le délai d’ouverture. Inclut SavedState, Core et le cœur de coroutines. |
| [Navigation 3](https://developer.android.com/jetpack/androidx/releases/navigation3) UI et Runtime 1.0.1, Lifecycle ViewModel Navigation3 2.10.0, kotlinx-serialization-core 1.9.0 | Cinq piles avec clés sérialisables, retour système, sauvegarde Compose et durée de vie d’une entrée. Inclut NavigationEvent et SavedState Compose. Aucun transport de données. |
| [AppCompat](https://developer.android.com/guide/topics/resources/app-languages) 1.7.1 et Core SplashScreen 1.2.0 | Choix de langue par application avant et après API 33, fond noir pendant le lancement. AppCompat entraîne notamment ressources, Fragment, Emoji2 et ProfileInstaller. Le choix est déjà persisté par le système ou AppCompat. Aucun second stockage. |
| JUnit 4.13.2, coroutines-test 1.10.2, AndroidX Test Runner 1.7.0, extension JUnit 1.3.0, Espresso 3.7.0 et Compose UI Test avec un hôte privé local | Uniquement pour les assertions, le temps virtuel et les interactions instrumentées. Inclut Hamcrest, monitor, tracing et les utilitaires de synchronisation. |

AndroidX et kotlinx sont sous Apache 2.0. JUnit 4 est sous EPL 1.0. Le manifeste fourni par Compose exportait son activité d’essai. Un hôte privé déclaré en débogage le remplace. Le lecteur MediaPlayer et TextureView sont fournis par Android et suffisent à la seule vidéo locale. Ni Media3 ni DataStore à cette étape. À l’étape 2, l’application ne demandait aucun accès Internet.

Pour retrouver les versions transitives exactes, utiliser `./gradlew :app:dependencies --configuration stagingDebugRuntimeClasspath` puis les configurations `stagingDebugUnitTestRuntimeClasspath` et `stagingDebugAndroidTestRuntimeClasspath`.
