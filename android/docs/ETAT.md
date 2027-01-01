# BCR Android · Reprise du travail

**Étapes 0 à 12 réalisées, l’étape 12 en code et tests seulement. L’Analyste IA est construit et mesuré sur le téléphone du propriétaire. L’ouverture des achats et toute publication attendent l’accord du propriétaire.**

31 décembre 2026 · `/Users/jeen.nico/BCR-android` · branche `android`

[Plan](PLAN.md) · [Tableau des écrans](AUDIT.md) · [Vérifications de l’étape 0](VERIFICATIONS.md) · [Vérifications de l’étape 2](VERIFICATIONS-ETAPE2.md) · [Vérifications de l’étape 3](VERIFICATIONS-ETAPE3.md) · [Vérifications de l’étape 4](VERIFICATIONS-ETAPE4.md) · [Vérifications de l’étape 5](VERIFICATIONS-ETAPE5.md) · [Vérifications de l’étape 6](VERIFICATIONS-ETAPE6.md) · [Vérifications de l’étape 7](VERIFICATIONS-ETAPE7.md) · [Vérifications de l’étape 8](VERIFICATIONS-ETAPE8.md) · [Vérifications de l’étape 9](VERIFICATIONS-ETAPE9.md) · [Vérifications de l’étape 10](VERIFICATIONS-ETAPE10.md) · [Vérifications de l’étape 12](VERIFICATIONS-ETAPE12.md) · [Guide Google Play](play/GUIDE.md) · [Bibliothèques](DEPENDANCES.md) · [Textes FR/EN](TEXTES-FR-EN.md) · [Appels serveur](CONTRATS.md) · [Besoins serveur](BESOINS-SERVEUR.md) · [Décisions](DECISIONS.md)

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

### Étape 2 · Fondations

- Commencée avec ChatGPT, arrêtée le 26 décembre à 22 h 09 par sa limite d’utilisation, puis terminée avec Claude dans le même dossier et sur la même branche.
- Projet Kotlin et Compose sous `android/`, thème BCR, vidéo d’ouverture locale, choix du français ou de l’anglais, barre à cinq onglets et cinq piles de navigation. Outils installés dans `android/.local`, hors de Git, avec l’accord du propriétaire sur le contrat du SDK.
- L’app n’affiche que l’ouverture et le choix de langue. La barre et les piles ne sont exercées que dans les tests, faute d’écrans réels. L’app n’a aucun accès Internet.
- 12 tests unitaires et 8 tests d’interface réussis, ces derniers sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE2.md).

### Étape 3 · Serveur et comptes

- Accès typé à staging, session chiffrée, choix du mode, invité, inscription, confirmation, connexion, mot de passe oublié, contrat photographe, changement de mode ou de compte, effacement local et suppression du compte. Écran Réglages en français et en anglais.
- 54 tests unitaires et 16 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE3.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.
- Envoyée sur la branche `android` de GitHub avec l’accord du propriétaire, qui a aussi demandé l’étape 4.

### Étape 4 · Accueil et classements

- Barre à cinq onglets, accueil avec annonces et Journal, édition et archives du Journal, classements BCR et Badminton Canada avec filtres, recherche et favoris de joueurs, Ma fiche et Plus. En français et en anglais.
- 83 tests unitaires et 25 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE4.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

- Envoyée sur la branche `android` de GitHub avec l’accord du propriétaire, qui a aussi demandé l’étape 5.

### Étape 5 · Fiches de joueurs

- Fiche à cinq onglets, face-à-face, association d’une fiche au compte, À propos, avatar, signalement par courriel, page personnelle du Journal. Reliée aux classements, à la recherche, aux favoris, au Journal, aux annonces, à l’accueil (« Ta cote »), à Ma fiche et à Plus (« Joueurs de ton niveau »). En français et en anglais.
- 111 tests unitaires et 33 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE5.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 6 · Compétitions

- Calendrier avec recherche et favoris, tournoi avec journées, tableaux et palmarès, match, « J’y participe », rappels sur l’accueil et diffusion BCR. Reliés aux fiches, au face-à-face, au Journal et aux annonces. En français et en anglais.
- 134 tests unitaires et 40 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE6.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 7 · Moments forts

- Rangée d’accueil, couverture et section du Journal, « Ton meilleur moment », lecteur vertical plein écran avec pause, boucle, reprise et préparation des suivants. En français et en anglais.
- 139 tests unitaires et 48 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE7.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 8 · Partage et alertes

- Image d’une fiche à partager, alertes par thème avec silence la nuit, ouverture du bon écran et deux widgets. En français et en anglais. Pas de lien public, faute d’une adresse web pour les fiches.
- 157 tests unitaires et 67 tests sur appareil réussis, sur Android 8 et Android 17. [Détail, captures et limites](VERIFICATIONS-ETAPE8.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 9 · Finition

- Chaque écran relié au réseau rejoué coupé puis lent, tablette, paysage et texte à 200 %. Première référence de vitesse et de mémoire sur la version optimisée.
- 159 tests unitaires et 70 tests sur appareil réussis, sur Android 8 et Android 17, dont un à la relance. [Détail, mesures et limites](VERIFICATIONS-ETAPE9.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 10 · Sécurité

- Revue du code, de l’app compilée, de l’historique et des bibliothèques. Aucun secret trouvé. Trois défauts corrigés : effacement interrompu, données du lecteur web, version de Guava.
- La revue a été faite par l’auteur du code. Un regard indépendant reste souhaitable. [Constats et limites](VERIFICATIONS-ETAPE10.md).
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 11 · Préparation Google Play

- Icône, bannières, captures, textes FR/EN, réponses sur les données et [guide](play/GUIDE.md) prêts à relire. App Bundle, installation et mise à jour essayés localement.
- Rien n’a été envoyé à Google. Le guide liste ce que le propriétaire doit fournir.
- Aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Étape 12 · Abonnements, code et tests

- Achats Google Play écrits et essayés avec une fausse boutique. Absents de l’app normale. Voir les [vérifications](VERIFICATIONS-ETAPE12.md).
- [Contrat proposé au serveur](BESOINS-SERVEUR.md#achats-google-play--étape-12), non déployé.
- [Étude et essai mesuré de l’Analyste](ETUDE-ANALYSTE.md) : justesse au niveau de l’iPhone, vitesse à mesurer sur un vrai téléphone. Rien n’est construit dans l’app.
- Aucun achat réel, aucune dépense, aucune modification du serveur, de l’app iPhone, de `main` ou de la production.

### Version de production · 30 décembre 2026

- Demandée par le propriétaire. Variante `productionRelease` activée avec l’adresse et la clé publiable de l’app iPhone, version 1.0, non signée, sans achats. Rien n’a été envoyé à Google.
- Relevé en lecture seule sur la production : les 42 fonctions appelées par l’app existent, avec les mêmes paramètres et les mêmes droits que sur staging. Les fonctions Edge `bcr-web` et `bcr-media` y sont actives.
- Compilée sur le Mac au commit `49c7087` : App Bundle de 8,6 Mo et APK de 4,0 Mo, sans avertissement. 176 tests unitaires réussis, 0 échec. L’APK ne contient que le serveur de production, aucun secret ni permission d’achat.
- Essai en invité sur émulateurs Android 8 et Android 17, avec les vraies données : accueil, classements, une fiche, calendrier, un tournoi, Journal et Réglages. Aucun plantage. La copie essayée était signée par le certificat de débogage.
- Ensuite, l’annonce « Analyse IA » a été masquée sur Android (commit `542a188`). 178 tests unitaires réussis, App Bundle refait, absence vérifiée sur l’émulateur Android 17.
- Pas essayé sur cette version : inscription, connexion, notifications, anglais, vrai téléphone, installation par Google Play. Les tests sur appareil n’ont pas été relancés.
- Limites : aucun moment fort ni photo n’est publié en production, donc leur affichage réel n’est pas essayé. Aucun compte n’a été ouvert ni utilisé.
- Aucune modification du serveur, de l’app iPhone ou de `main`.

## En cours

**Analyste IA**, construit le 31 décembre 2026 à la demande du propriétaire. Voir l’[étude](ETUDE-ANALYSTE.md) et les [modèles](DEPENDANCES.md).

- 266 tests unitaires réussis, 0 échec. Lint sans erreur. APK de production compilé : 65 Mo pour tous les processeurs.
- Tests d’appareil au commit `0a2cf94` : 76 réussis, 0 échec, 3 ignorés sur Android 17. Sur Android 8, 75 réussis, 3 ignorés et 1 échec, corrigé ci-dessous.
- **Accueil vide sur Android 8 :** corrigé. `signInErrorsThenDeletionAreClear` passait 4 fois sur 10, puis 10 fois sur 10. Avec la correction, 76 réussis et 0 échec sur Android 8 ; sur Android 17, 75 réussis et 1 échec (`PlayerFlowTest.aPhotoIsSignedOnlyWhenOpened`, fenêtre sans le focus), réussi 3 fois sur 3 relancé seul. Voir les [décisions](DECISIONS.md).
- Galaxy S25 FE : huit vraies vidéos analysées, puis 10 minutes, 1080p, 4K et vidéo tournée. Voir les mesures dans l’étude.
- Reste : essayer un double et une vraie vidéo de club.
- Aucune modification du serveur, de la production, de l’app iPhone ou de `main`.

## Bloqué ou à confirmer

- **Mot de passe oublié.** Codé et testé avec un faux serveur. L’essai réel est reporté avec l’accord du propriétaire, à faire avant la sortie de l’app. Staging doit d’abord avoir un service d’envoi SMTP et le [modèle avec code](BESOINS-SERVEUR.md).
- **Vignettes de photos.** La grille montre des tuiles numérotées tant que le serveur signe [un seul lien à la fois](BESOINS-SERVEUR.md).
- **Moments forts réels.** Staging n’en publie aucun. La lecture est prouvée avec un faux serveur et une vidéo locale.
- **Une demande par page** n’est pas atteinte pour les listes de joueurs, faute d’une [réponse serveur plus complète](BESOINS-SERVEUR.md).
- **Google Play.** Numéro D-U-N-S, compte d’organisation et clé d’envoi : voir le [guide](play/GUIDE.md).
- Les [dépendances de staging](BESOINS-SERVEUR.md) et le périmètre à confirmer (photographe, mentions Apple, direct généralisé) restent inchangés.
- **Achats.** Il manque la vérification côté serveur, les produits Google Play, et les conditions d’utilisation. L’Analyste, seul avantage vendu, est à essayer sur une vraie vidéo de club. Le vrai paiement reste à essayer.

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

Pour l’étape 2, les mêmes rôles ont utilisé `/Users/jeen.nico/BCR-android-etape2/` et les branches `etape2/*`. Leur travail utile est intégré à `android`.

## Prochaine étape autorisable

**Aucune sans accord.** L’[Analyste](ETUDE-ANALYSTE.md) est en pause à la demande du propriétaire (27 décembre 2026), faute de téléphone Android. À la reprise, mesurer d’abord sa vitesse. Les achats restent fermés d’ici là. La publication demande aussi un accord.

Reprendre dans ce clone sans le recréer. Aucun changement iPhone, serveur, production ou `main`. L’envoi sur la branche `android` est autorisé à la fin de chaque étape. Aucune fusion dans `main`, aucun achat ni publication sans accord. Un seul assistant à la fois dans ce dossier.
