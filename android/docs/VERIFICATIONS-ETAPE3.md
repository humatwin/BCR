# Vérifications de l’étape 3

[État](ETAT.md) · 26 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 54 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 16 réussis, 0 échec |
| Tests sur Android 8 (API 26) | 16 réussis, 0 échec |
| Lint | Aucune erreur. Avertissements : versions plus récentes disponibles, mot « exemple », `localeConfig` ignoré avant l’API 33, une suggestion de style. |
| Staging, lecture réelle | Un invité lit `bcr_me_v1` depuis l’app. Aucune écriture. |

## Essai avec un vrai compte sur staging

Adresse fournie par le propriétaire. Inscription faite depuis l’app sur Android 8, courriel envoyé par le serveur, connexion refusée tant que l’adresse n’est pas confirmée. Après le lien, le retour dans l’app connecte la personne en mode Joueur. Session conservée après un arrêt forcé, effacée du téléphone à la déconnexion et fermée sur le serveur. Aucun jeton ni adresse dans le journal d’Android. Passage du mode Joueur au mode Coach accepté par le serveur. Suppression du compte confirmée dans l’app, compte absent de staging ensuite et session effacée du téléphone. **Reste à essayer avant la sortie de l’app :** le mot de passe oublié, bloqué par les [modèles de courriel de staging](BESOINS-SERVEUR.md). Essai reporté avec l’accord du propriétaire.

## Ce qui est prouvé seulement avec un faux serveur

Récupération, contrat photographe et suppression dont la réponse se perd. Le faux serveur imite les réponses relevées dans les fonctions de staging.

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
