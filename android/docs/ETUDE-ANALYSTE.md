# Analyste IA sur Android · Étude

27 décembre 2026 · **Étude seulement. Rien n’est construit, installé ni acheté. Le propriétaire décide.**

## En bref

L’Analyste de l’iPhone peut être refait sur Android, avec les mêmes calculs sur le téléphone et sans envoyer de vidéo. Le réseau qui suit le volant se convertit en principe. La détection des joueurs est à remplacer, car celle d’Apple n’existe pas sur Android. Deux inconnues décident de tout : la vitesse sur un téléphone ordinaire et la justesse avec le nouveau détecteur.

**Recommandation : un essai mesuré d’abord (option A), avant de promettre l’Analyste ou d’ouvrir les abonnements.**

## Ce que fait l’iPhone

Source : [guide de l’Analyste](../../ios/ANALYSTE.md) et [code](../../ios/BCR/Analyst/), environ 4 400 lignes.

| Partie | Sur iPhone | Sur Android |
|---|---|---|
| Volant | TrackNetV3, fond médian et huit images en 512 × 288, 22 Mo, licence MIT poids compris | Repartir des poids PyTorch d’origine et les convertir pour [LiteRT](https://developers.google.com/edge/litert/overview.md) |
| Joueurs | Pose et silhouettes d’Apple Vision | **À remplacer.** Candidat : [Pose Landmarker de MediaPipe](https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker/android). Le joueur éloigné, très petit, est le point faible à vérifier |
| Secours joueurs | MobileNetV2 + SSDLite, 8,8 Mo, Apache 2.0 et MIT | Même famille de modèles disponible |
| Lecture vidéo | AVFoundation | MediaCodec d’Android |
| Lignes, caméra, coups, échanges, points | Calculs en Swift | À réécrire en Kotlin, puis à comparer nombre par nombre |
| Rapport et lecture | SwiftUI | Compose, avec le lecteur Media3 déjà présent |

## Précision attendue

Android ne fera pas mieux que l’iPhone avec la même méthode. Les mesures de l’iPhone servent de cible, pas de promesse.

| Mesure sur iPhone (essais sur Mac) | Résultat |
|---|---|
| Coups trouvés, vidéo d’origine | F1 de 83,1 |
| Bon côté du terrain | 85 % |
| Volant, neuf vidéos annotées | 93,8 % des positions retrouvées, 98,2 % des détections justes |
| Limite connue | Environ un coup sur quatre manque encore, surtout du côté éloigné |

### Comment mesurer

1. Mêmes vidéos, mêmes coins, mêmes annotations que l’iPhone.
2. Le réseau du volant d’abord : à 12 pixels près, l’écart avec l’iPhone doit rester sous 1 point de F1.
3. Les joueurs ensuite : part des images où les deux pieds sont trouvés, de près et de loin.
4. Le rapport complet : services, coups, côté, points attribués et points fictifs.
5. Quelques vidéos de club gardées de côté, jamais utilisées pour régler.

Seuil proposé pour continuer : au plus 3 points de F1 sous l’iPhone sur les coups.

## Vitesse

**Inconnue.** Le temps sur un iPhone réel n’a pas été mesuré non plus. Une vidéo de 45 minutes demande environ 86 000 images, donc près de 10 800 passages du réseau.

| Temps d’un passage | Réseau du volant seul, 45 minutes de vidéo |
|---|---|
| 50 ms | 9 minutes |
| 200 ms | 36 minutes |
| 500 ms | 1 h 30 |

Calcul simple, sans le décodage vidéo ni les joueurs. Les téléphones Android varient beaucoup. LiteRT peut utiliser le processeur graphique et [revient au processeur ordinaire sinon](https://developers.google.com/edge/litert/overview.md). Il faudra sans doute une liste de téléphones acceptés, vérifiée par un court essai avant tout débit.

## Confidentialité

- Vidéo lue et analysée sur le téléphone, jamais envoyée. Comme sur iPhone.
- Choix de la vidéo par le sélecteur d’Android, sans accès à toute la galerie.
- Le serveur reçoit seulement l’identifiant du rapport, pour le débit.
- MediaPipe : vérifier avant tout ajout s’il envoie des mesures d’usage à Google, et les couper.

## Coûts

| Poste | Coût |
|---|---|
| Calcul sur serveur (options A et B) | Aucun |
| Bibliothèques et modèles | Gratuits. TrackNetV3 MIT, LiteRT et MediaPipe Apache 2.0, à confirmer pour chaque modèle |
| Essais | Au moins deux vrais téléphones Android, un moyen et un récent. Un émulateur ne mesure pas la vitesse |
| Commission de Google | 10 % sur les abonnements selon l’[annonce de Google](https://android-developers.googleblog.com/2026/03/a-new-era-for-choice-and-openness.html). Date et frais de paiement pour le Canada non trouvés, à vérifier avant l’ouverture |
| Taille de l’app | Environ 30 à 50 Mo de plus, contre 4 Mo aujourd’hui. Téléchargement à la demande possible |

À éviter, comme sur iPhone : Ultralytics (AGPL), MonoTrack (non commercial), TrackNetV5 et TennisCourtDetector (sans licence).

## Options

| Option | Pour | Contre |
|---|---|---|
| **A · Essai mesuré** (recommandée) | Convertir le réseau, tester les joueurs, mesurer vitesse et justesse sur de vrais téléphones. Aucun écran. Réponse claire avant d’investir | Demande deux téléphones. Aucun résultat visible pour le public |
| B · Refaire tout l’Analyste | Parité avec l’iPhone | Le plus gros chantier de l’app, avec un risque de lenteur découvert tard |
| C · Calcul sur un serveur | Même résultat pour tous les téléphones | Coût par vidéo, vidéos de mineurs envoyées, règles de confidentialité à refaire. Contraire au choix actuel |
| D · Relire seulement | Montrer sur Android les rapports faits sur iPhone | Les rapports restent sur l’iPhone aujourd’hui : il faudrait les garder sur le serveur |
| E · Attendre | Aucun coût | Rien à vendre sur Android |

## Lien avec les abonnements

Les trois produits ne donnent que des analyses. **Sans Analyste sur Android, la boutique doit rester fermée**, même si le serveur est prêt.

## Décision demandée

Autoriser ou non l’option A, et dire quels téléphones Android sont disponibles pour les mesures.
