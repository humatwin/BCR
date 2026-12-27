# Vérifications de l’étape 2

[État](ETAT.md) · 26 décembre 2026 · Variante `stagingDebug` · Émulateurs de 402 dp de large

| Contrôle | Android 8 (API 26) | Android 17 (API 37) |
|---|---|---|
| Tests d’interface, version finale | 8/8 réussis | 8/8 réussis, après l’ajout d’Espresso 3.7.0 |
| Barre FR et EN avec texte à 200 % | 2/2 réussis | 2/2 réussis |
| Ouverture, toucher pour passer, mouvement réduit, paysage | Captures relues | Captures relues |
| Choix de langue conservé après l’arrêt réel du processus | Vérifié par ChatGPT avant la correction des titres. Non reproduit ensuite, Android ayant gardé le processus actif. | Vérifié |
| Cinq piles conservées après rotation et arrêt réel du processus | Vérifié par ChatGPT avec l’app d’essai | Vérifié avec la même app d’essai |

Compilation et analyse Lint réussies. **12 tests unitaires réussis, 0 échec.** Le manifeste relevé par ChatGPT ne contient aucune permission Internet et un test le confirme sur l’appareil.

## Captures

Dans [captures-etape2](captures-etape2), préfixes `api26`, `api37` et `iphone`. Les captures `piles` et `pile` viennent d’une app d’essai séparée et ne montrent aucun écran BCR. Celles-ci précèdent la correction des titres, sans effet sur elles.

## Écarts avec l’iPhone

- Police système Android au lieu de celle d’Apple. Titres un peu moins épais.
- Pas de mandarin, coche sur la langue active et texte d’aide adapté.
- Libellé de l’onglet actif en rose clair plutôt qu’en rouge, pour le contraste.

## Limites

- Aucun téléphone physique, tablette ou lecteur d’écran essayé. Fluidité non mesurée.
- Revue indépendante du code par deux agents de ChatGPT avant la reprise. La correction des titres et l’ajout d’Espresso n’ont pas eu de seconde revue.
- La variante production n’est pas compilée.

## Refaire les contrôles

Depuis `android/`, avec un émulateur ouvert :

```
source .local/env
./gradlew testStagingDebugUnitTest lintStagingDebug connectedStagingDebugAndroidTest
```
