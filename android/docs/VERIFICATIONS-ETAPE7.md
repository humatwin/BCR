# Vérifications de l’étape 7

[État](ETAT.md) · 27 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 139 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 48 réussis. Suite complète de 46 tests : 44 réussis, 2 à mettre à jour (liste des appels d’accueil, permissions). Ces deux tests, les 8 tests vidéo et « Ton meilleur moment » ont ensuite été passés avec succès. |
| Tests sur Android 8 (API 26) | 48 réussis, 0 échec, suite complète |
| Lint | Aucune erreur |
| Staging, lecture réelle | La liste est vide. La section reste absente de l’accueil. **Aucune vidéo réelle n’a pu être lue.** |

## Contrôles demandés par le plan

La vidéo d’ouverture de l’app remplace les vraies vidéos dans ces essais.

| Contrôle | Constat |
|---|---|
| Un seul son | Un seul lecteur existe. Il change de vidéo, il n’en ouvre pas un second. |
| Attente | Affiche ou fond BCR jusqu’à la première image, roue après 2 s. |
| Préparation | Deux vidéos d’avance au plus. Une seule lue en économie de données, avec ce mode simulé. |
| Réseau | Chaque vidéo est téléchargée une fois. Boucle et réouverture sans réseau vérifiées. |
| Pause et reprise | Arrêt hors de l’app, reprise au retour. Une pause voulue reste une pause. |
| Signature refusée | Un nouveau lien est demandé, la lecture part. |
| Retrait et fichier illisible | « Vidéo indisponible » et « Réessayer ». |
| Écran allumé | Seulement pendant la lecture. |

## Mesures

Six ouvertures d’une même vidéo locale sur l’émulateur Android 17, du toucher à la lecture : 660 à 1 008 ms, médiane 836 ms, transition comprise. Un seul téléchargement. Ces chiffres ne disent rien du réseau mobile ni d’un vrai téléphone.

L’accueil fait une demande de liste, gardée cinq minutes. Une vidéo ouverte demande un lien pour elle et un pour son affiche.

## Défauts trouvés et corrigés

- Le décodeur de l’appareil Android 17 échouait et la vidéo s’affichait comme indisponible. Un second décodeur prend le relais.
- L’écran pouvait s’éteindre pendant une vidéo.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- La lecture est publique et n’envoie aucun jeton de compte.
- Un lien est accepté seulement s’il vise, en HTTPS, le fichier demandé sur le serveur de staging.
- Le lien signé n’est écrit ni sur le disque ni dans les journaux. Les fichiers gardés ont été relus pour le vérifier.
- Les vidéos sont dans un dossier privé exclu des sauvegardes et effacées avec le compte.

## Non vérifié

- Vraies vidéos, réseau mobile, consommation réelle et interruption par un appel sur un téléphone.
- TalkBack par une personne qui l’utilise.

[Captures](captures-etape7/) avec des données fictives.
