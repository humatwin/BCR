# BCR Android · Vérifications de l’étape 12

27 décembre 2026 · Abonnements avec Google Play, code et tests seulement.

**Aucun achat réel, aucun produit créé, aucun compte Google, aucun changement au serveur.** Le vrai paiement n’a donc jamais été essayé.

## Ce qui existe

- Achat, reprise d’un achat interrompu, restauration, paiement en attente, abonnement suspendu et gestion dans Google Play.
- Écran « Abonnement » en français et en anglais, ouvert depuis Réglages. Prix écrits par Google, jamais par l’app.
- Avertissement à la suppression du compte : l’abonnement ne s’arrête pas avec lui.

## Trois verrous

| Verrou | État |
|---|---|
| Compilation avec `-Pboutique=true` | Absent par défaut. L’app normale n’a ni la bibliothèque, ni la permission d’achat |
| Signal `play` du serveur, distinct du `store` de l’App Store | N’existe pas encore. Absent, rien ne s’affiche |
| Vérification de l’achat par le serveur | N’existe pas encore. Sans elle, aucun droit n’est donné et rien n’est confirmé à Google |

## Règles prouvées par les tests

| Cas | Résultat attendu et vérifié |
|---|---|
| Achat réussi | Envoyé au serveur, puis confirmé à Google seulement s’il est accepté |
| Réponse perdue | Rien n’est confirmé. La même preuve repart, livrée une seule fois |
| Refus du serveur | Aucun droit, aucune confirmation, message clair |
| Confirmation à Google ratée | Reprise au passage suivant, sans second droit |
| Achat payé mais non confirmé | Aucun autre achat possible, pour éviter un double paiement |
| Paiement en attente | Aucun droit avant l’acceptation, puis livraison |
| Achat fait pendant que l’app était fermée | Livré à l’ouverture |
| Achat d’un autre compte BCR | Ni livré, ni confirmé |
| Abonnement déjà pris, sur iPhone ou un autre appareil | Aucun second abonnement proposé. Droits relus juste avant de payer |
| Double toucher | Une seule fenêtre de paiement |
| Changement de compte | Droits du premier compte oubliés |
| Téléphone sans Google Play | Message clair, sans blocage |

## Contrôles

| Contrôle | Résultat |
|---|---|
| Tests de logique | 176 sur 176, dont 17 pour les achats |
| Android 17, app complète | 75 essais sur 76. L’échec, `forgottenPasswordAndModeChange`, vient de la fenêtre de l’émulateur qui n’avait pas le focus. Réussi à deux relances. Deux des 76 ne font rien ici : les captures de la boutique |
| Android 8, app complète | 76 sur 76, même remarque |
| Après la dernière correction (blocage du double paiement) | Tests de logique, puis abonnement et compte sur Android 17 : 9 sur 9. La suite complète n’a pas été refaite |
| Vraie bibliothèque de Google | Sur un Android 17 sans Google Play : répond « indisponible », sans blocage ni plantage |
| App normale | 4,0 Mo, sans permission d’achat |
| App avec boutique | 4,2 Mo, compilée et optimisée. Seule permission ajoutée : `com.android.vending.BILLING` |
| Analyse du code | 0 erreur, 55 avertissements, comme à l’étape 11 |
| [OSV](https://osv.dev), version avec boutique | 202 composants, aucune alerte |

## Pas vérifié

- Un vrai achat, même d’essai. Il faut un compte Google Play, des produits et la vérification côté serveur.
- La fenêtre de paiement de Google et un téléphone réel.
- Le contrat du serveur : le faux serveur suit la [proposition](BESOINS-SERVEUR.md#achats-google-play--étape-12), pas un service existant.

## Captures

Comptes et prix fictifs : [offres](captures-etape12/abonnement-offres-fr.png), [abonnement actif](captures-etape12/abonnement-actif-fr.png), [achat non confirmé](captures-etape12/abonnement-non-confirme-fr.png), [suppression du compte](captures-etape12/abonnement-suppression-fr.png), [offres en anglais, texte à 200 %](captures-etape12/abonnement-offres-en-200.png), [paiement en attente](captures-etape12/abonnement-attente-en-200.png).

## Refaire l’essai

```bash
./gradlew :app:testStagingDebugUnitTest
./gradlew -Pboutique=true :app:assembleStagingDebug :app:assembleStagingDebugAndroidTest
```
