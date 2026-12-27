# Vérifications de l’étape 3

[État](ETAT.md) · 26 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 54 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 16 réussis, 0 échec |
| Tests sur Android 8 (API 26) | **Non exécutés.** Le Mac n’a pas la mémoire pour deux émulateurs. |
| Lint | Aucune erreur. Avertissements : versions plus récentes disponibles, mot « exemple », `localeConfig` ignoré avant l’API 33, une suggestion de style. |
| Staging, lecture réelle | Un invité lit `bcr_me_v1` depuis l’app. Aucune écriture. |

## Ce qui est prouvé seulement avec un faux serveur

Inscription, confirmation, connexion, récupération, changement de mode, contrat et suppression. Le faux serveur imite les réponses relevées dans les fonctions de staging. **Aucun compte réel n’a été créé et aucun courriel n’a été envoyé.**

## Défauts trouvés et corrigés

- Choisir une langue n’ouvrait pas la suite : la navigation gardait l’ancien état de l’écran.
- Après une demande de suppression perdue, le doute persistait même si le compte répondait encore.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- Une seule permission demandée, Internet. Trafic en clair interdit, sauvegardes désactivées, redirections refusées.
- Jetons et mots de passe absents des journaux et des textes de débogage. Aucun mot de passe écrit sur l’appareil.
- Seule la clé publiable de staging est dans le code. Les réglages de production sont vides.
- Une réponse tardive ne rouvre pas un compte quitté et n’écrase pas un changement plus récent.

## Captures

Dans [captures-etape3](captures-etape3), avec des données fictives. Accueil, joueur, admissibilité, inscription et connexion comparés aux [captures iPhone](captures) : même disposition, mêmes textes.

## Écarts avec l’iPhone

- Police et boutons de navigation d’Android, icônes redessinées, texte d’exemple des champs plus clair pour le contraste.
- Messages ajoutés quand la session se ferme ou qu’une suppression reste sans réponse.

## Limites

Aucun téléphone physique, lecteur d’écran ou tablette essayé. Fluidité non mesurée. Variante production jamais compilée.

## Refaire les contrôles

Depuis `android/`, avec un émulateur ouvert :

```
source .local/env
./gradlew testStagingDebugUnitTest lintStagingDebug connectedStagingDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.staging=oui
```

Sans `staging=oui`, la lecture réelle est ignorée.
