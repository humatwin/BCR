# Google Play · Guide de publication

[État](../ETAT.md) · [Textes](TEXTES.md) · [Sécurité des données](SECURITE-DONNEES.md) · 30 décembre 2026

**Rien n’a été envoyé à Google.** Publier, payer et ouvrir un compte demandent l’accord du propriétaire.

## Règles vérifiées

| Règle | BCR |
|---|---|
| [Cible Android 16 (API 36) ou plus](https://support.google.com/googleplay/android-developer/answer/11926878), depuis le 31 août 2026 | API 37 |
| [Suppression du compte dans l’app et par une page web](https://support.google.com/googleplay/android-developer/answer/13327111) | App : fait. Web : [bcrapp.ca/supprimer-compte](https://bcrapp.ca/supprimer-compte), en ligne |
| [Politique de confidentialité](https://support.google.com/googleplay/android-developer/answer/9859455) dans la fiche et dans l’app | Lien dans Réglages. Texte complété et en ligne depuis le 30 décembre 2026 |
| [Compte personnel créé après le 13 novembre 2023](https://support.google.com/googleplay/android-developer/answer/14151465) : test fermé avec 12 personnes pendant 14 jours de suite | Ne vise pas BCR : le propriétaire a choisi un compte d’organisation |
| Format App Bundle | Produit et vérifié localement |

## Ce que le propriétaire doit faire ou décider

1. **Numéro D-U-N-S.** Demandé le 30 décembre 2026, réponse attendue d’ici la mi-février 2027. Google l’exige pour un compte d’organisation.
2. **Compte Google Play Console**, de type organisation. Inscription payante. Le nom légal et l’adresse doivent être identiques à ceux du dossier D-U-N-S.
3. **Clé d’envoi.** À créer et garder par le propriétaire, hors du dépôt. Google garde la clé finale avec Play App Signing.
4. **Identifiant.** `ca.bcr.app` devient définitif au premier envoi.
5. **Compte d’essai** pour les évaluateurs de Google, avec une fiche associée.
6. **Essai sur un vrai téléphone Android.** Rien n’a été essayé ailleurs que sur émulateur.
7. **Annonces.** Les mêmes annonces sont servies à l’iPhone et à Android. « Analyse IA », qui offre l’Analyste, est masquée sur Android par son identifiant (`Announcement.Analyst`), à l’accueil et dans les alertes. Une nouvelle annonce sur l’Analyste, avec un autre identifiant, s’afficherait : l’ajouter à cette liste.
8. **Public visé.** Proposition : 13 à 15 ans, 16 et 17 ans, 18 ans et plus. L’app refuse un compte avant 14 ans. Les moins de 13 ans ne sont pas visés.
9. **Mot de passe oublié**, à essayer pour vrai avant la sortie. Voir [besoins serveur](../BESOINS-SERVEUR.md).

**Achats.** Rien à déclarer pour cette version : elle ne contient aucun achat. Voir l’[étape 12](../VERIFICATIONS-ETAPE12.md) avant de les ouvrir.

## Clé d’envoi

À lancer soi-même. L’outil demande un mot de passe : le garder dans un gestionnaire de mots de passe, avec une copie du fichier ailleurs.

```bash
keytool -genkeypair -v -keystore ~/bcr-envoi.jks -alias bcr-envoi -keyalg RSA -keysize 4096 -validity 10000
```

## Produire et signer la version de production

```bash
./gradlew :app:bundleProductionRelease -PbcrVersion=1
cp app/build/outputs/bundle/productionRelease/app-production-release.aab ~/bcr-android.aab
jarsigner -sigalg SHA256withRSA -digestalg SHA-256 -keystore ~/bcr-envoi.jks ~/bcr-android.aab bcr-envoi
jarsigner -verify ~/bcr-android.aab
```

Le fichier sort non signé du projet. `jarsigner` demande le mot de passe : il n’est écrit nulle part. La production n’existe qu’en version optimisée et refuse la boutique (`-Pboutique=true`).

## Ordre conseillé

1. Terminer les points ci-dessus.
2. Test interne avec quelques personnes, sur de vrais téléphones.
3. Publication progressive, avec l’accord du propriétaire.

## Essais locaux

Faits le 27 décembre 2026 sur l’émulateur Android 17, avec `stagingRelease` signée par le certificat de débogage.

| Essai | Résultat |
|---|---|
| App Bundle | 8,6 Mo, français et anglais inclus. Contenu relu, non installé par Google Play |
| Installation de la version 1 | Réussie, APK de 4,0 Mo |
| Mise à jour vers la version 2 | Langue, mode invité et favori conservés |
| Retour à la version 1 | Refusé par Android, comme prévu |

```bash
./gradlew :app:bundleStagingRelease
./gradlew :app:assembleStagingRelease -PbcrVersion=2
```

Chaque envoi à Google doit avoir un `versionCode` plus grand que le précédent.

## Images

| Fichier | Usage | Format demandé |
|---|---|---|
| [icone-512.png](icone-512.png) | Icône de la fiche, celle de l’iPhone | 512 × 512, PNG |
| [banniere-fr.png](banniere-fr.png), [banniere-en.png](banniere-en.png) | Image de présentation | 1 024 × 500, sans transparence |
| [telephone-fr/](telephone-fr/), [telephone-en/](telephone-en/) | Captures | 1 080 × 1 920, 2 à 8 par langue |

Captures produites par `StoreShotsTest`, sur un émulateur réglé à 1 080 × 1 920, avec `-e boutique oui`. Elles montrent la vraie app avec des **joueurs fictifs**. Google veut une image fidèle de l’app : les refaire avec de vraies données de production, choisies par le propriétaire, est préférable avant la publication.
