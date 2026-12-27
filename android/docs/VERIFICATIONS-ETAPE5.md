# Vérifications de l’étape 5

[État](ETAT.md) · 27 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 111 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 33 réussis, 0 échec |
| Tests sur Android 8 (API 26) | 33 réussis, 0 échec |
| Lint | Aucune erreur. Avertissements de même nature qu’à l’étape 4, et une suggestion de bibliothèque pour lire l’orientation d’une photo, inutile dès Android 8. |
| Staging, lecture réelle | Dans l’app, en invité : classement, une fiche et ses cinq onglets, un face-à-face. Aucune écriture. |

## Contrôles demandés par le plan

| Contrôle | Constat |
|---|---|
| Ordre des onglets | Photos, Progression, Matchs, H2H, Classement. Chaque onglet lit ses données à sa première ouverture. |
| Discipline de départ | Celle qui a une division et le plus de matchs, sinon celle qui a le plus de matchs, sinon le simple. |
| Pourcentage de victoires | Affiché seulement si tous les matchs depuis le 1er janvier, heure de Montréal, sont lus. Un résultat inconnu n’est ni une victoire ni une défaite. |
| Chronologie sans relecture | Une seule lecture partagée par le bilan, la courbe et les matchs. Aucune page demandée deux fois, vérifié sur 168 entrées. |
| Changement pendant la lecture | Tout repart du début. Deux instantanés ne se mélangent jamais. |
| Fiche masquée ou inconnue | « Cette fiche n’est pas disponible. », sans autre demande. |
| Zéros du numéro de membre | Conservés. Le numéro est envoyé en texte et n’est jamais gardé sur l’appareil. |
| Écritures | Association, À propos et avatar essayés avec un faux serveur seulement. |

## Nombre de demandes à froid

| Écran | Demandes | Critère d’une seule demande |
|---|---|---|
| Fiche, onglet Photos | 1 fiche, 1 apparition au Journal, 1 page de photos, 1 lot d’avatars, 1 lot Élite, puis les pages de chronologie jusqu’au 1er janvier | **Non atteint** |
| Progression | Les pages de chronologie restantes et 1 liste de jalons | **Non atteint** |
| Matchs | Les pages manquantes et 1 lot de titres de tournois | **Non atteint** |
| H2H | 1 par page de 30 adversaires, puis 1 lot d’avatars et 1 lot Élite | **Non atteint** |
| Face-à-face | 1 duel et 2 fiches, nombre fixe | **Non atteint** |
| Ta cote, accueil | 1 fiche, gardée 5 min | Atteint |
| Joueurs de ton niveau | 1 position et 1 page de 7, gardées 5 min | **Non atteint** |

Aucune demande par ligne. La plus longue chronologie du classement Général hommes de staging compte 277 matchs : 8 pages, 2,2 s en tout, environ 12 Ko par page. La fiche s’affiche sans l’attendre.

**Photos :** la grille montre des tuiles numérotées. Le serveur signe un lien à la fois, valable 60 secondes. Afficher les vignettes demanderait un appel par photo, ce que le projet interdit. L’app signe donc une photo seulement quand on l’ouvre. Voir [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md).

## Défauts trouvés et corrigés

- La pastille de l’appareil photo était coupée par le rond de l’avatar.
- En grand texte, les cinq onglets avaient des tailles inégales. La barre glisse maintenant de gauche à droite.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- L’invité ne fait que des lectures publiques, sans jeton. La signature d’une photo ne transmet jamais le jeton du compte.
- Une photo ne s’ouvre que depuis le dossier d’aperçus filigranés du projet, en HTTPS, pour l’identifiant demandé. Elle n’est pas gardée sur le disque.
- L’avatar est recadré en carré de 512 points et réencodé sur l’appareil. La position GPS et les autres informations de la photo d’origine ne partent pas, ce qu’un test vérifie.
- Le choix d’une photo passe par le sélecteur d’Android, sans permission d’accès à la photothèque.
- Un lien d’annonce n’ouvre une fiche que si l’identifiant a la forme exacte d’une fiche BCR.
- Les données du titulaire disparaissent à la déconnexion.
- Les droits sont revérifiés par le serveur à chaque écriture. Masquer un bouton n’est pas une protection.

## Captures

Dans [captures-etape5](captures-etape5), avec des noms fictifs. Association, Ma fiche et Plus comparés aux [captures iPhone](captures). Les autres écrans sont comparés au code Swift, faute de capture de référence.

## Limites

- Aucune photo, aucun avatar et aucune apparition au Journal n’existent sur staging : prouvés avec un faux serveur seulement.
- Aucun téléphone physique, lecteur d’écran ou tablette essayé.
- Fluidité à mesurer sur un appareil avec une version optimisée.

## Refaire les contrôles

Mêmes commandes qu’à [l’étape 3](VERIFICATIONS-ETAPE3.md#refaire-les-contrôles). Effacer d’abord les données de l’app si elle a servi sur l’appareil.
