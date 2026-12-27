# Vérifications de l’étape 9

[État](ETAT.md) · 27 décembre 2026

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 159 réussis, trois séries de suite |
| Tests sur Android 17 (API 37) | 69 réussis sur 70 dans la série complète. Le dernier, arrêté par une fenêtre de l’émulateur sans focus, a réussi à la relance |
| Tests sur Android 8 (API 26) | 70 réussis sur 70 dans la série complète |
| Lint | 0 erreur, 55 avertissements |

Ces séries ont été jouées avec le code des étapes 9 à 11 réunies. Les deux captures de la fiche Google Play sont ignorées dans une série normale.

## Réseau coupé, puis lent

`NetworkFlowTest` coupe le réseau à l’ouverture de chaque écran, touche « Réessayer » sur un réseau ralenti de 1,8 s par demande, puis attend le contenu : classements, fiche, photos, matchs, H2H, face-à-face, recherche, calendrier, tournoi, match, archives, édition, mois en chiffres et À propos. Aucun écran ne reste vide ou bloqué. Sans réseau dès l’ouverture, l’accueil présente BCR, puis se remplit au retour.

## Formats

| Format | Constat |
|---|---|
| Tablette de 800 × 1280 dp | 44 tests de parcours réussis. Le contenu est centré sur 720 dp au plus, rien n’est coupé. |
| Téléphone couché, texte à 100 % et 200 % | `LandscapeFlowTest`. Chaque action reste atteignable en défilant. |
| Texte à 200 %, debout | Parcours déjà couverts à chaque étape. |

## Mesures de référence

Version `stagingRelease`, optimisée par R8, 4,0 Mo. Émulateur Android 17 à deux cœurs et 2 Go de mémoire, sur un Mac de 8 Go. **Ces chiffres servent à comparer deux versions sur ce même émulateur. Ils ne prédisent pas un vrai téléphone.**

| Mesure | Échantillon | Médiane | 95ᵉ percentile |
|---|---|---|---|
| Ouverture à froid jusqu’au premier affichage, réseau coupé | 20 | 247 ms | 328 ms |
| Image, liste des classements | 787 images | 17 ms | 46 ms |
| Image, calendrier | 752 images | 17 ms | 53 ms |
| Image, accueil | 427 images | 25 ms | 36 ms |
| Image, Réglages d’Android au même endroit | 649 images | 46 ms | 69 ms |

- Entre 11 et 22 % des images arrivent en retard dans BCR, contre 49 % dans les Réglages d’Android. L’émulateur limite donc la mesure.
- Compiler l’app à l’avance (`speed-profile`) n’a rien amélioré de mesurable.
- Mémoire : 43 Mo avant, 46 Mo après 13 fiches ouvertes et fermées, 48 Mo au plus. Pas de fuite visible.
- Réseau : un accueil d’invité fait quatre lectures. Les nombres d’appels par écran sont fixés par les tests.
- Vidéo : mesures de l’[étape 7](VERIFICATIONS-ETAPE7.md), 836 ms de médiane sur 6 ouvertures. Le lecteur n’a pas changé depuis.

## Changement

La variante `stagingRelease` existe maintenant, signée avec le certificat de débogage de l’ordinateur. Elle ne sert qu’aux essais. La production reste désactivée.

## Non vérifié

- Vrai téléphone, réseau mobile réel, batterie et chaleur.
- Pliables, écran partagé et clavier physique.
- TalkBack par une personne qui l’utilise.

[Captures](captures-etape9/) avec des données fictives.
