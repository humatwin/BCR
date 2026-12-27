# Vérifications de l’étape 6

[État](ETAT.md) · 27 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 134 réussis, 0 échec |
| Tests sur Android 17 (API 37) | 40 réussis, 0 échec |
| Tests sur Android 8 (API 26) | 40 réussis, 0 échec |
| Lint | Aucune erreur. Avertissements de même nature qu’à l’étape 5. |
| Staging, lecture réelle | Dans l’app, en invité : calendrier, tournoi récent, match de double, palmarès, tournoi à venir, liste « Tous ». Aucun plantage, aucune écriture. |

## Contrôles demandés par le plan

| Contrôle | Constat |
|---|---|
| Départ | « Principaux » choisi d’avance. Recherche 350 ms après la dernière lettre, à partir de deux lettres. |
| À venir | Du lendemain à J+14 inclus, heure de Montréal. Vérifié aux changements d’heure. |
| Palmarès | Dès le 15e jour après la fin. Avant, les journées. |
| `bcr_event_v1` et règle iPhone | Mêmes gagnants sur 16 tournois principaux terminés de staging. Finale unique validée et côté gagnant public complet. |
| Ouvrir un match | Depuis une journée s’il est validé ou en correction, depuis un face-à-face et depuis le Journal. |
| Scores A/B | L’ordre des côtés et les points restent ceux de la source. Le gagnant vient du serveur, jamais d’un calcul. |
| Correction | « Résultat en cours de correction à la source. » |
| « J’y participe » | Absent pour l’invité. Le texte précise que l’inscription se fait auprès de l’organisateur. Essayé avec un faux serveur seulement. |
| Diffusion BCR | Annonce, ouverture, pointage, fin et coupure essayés avec un faux serveur. Lecture essayée avec une vraie vidéo publique de démonstration de YouTube. |

## Nombre de demandes à froid

| Écran | Demandes | Mesure sur staging, médiane de 3 |
|---|---|---|
| Calendrier, par page de 50 | 1, et 1 de plus si les tournois à venir dépassent la page | 10 Ko, 0,5 s |
| Tournoi terminé depuis plus de 14 jours | 1, plus 1 lot d’avatars et 1 lot Élite s’il y a des gagnants | Jusqu’à 75 Ko, 1 s |
| Tournoi à venir, en cours ou récent | 1 état, puis 1 par tranche de 100 matchs du jour choisi | 0,2 s, puis 25 Ko et 0,2 à 0,4 s |
| Match | 1, plus 1 lot d’avatars et 1 lot Élite | |
| Mes tournois, accueil | 1, gardée 1 min | |
| Diffusion | 1 par minute sur l’accueil, 1 toutes les 15 s au direct, aucune hors de l’app | 26 octets, 0,2 s |

Aucune demande par ligne. Une journée de 334 matchs demande 4 pages. Une journée déjà lue n’est pas redemandée. Mémoire de l’app après le parcours : 98 Mo sur Android 17.

## Défauts trouvés et corrigés

- L’image du direct restait noire : la vue web n’avait pas de hauteur.
- Sans lecteur web Android, absent ou en mise à jour, ouvrir le direct bloquait l’app. Elle affiche maintenant « Diffusion indisponible pour l’instant. ». Trouvé sur l’appareil d’essai Android 8, qui n’en a pas.
- Android 8 : la barre du bas pouvait rester cachée après une connexion, si le clavier se fermait pendant l’entrée dans l’app. Défaut antérieur à cette étape.
- Le direct s’arrête maintenant explicitement hors de l’app, image et son.
- Un tournoi ouvert depuis un lien s’affichait déjà descendu dans la page.
- À 200 %, les dates du bloc calendrier étaient coupées.
- Les rangées qui glissent s’arrêtaient avant le bord de l’écran.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- L’invité ne fait que des lectures publiques, sans jeton. Une intention n’est lue ou changée qu’avec un compte connecté.
- L’identifiant de vidéo doit avoir exactement onze caractères permis avant d’entrer dans la page du lecteur.
- La vue web n’a accès ni aux fichiers, ni à la position, ni à une fonction de l’app. HTTPS seulement. Elle ne reçoit aucun jeton BCR. Un lien touché s’ouvre dans le navigateur.
- Un lien d’annonce n’ouvre un tournoi que si l’identifiant a la forme exacte attendue.
- Les favoris sont chiffrés, séparés par compte et effacés avec le compte.
- Aucun nom, jeton ou réponse du serveur dans les journaux.

## Captures

Dans [captures-etape6](captures-etape6), avec des données fictives. Le calendrier est comparé à la [capture iPhone](captures/tournois-fr.png). Les autres écrans sont comparés au code Swift.

## Limites

- Aucune diffusion n’est en cours sur staging. Le plein écran du lecteur et l’écran couché n’ont pas été essayés avec une vraie vidéo.
- YouTube reçoit l’adresse IP et choisit ses témoins dès que la personne ouvre un direct. À déclarer à l’étape 11.
- « J’y participe » reste à essayer avec un vrai compte de test sur staging.
- Aucun téléphone physique, lecteur d’écran ou tablette essayé.

## Refaire les contrôles

Mêmes commandes qu’à [l’étape 3](VERIFICATIONS-ETAPE3.md#refaire-les-contrôles). Effacer d’abord les données de l’app si elle a servi sur l’appareil.
