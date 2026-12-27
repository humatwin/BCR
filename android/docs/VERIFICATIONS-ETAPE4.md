# Vérifications de l’étape 4

[État](ETAT.md) · 26 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 83 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 25 réussis, 0 échec |
| Tests sur Android 8 (API 26) | 25 réussis, 0 échec |
| Lint | Aucune erreur. Avertissements : versions plus récentes disponibles, mot « exemple », un pluriel, `localeConfig` avant l’API 33, suggestions de style. |
| Staging, lecture réelle | Dans l’app, en invité : accueil, classement Général hommes et recherche. Aucune écriture. |

## Contrôles demandés par le plan

| Contrôle | Constat |
|---|---|
| Langue des annonces | Demandée en `fr` ou `en`, relue au changement de langue. |
| Cache des annonces | 5 minutes par langue. |
| Rotation de 7 s | Vérifiée. Arrêtée si les animations sont coupées, pendant un glissement, hors de l’écran ou avec un lecteur d’écran. |
| Annonce non traduite | **Sur staging, « Laughing countdown » est servie comme française alors que son texte est anglais.** À corriger dans l’administration, pas dans l’app. |
| Classements | Pages de 50, Général hommes par défaut, podium pour les rangs 1, 2 et 3 seulement, égalités en liste, paires, rang national inchangé sous une province. |
| Recherche | Dès 2 caractères, après 300 ms, par 30. |
| Journal | Contenu figé, ouverture automatique une fois par édition et par appareil, archives par 24. Aucune édition n’existe sur staging : prouvé avec un faux serveur seulement. |

## Nombre de demandes à froid

| Écran | Demandes | Critère d’une seule demande |
|---|---|---|
| Accueil | 1 pour les annonces, 1 pour le Journal, puis 1 par photo d’annonce affichée | **Non atteint avec photo** |
| Page de classement | 1 pour la page, 1 pour les filtres à la première, puis 1 lot d’avatars et 1 lot Élite | **Non atteint** |
| Page de recherche | 1 pour la page, puis 1 lot d’avatars et 1 lot Élite | **Non atteint** |
| Édition du Journal | 1 pour l’édition, puis 1 lot d’avatars et 1 lot Élite | **Non atteint** |

Aucune demande par ligne. Les lots supplémentaires sont ceux de l’iPhone. Ils ne disparaîtront qu’avec une réponse serveur plus complète, voir [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). La liste s’affiche sans les attendre.

## Défauts trouvés et corrigés

- La barre à cinq onglets manquait pendant une image à l’ouverture.
- Un nom long se coupait au milieu du mot. Il rétrécit maintenant, et la cote passe dessous en grand texte.
- La pastille « Nouveau » décalait les avatars d’une ligne à l’autre.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- L’invité ne fait que des lectures publiques, sans jeton.
- Une photo de profil n’est chargée que depuis le dossier public d’avatars du projet BCR, en HTTPS, sans clé ni jeton.
- Un lien d’annonce ne s’ouvre qu’en `https`, sans identifiants cachés dans l’adresse.
- Les favoris sont chiffrés, séparés par compte, jamais envoyés, et effacés avec les données du compte. Les images gardées sont effacées aussi.
- Les termes de recherche ne sont ni conservés ni mesurés.
- Les écrans d’un compte sont détruits à son départ.

## Captures

Dans [captures-etape4](captures-etape4), avec des noms fictifs. Accueil, Plus et Ma fiche comparés aux [captures iPhone](captures). Classements, recherche et Journal comparés au code Swift, faute de capture de référence.

## Limites

- Aucun téléphone physique, lecteur d’écran ou tablette essayé.
- Fluidité à mesurer sur un appareil avec une version optimisée. La version de débogage sur émulateur saute des images au défilement rapide, ce qui ne permet pas de conclure.
- Avatars réels non vus : aucun n’existe sur staging.

## Refaire les contrôles

Mêmes commandes qu’à [l’étape 3](VERIFICATIONS-ETAPE3.md#refaire-les-contrôles). Effacer d’abord les données de l’app si elle a servi sur l’appareil : le test de langue part d’un premier lancement.
