# Analyste IA sur Android · Étude

31 décembre 2026 · **Étude et essai mesuré. Rien n’est construit dans l’app. Le propriétaire décide de la suite.**

## En bref

L’essai (option A) a été autorisé puis fait le 27 décembre 2026, sans dépense. **La justesse est bonne.** La vitesse, mesurée le 31 décembre sur un Galaxy S25 FE, est bonne après accélération : 0,42 minute de calcul par minute de vidéo, environ 0,65 quand le téléphone est chaud. Elle reste inconnue sur un téléphone moyen.

| Question | Réponse |
|---|---|
| Le volant est-il aussi bien suivi que sur iPhone ? | **Oui.** F1 de 95,8 contre 95,9 |
| Les joueurs sont-ils trouvés sans Apple ? | **Oui, avec des zones agrandies.** Joueur proche 160 images sur 160, joueur éloigné 154 sur 160 |
| Est-ce assez rapide ? | **Oui sur un téléphone puissant**, avec le GPU. Inconnu sur un téléphone moyen |

**Recommandation : un dernier essai sur une vraie vidéo de club de 10 à 15 minutes avant de construire.**

## Résultats de l’essai

### Volant

Neuf vidéos publiques annotées, 3 285 positions visibles. Une position est juste à moins de 12 pixels en 1 280 × 720.

| Version | Rappel | Précision | F1 | Calcul par passage |
|---|---|---|---|---|
| iPhone, code actuel lancé sur Mac | 93,8 % | 98,2 % | 95,9 | 114 milliards d’opérations |
| Android, réseau converti | 94,1 % | 97,6 % | 95,8 | identique |
| Image réduite à 384 × 216 | 91,4 % | 97,3 % | 94,3 | 56 % |
| Image réduite à 256 × 144 | 82,7 % | 95,9 % | 88,8 | 25 % |

Le réseau converti rend les mêmes valeurs que l’original à moins d’un millionième près. Cinq lots relus sur l’émulateur Android 17 donnent les mêmes positions que sur ordinateur. Les neuf vidéos ont été passées sur ordinateur avec le modèle Android, pas sur l’émulateur. Les petits écarts entre iPhone et Android viennent de la réduction des images.

### Joueurs

160 images de huit vidéos, avec MediaPipe sur l’émulateur. Aucune annotation humaine : la comparaison se fait avec Apple Vision.

| Méthode | Joueur proche | Joueur éloigné | Écart médian au sol |
|---|---|---|---|
| Apple Vision | 159 | 140 | référence |
| MediaPipe, image entière et terrain éloigné | 13 | 24 | non utilisable |
| MediaPipe léger, douze zones agrandies | 160 | 154 | 13 cm et 9 cm |

Les modèles `full` et `heavy` ne trouvent pas plus de joueurs. Le léger suffit. Environ une image sur dix contient aussi une position à plus d’un mètre : il faudra garder la meilleure par joueur, comme le fait déjà l’iPhone. Vidéos de compétition en simple seulement : **ni double, ni vidéo de club n’a été essayé.**

### Vitesse sur un vrai téléphone · 31 décembre 2026

Galaxy S25 FE, Exynos 2400, Android 17, en charge. App d’essai séparée, désinstallée ensuite.

| Volant, un passage de 8 images | Processeur, médiane / 90e centile | GPU, médiane / 90e centile |
|---|---|---|
| 512 × 288, comme l’iPhone | 1 490 / 2 021 ms | **117 / 125 ms** |
| 384 × 216 | 912 / 1 134 ms | 77 / 81 ms |
| 256 × 144 | 336 / 505 ms | 47 / 54 ms |

- **Joueurs, douze zones :** 212 ms sur processeur, 230 ms sur GPU. Aucun gain avec le GPU.
- **Justesse :** 38 positions utiles du volant sur 38, à un pixel près, dans les six cas.
- **Durée :** 1,5 minute de calcul par minute de vidéo en mesure courte, avec le volant en pleine taille sur GPU et les joueurs sur processeur. Calcul à la cadence de l’iPhone pour une vidéo à 30 images par seconde : 225 passages du volant et environ 300 relevés de joueurs par minute.
- **Endurance de 3 minutes :** 1,98 en moyenne, environ 2,1 après ralentissement. Le volant perd 12 %, les joueurs 53 %. Batterie de 36,0 à 39,6 °C.
- **Conclusion :** garder la pleine taille sur GPU. La réduire fait gagner peu et perd en justesse. Le frein est la recherche des joueurs : essayer de chercher autour de leur dernière position.
- **Limites :** un seul téléphone, plutôt puissant. Lecture de la vidéo non mesurée, longue vidéo non essayée, NNAPI non essayé.

### Accélération · 31 décembre 2026

Trois changements : les joueurs sont cherchés autour de leur dernière position, avec une recherche complète toutes les 2 secondes ou dès une perte ; le volant (GPU) et les joueurs (processeur, deux détecteurs) sont calculés en même temps ; la vidéo est lue par le décodeur logiciel. Avec le décodeur matériel, on reste à 0,90, sans cause prouvée.

| Quatre extraits publics, 45 s au total, lecture comprise | Avant | Après |
|---|---|---|
| Minutes de calcul par minute de vidéo | 1,85 | **0,42** |
| Volant, un passage, médiane / 90e centile | 122 / 128 ms | 94 / 100 ms |
| Joueurs, un relevé, médiane / 90e centile | 212 / 235 ms | 45 / 145 ms |

S’ajoutent environ 5 secondes de préparation par vidéo.

| Justesse sur quatre vidéos non utilisées au réglage, 225 relevés, face à Apple Vision | Douze zones | Suivi |
|---|---|---|
| Joueur proche / éloigné trouvé | 225 / 208 | 225 / 209 |
| Écart médian, proche / éloigné | 18 / 13 cm | 17 / 12 cm |
| Écarts de plus d’un mètre | 4 | 4 |
| Joueurs échangés | 0 | 0 |

- **Volant :** F1 de 95,3 sur ces vidéos, avant comme après.
- **Chaleur, principale réserve :** en 5 min 30 de calcul continu, le ratio passe de 0,43 à 0,65. Batterie de 36,6 à 43,2 °C, alerte « sévère » d’Android après environ 4 minutes.
- **Pas essayé :** longue vidéo, 1080p ou 4K, double, vidéo de club, téléphone moyen. L’étape finale du rapport n’est pas comptée.

App d’essai modifiée, hors de Git : `/Users/jeen.nico/BCR-android/android/.local/analyste-telephone`.

### Confidentialité

- Vidéo lue et analysée sur le téléphone, jamais envoyée. Comme sur iPhone.
- Choix de la vidéo par le sélecteur d’Android, sans accès à toute la galerie.
- Le serveur reçoit seulement l’identifiant du rapport, pour le débit.
- MediaPipe contient une bibliothèque de mesures d’usage de Google, à couper avant tout ajout.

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
| **A · Essai mesuré** (fait, vitesse sur un seul téléphone) | Convertir le réseau, tester les joueurs, mesurer vitesse et justesse sur de vrais téléphones. Aucun écran. Réponse claire avant d’investir | Demande deux téléphones. Aucun résultat visible pour le public |
| B · Refaire tout l’Analyste | Parité avec l’iPhone | Le plus gros chantier de l’app, avec un risque de lenteur découvert tard |
| C · Calcul sur un serveur | Même résultat pour tous les téléphones | Coût par vidéo, vidéos de mineurs envoyées, règles de confidentialité à refaire. Contraire au choix actuel |
| D · Relire seulement | Montrer sur Android les rapports faits sur iPhone | Les rapports restent sur l’iPhone aujourd’hui : il faudrait les garder sur le serveur |
| E · Attendre | Aucun coût | Rien à vendre sur Android |

## Lien avec les abonnements

Les trois produits ne donnent que des analyses. **Sans Analyste sur Android, la boutique doit rester fermée**, même si le serveur est prêt.

## Décision

**En pause** depuis le 27 décembre 2026, à la demande du propriétaire. Vitesse mesurée le 31 décembre 2026 sur le téléphone du propriétaire. La suite lui est proposée. La construction demande ensuite un accord séparé.
