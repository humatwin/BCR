# Analyste IA · suivi automatique du volant

Ouvrir `ios/BCR.xcodeproj` et lancer le schéma BCR en Debug sur iPhone. Dans **Plus → Analyste IA → Voir un exemple**, le rapport est accessible en invité, sans débit. Pour analyser une vidéo personnelle, se connecter, choisir la vidéo et vérifier le cadre proposé. Aucun coup ni point à saisir. Débuter par un court échange en simple et comparer les horodatages à la lecture.

## Périmètre

- Filmer depuis le fond, le plus haut possible, avec les pieds visibles. Un trépied reste préférable, mais une caméra qui tremble ou qui bouge un peu est compensée. Voir « Mauvais cadrages ». De 2 secondes à 3 heures. Repérer les intersections des lignes arrière et des lignes de double dans le sens horaire à partir du coin éloigné à gauche. Un coin coupé par le cadre se place dans la marge autour de l’image (15 % de chaque côté). Le curseur choisit une image pour le réglage et permet de marquer chaque changement de côté. Sélectionner simple ou double et le côté initial. L’analyse couvre la vidéo entière avec les pauses. Garder l’écran ouvert.
- [Vision](https://developer.apple.com/documentation/vision/vndetecthumanbodyposerequest) détecte les chevilles sur l’iPhone, avec un second cadrage pour le côté éloigné si nécessaire. Échantillonnage toutes les 0,19 s au minimum, 0,30 s après 15 minutes de durée totale. Les deux chevilles à 0,30 de confiance sont préférées. Si un joueur manque, une seule cheville suffit ; s’il manque encore, le bas de sa silhouette entière (`VNDetectHumanRectanglesRequest`, confiance 0,4) le remplace. Projection au sol sur 6,10 × 13,40 m. Ces coordonnées sont approximatives, notamment en saut et pendant les fentes. Sur la première image, AnalystCourtLines cherche les lignes de fond blanches puis vérifie les quatre lignes latérales. Si la détection échoue, ajuster le cadre à la main puis confirmer. Toujours vérifier les coins avant de lancer l’analyse.
- Comptage seulement avec un joueur par côté en simple ou deux en double sur le côté considéré. Reprise du suivi après une absence, un changement de côté, un saut supérieur à 12 m/s ou un intervalle supérieur à 0,55 s. Filtre 1€ et seuil de 8 cm par intervalle. Distance minimale de 0,65 m et au moins 25 % de la durée observée, avec un seuil supplémentaire de 60 % pour les petits extraits, plafonné à 5 secondes et plancher de 1,5 seconde. Avertissement sous 65 %. Ces seuils restent à étalonner.
- Carte de présence en neuf zones orientées face au filet. Les petits dépassements de lignes se rangent dans la cellule limitrophe. Distance totale, cumuls par axe, vitesses moyennes et meilleure fenêtre proche d’une seconde, périodes rapides selon deux groupes de vitesse propres à ce côté, comparaison des deux moitiés de la vidéo. Le pourcentage de visibilité mesure le temps retenu, jamais l’exactitude des mesures.
- Simple, entrées à moins de 1,98 m du filet et au-delà de 4,5 m, écart maximal au centre et retours de 2 m ou plus à 1 m ou moins. Le centre géométrique sert de repère, sans jugement sur la meilleure position tactique. Double, appariement de déplacement minimal, distance cumulée, vitesse moyenne par joueur, espacement et formation selon l’axe dominant entre partenaires. Aucune identification personnelle.
- Le sélecteur de côté compare les déplacements et les frappes. Les séquences détectées se déplient pour voir les coups des deux côtés et revenir au moment du contact. La trajectoire se superpose à la vidéo et disparaît pendant les pertes de suivi. Les anciens rapports avec annotations restent lisibles.
- Photos fournit une copie temporaire retirée à la fin de la revue. Aucun transfert vidéo au service. Un rapport protégé reste sur cet appareil par compte, peut être relu sans frais ou supprimé. L’enregistrement contient les agrégats, les frappes et les issues estimées, sans vidéo. Depuis le 21 décembre 2026, la trajectoire du volant (temps et position normalisée dans l’image, 12 octets par point) est gardée à part dans `analyst-tracks-<compte>/<rapport>.track`, protégée comme l’archive, retirée avec le rapport et effacée avec les rapports dans Réglages. La lecture des moments et du suivi nécessite la copie temporaire de la vidéo.

## Mauvais cadrages · 25 décembre 2026

- **Caméra qui bouge.** `CameraMotion` recale chaque image sur celle du réglage : alignement direct (Lucas-Kanade inverse, 8 paramètres, poids robustes) sur des points contrastés, à 384 pixels de large. Code écrit pour BCR, sans dépendance. Le fond médian, le volant et les pieds sont lus dans ce repère commun, la trajectoire est ensuite replacée dans l’image d’origine. Plan immobile : aucune correction, contrôle toutes les huit images. Autre scène (accord sous 0,30) : image ignorée. Image de réglage inutilisable : retour au plan supposé fixe.
- **Vue large ou verticale.** `ShuttleDetector.region` donne au réseau un cadre 16:9 où le terrain occupe environ 60 % de la largeur, comme dans ses vidéos d’entraînement. Une vue déjà serrée (cadre au-delà de 65 % de l’image) reste entière. Les joueurs sont cherchés dans le même cadre.
- **Joueurs.** `PlayerPicker` garde le bon nombre de personnes par côté : la plus proche de la dernière position, sinon du centre. Une position de secours (une cheville, bas de silhouette) sert au déplacement et à attribuer une frappe, jamais à reconnaître la posture d’un service (`PlayerFrame.approximate`).

Analyse complète, avant et après, sur Mac. Trois matchs annotés de FineBadminton-20K (0013, 0016, 0018), 333 coups en 15 échanges assemblés à la suite, puis les mêmes images déformées par une homographie connue. Coins identiques pour les deux versions. Coup trouvé à 0,2 s près, après un décalage constant par vidéo entre les annotations et l’image (+0,15, −0,35 et +0,20 s, déterminé sur les deux versions).

| Cadrage | F1 des coups avant | après | Bon côté avant | après | Bon type (sur 333) avant | après |
|---|---:|---:|---:|---:|---:|---:|
| D’origine | 81,3 | 83,1 | 84 % | 85 % | 76 | 92 |
| Caméra tremblée | 25,5 | 82,3 | 72 % | 84 % | 8 | 90 |
| Trépied déplacé | 76,3 | 82,5 | 80 % | 82 % | 50 | 84 |
| Vue large | 76,4 | 83,0 | 80 % | 87 % | 57 | 92 |
| Verticale | refusée | 82,0 | – | 86 % | – | 85 |

**Matchs entiers, plan d’origine.** Vainqueur de l’échange comparé à l’annotation. 0016 (38 min, déjà utilisé pour régler le moteur) : 33 justes, 1 faux, 2 sans réponse sur 36 avant ; 34, 0 et 2 après. 0018 (56 min) : 25 justes, 1 faux, 7 sans réponse sur 33 avant ; 24, 1 et 8 après. Au total 58 justes sur 69 dans les deux cas : sur un bon plan, le décompte des points ne change pas. Sans la séparation des positions de secours, 0016 descendait à 31.

Volant seul, F1 à 12 pixels sur huit extraits de raw_data2 : tremblée 43,6 → 91,4, large 86,4 → 92,5, verticale 82,8 → 91,6, trépied déplacé 87,8 → 91,8. Inchangé sur l’image d’origine (94,4), penchée (90,1), sombre et bruitée (90,3).

**Vraies vidéos de club, caméra basse ou de côté** (18 extraits publics annotés, usage interne). Volant : F1 84,4 avant, 84,2 après, donc aucun gain. Le joueur éloigné passe de 1 % à 89 % des images sur la plus basse, de 61 à 79 % et de 51 à 78 % sur deux autres. Aucune mesure de l’analyse complète sur ces vidéos : les coins du terrain y sont trop loin hors de l’image.

**Écartés.** WASB (MIT) seul : 77,4 sur ces vidéos ; combiné à TrackNet : 84,3 contre 84,1, pour un réseau de plus. MonoTrack (licence non commerciale), Ultralytics (AGPL), TrackNetV5 et TennisCourtDetector (sans licence).

**Limites.** Les déformations d’essai simulent un mouvement de caméra, pas un vrai changement de position ni le flou de bougé. Caméra au ras du sol, ou coin à plus de 15 % hors du cadre : placement impossible. Environ un coup sur quatre manque encore même sur un bon plan, surtout du côté éloigné, et beaucoup de coups trouvés restent sans type. Sur Mac, une vidéo tremblée demande nettement plus de calcul qu’un plan fixe. Durée sur iPhone réel non mesurée.

## Frappes et coups appris · 30 décembre 2026

Demande de JN : une analyse beaucoup plus juste, en s’appuyant sur les projets existants ou en améliorant l’outil. Simple filmé de haut seulement (caméra à 3 m ou plus). Aucune dépendance ni coût ajouté, tout reste sur l’iPhone. Remplace `sides` et `missing` de la section suivante.

**Projets regardés.** [BST](https://github.com/Va6lue/BST-Badminton-Stroke-type-Transformer) (MIT, nomme le coup mais suppose la frappe déjà repérée et demande le squelette complet des joueurs), [E2E-Spot](https://github.com/jhong93/spot) (BSD, à réentraîner sur la vidéo), [T-DEED](https://github.com/arturxe2/T-DEED) (GPL, écarté), [F3Set](https://github.com/F3Set/F3Set) (sans licence, écarté), [Good-Badminton](https://github.com/dybtom/Good-Badminton) (Apache 2.0) et [ShuttleSense](https://github.com/Mist10148/ShuttleSense) (MIT), non essayés. Aucun ne s’intègre tel quel. Idée retenue : apprendre à reconnaître la frappe dans la trajectoire au lieu de la chercher par seuils.

**Ce qui faisait perdre des coups.** Le volant était vu, mais la cassure ne passait pas un seuil fixe, ou le choix fait coup par coup l’écartait. Les cassures possibles contiennent 89 à 96 % des vrais coups. De plus, tout échange joué avant le premier service reconnu était ignoré.

**Correction.**

- `LowCamera.rally` : un petit réseau note chaque cassure (rien, joueur proche, joueur éloigné) d’après les vitesses avant et après, la hauteur du volant et la portée des joueurs. La meilleure suite de frappes est ensuite choisie sur l’échange entier, avec le sens des vols.
- `LowCamera.shape` et `StrokeClassifier` : un second réseau nomme le coup d’après la hauteur et la vitesse du volant en mètres, en plus des six mesures d’avant. Sous 50 % de confiance, le coup reste sans nom.
- `reviewMatch` : un échange d’au moins quatre frappes, joué moins de 90 s avant le premier service reconnu, est gardé.
- Les deux réseaux sont dans `AnalystShots.json` (`contacts`, `flights`) : 141 Ko au lieu de 30.

**Apprentissage.** 819 coups annotés de [FineBadminton-20K](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K) (Apache 2.0), matchs 0013, 0016 et 0018, avec les cinq cadrages des extraits. Les « push shots » annotés comptent comme des lobs : 1,2 s de vol et 3,2 m de haut en médiane. Aucune image, vidéo ou annotation dans le dépôt. Les vidéos de club n’ont servi à aucun apprentissage.

**Droits sur les données, à éclaircir avant la vente.** Vérifié le 30 décembre 2026, sans avis juridique :

- FineBadminton-20K est publié sous Apache 2.0, sans un mot sur les droits des images. Ses auteurs [disent](https://arxiv.org/html/2508.07554) avoir pris les vidéos sur la chaîne YouTube de la BWF. Ils peuvent donner leurs annotations, pas les images d’un tiers. Rien ne montre un accord de la BWF.
- Les [conditions de la BWF](https://bwfbadminton.com/terms-conditions/) réservent tous ses contenus multimédias (lues par une recherche : la page refuse la lecture automatique). Celles de [YouTube](https://www.youtube.com/static?template=terms&gl=CA) interdisent le téléchargement sans autorisation.
- Les deux réseaux livrés ici sont appris des annotations et des trajectoires calculées sur trois de ces vidéos. L’app ne contient que des nombres, aucune image.
- La même question touche déjà l’app : TrackNetV3 (poids sous MIT) a été entraîné sur [26 vidéos télévisées](https://hackmd.io/@TUIK/rJkRW54cU), et ShuttleSet (MIT) a été annoté sur des matchs télévisés.
- Au Canada, la loi ne prévoit pas d’exception pour l’apprentissage automatique et la question [n’est pas tranchée](https://www.osler.com/en/insights/reports/2025-legal-outlook/ai-training-on-trial-the-next-legal-frontier-in-copyright-law/).

Piste sans ce doute : réapprendre les deux réseaux sur des matchs filmés par BCR, avec l’accord des joueurs.

**Mesure sur match non vu.** Chaque match est analysé par des réseaux appris sur les deux autres. Coup trouvé à 0,5 s près :

| 819 coups, trois matchs | Avant le 30 décembre | Bon joueur | Appris |
|---|---:|---:|---:|
| Coups trouvés | 608 | 665 | **736** |
| Donnés au bon joueur | 514 | 619 | **710** |
| Coups en trop | 25 | 36 | 43 |
| Coups bien nommés | n. m. | 299 sur 483 nommés (62 %) | **510 sur 631 nommés (81 %)** |
| Gagnants justes / faux, 0016 et 0018 | 58 / 0 | 56 / 0 | 58 / 0 |

Les réglages communs (taille des réseaux, équilibre entre oublis et ajouts) ont été choisis sur ces mêmes trois matchs : ces chiffres sont donc un peu favorables. Le contrôle suivant ne l’est pas.

**Match jamais utilisé pour apprendre ni régler** (Bianchini – Agustino, filmé en direct, réseaux livrés) :

| | Bon joueur | Appris |
|---|---:|---:|
| Contrôle à l’aveugle, 69 coups : trouvés / inventés | 58 / 0 | **67 / 3** |
| Contrôle à l’aveugle : bon joueur | 54 | **66** |
| Ancien contrôle, 49 coups : trouvés / inventés | 41 / 1 | **46 / 2** |
| Ancien contrôle : bon joueur | 39 | **46** |
| Gagnants justes / faux | 93 / 0 | 94 / 0 |
| Points du tableau sans échange trouvé | 2 | 0 |
| Points coupés en deux échanges ou plus | 5 | 7 |
| Premier coup donné au serveur du tableau | 112 sur 118 | 116 sur 120 |

**Ce qui recule.** Plus de coups en trop : sur les 333 coups des extraits à 0,2 s près, 32 → 49, dont 29 sont de vrais coups datés trop tôt ou trop tard. Le F1 y passe de 85,6 à 84,5 sur le plan d’origine, et de 86,1 à 83,5 trépied déplacé. Environ la moitié des coups en trop à 0,5 s près arrivent après la dernière frappe de l’échange.

**Essais non retenus.** Le même réseau en caméra basse (coups du contrôle de DeRaj – Bianchini donnés au bon joueur : 29 → 15) ; des entrées sur la fin de l’échange ; des étiquettes plus serrées dans le temps ; des seuils plus bas sans réseau (742 coups trouvés, mais 211 en trop).

**Limites.** Caméra basse et double inchangés, au coup près pour les quatre vidéos basses. Le type de coup n’a pas de contrôle sur un match de club : aucun n’est annoté. Rien d’essayé sur iPhone. Apprendre sur plus de matchs est la suite la plus prometteuse, de préférence sur des vidéos dont BCR a les droits. Tests : `LowCameraTests`.

## Bon joueur en simple · 30 décembre 2026

Demande de JN : environ un coup sur quatre était encore donné au mauvais joueur. Moteur de l’app seulement (`LowCamera`, `ShuttleAnalysis`). Aucun réseau, donnée, dépendance ou coût ajouté.

**Cause.** Le frappeur était choisi coup par coup, en alternant. Dès qu’un coup était manqué, tous les suivants passaient au mauvais joueur. Sur Bianchini – Agustino, 113 paires de coups consécutifs étaient données au même joueur, ce qui n’arrive pas en simple.

**Correction.** `LowCamera.sides` reprend les frappeurs sur l’échange entier, en simple, quelle que soit la hauteur de la caméra : sens de vol déjà appris pour la caméra basse, portée des joueurs, serveur connu, et un coût pour deux coups de suite du même joueur. `LowCamera.missing` cherche ensuite le coup adverse oublié entre deux coups du même joueur. En caméra basse, la place du joueur proche au départ désigne aussi le serveur, et un smash qui passe tout près de l’objectif ne coupe plus l’échange.

**Contrôle à l’aveugle.** 19 passages tirés au hasard, 106 coups relevés à l’œil après le gel du moteur et enregistrés avant toute mesure, puis mesurés une seule fois, à ±0,5 s :

| Contrôle du 30 décembre | Avant | Après |
|---|---:|---:|
| **Caméra haute, 69 coups : trouvés / inventés** | 52 / 0 | **58 / 0** |
| **Caméra haute : bon joueur parmi les trouvés** | 42 sur 52 (81 %) | **54 sur 58 (93 %)** |
| Caméra basse, 37 coups : trouvés / inventés | 34 / 5 | 34 / 6 |
| Caméra basse : bon joueur parmi les trouvés | 28 sur 34 (82 %) | 29 sur 34 (85 %) |

Entre les points, sur deux pauses de DeRaj – Bianchini, le moteur compte encore quatre coups qui n’en sont pas, avant comme après.

**333 coups annotés, vidéos bien cadrées** (FineBadminton-20K, matchs 0013, 0016, 0018, mêmes images et mêmes coins, coup trouvé à 0,2 s près). Fichiers retéléchargés avec l’accord de JN, gardés hors du dépôt. L’ancien moteur y redonne exactement ses chiffres du 25 décembre.

| Cadrage | F1 des coups avant | après | Bon joueur avant | après | Bon type avant | après |
|---|---:|---:|---:|---:|---:|---:|
| D’origine | 83,1 | 85,6 | 212 sur 250 (85 %) | 259 sur 273 (95 %) | 92 | 130 |
| Caméra tremblée | 82,3 | 85,6 | 208 sur 247 | 256 sur 274 | 90 | 130 |
| Trépied déplacé | 82,5 | 86,1 | 202 sur 247 | 256 sur 273 | 84 | 120 |
| Vue large | 83,0 | 86,2 | 217 sur 251 | 261 sur 276 | 92 | 130 |
| Verticale | 82,0 | 85,7 | 214 sur 248 | 261 sur 273 | 85 | 124 |

En contrepartie, sur le plan d’origine, les coups en trop passent de 19 à 32. Sur les matchs entiers, les gagnants justes passent de 34 à 33 (0016) et de 24 à 23 (0018), toujours sans aucun faux : deux points de plus restent sans réponse.

**Coups en trop, ce qu’ils sont vraiment.** À 0,2 s près, 18 des 32 coups en trop sont de vrais coups, placés un peu trop tôt ou trop tard. À 0,5 s près, le bilan par échange est le suivant. La seconde colonne regroupe les échanges annotés de 0016 et 0018 absents des extraits, jamais utilisés pour régler cette correction :

| À 0,5 s près, plan d’origine | Extraits, 333 coups : avant | après | Autres échanges, 486 coups : avant | après |
|---|---:|---:|---:|---:|
| Coups trouvés | 263 | 294 | 340 | 370 |
| Donnés au bon joueur | 223 (85 %) | 278 (95 %) | 285 (84 %) | 337 (91 %) |
| Coups en trop | 6 | 11 | 22 | 31 |

Au total, 107 coups de plus au bon joueur pour 14 coups en trop de plus.

**Essai non retenu.** Exiger 0,45 s au lieu de 0,30 s entre un coup retrouvé et ses voisins ramenait les coups en trop de 32 à 25 sur les extraits, à 0,2 s près. Sur les 486 autres coups, 3 coups en trop de moins mais aussi 3 coups de moins au bon joueur, et un de moins sur le contrôle à l’aveugle. Le gain ne tient pas hors des extraits : le moteur reste inchangé.

**Coins un peu de travers.** Sur 0016, les coins placés à la main ne forment pas un angle assez droit pour mesurer une hauteur. L’écart admis passe de 0,12 à 0,5 pour le sens des vols seulement (`CourtCamera`, `tolerance`) ; la détection d’une caméra basse garde 0,12. Bon joueur sur 0016, cinq cadrages réunis : 70 % → 90 %. Cet écart a été choisi pour que 0016 en profite : le gain sur 0016 n’est donc pas une preuve indépendante, contrairement aux 106 coups ci-dessus.

**Anciens relevés**, regardés pendant le réglage, donc moins probants :

| | Avant | Après |
|---|---:|---:|
| Bianchini – Agustino, 49 coups : trouvés / inventés | 40 / 1 | 41 / 1 |
| Bianchini – Agustino : bon joueur | 28 sur 40 | 39 sur 41 |
| Bianchini – Agustino : gagnants justes / faux | 93 / 0 | 93 / 0 |
| Bianchini – Agustino : premier coup donné au serveur du tableau | 113 sur 118 | 112 sur 118 |
| DeRaj – Bianchini, ancien contrôle, 61 coups : trouvés / inventés | 45 / 3 | 44 / 4 |
| DeRaj – Bianchini, ancien contrôle : bon joueur | 33 sur 45 | 34 sur 44 |
| DeRaj – Bianchini : gagnants justes / faux / points absents | 56 / 2 / 11 | 60 / 2 / 12 |
| DeRaj – Bianchini : premier coup donné au serveur du tableau | 68 sur 103 | 84 sur 102 |
| Autre vidéo basse, 22 coups : trouvés, bon joueur | 20, 19 | 20, 19 |

**Limites.** Le gain est net en caméra haute, presque nul en caméra basse : le joueur éloigné y est masqué et quelques échanges restent inversés. Un seul match de chaque sorte dans le contrôle, tous deux avec Bianchini. Double inchangé. Rien d’essayé sur iPhone. Tests : `LowCameraTests`.

## Caméra basse · 28 décembre 2026

Demande de JN après DeRaj – Bianchini (YouTube `pXJW1UW96nc`), filmé derrière le terrain à hauteur d’épaule. `LowCamera.swift` prend le relais en simple quand la caméra est à moins de 3 m du sol. Aucun réseau, donnée ou coût ajouté.

**Reconnaître le cas.** `CourtCamera.height` déduit la hauteur de l’objectif des quatre coins du terrain. DeRaj – Bianchini : 1,6 m. Bons cadrages mesurés : 5,5 à 11,7 m. Rien n’a été mesuré entre 1,7 et 5,5 m ; le seuil de 3 m est un choix prudent.

**Causes des 32 frappes manquées sur 44** (partie réglage, volant vu autour de 30 d’entre elles, toutes dans un passage analysé) :

- terrain écrasé, hauteur étirée 2,8 fois au lieu de 1,3 à 1,5 : 12 frappes du joueur proche refusées au-dessus d’environ 1,1 m. L’étirement est maintenant plafonné à 1,6 ;
- joueur éloigné masqué par l’autre dans 11 des 18 frappes manquées de son côté ;
- frappeur choisi coup par coup d’après les pieds, qui ne départagent pas les joueurs à cette hauteur.

**Nouveau calcul.** Chaque passage est résolu en entier. Pour deux cassures de trajectoire, les deux sens de vol sont comparés dans l’espace : ligne droite au sol, gravité, position des joueurs, ralentissement apparent. Régression logistique ajustée sur 342 vols annotés de quatre matchs ; apprise sans DeRaj – Bianchini, elle oriente 31 de ses 38 vols. L’alternance n’est qu’un indice, un joueur masqué reste possible. Les passages séparés de moins de 4 s forment un échange. Un service est confirmé si le volant est calme juste avant et si le joueur proche est à sa place réglementaire (serveur près de la ligne centrale, receveur à l’écart). Lui seul donne le gagnant du point précédent. Ce qui précède les premiers services réguliers est ignoré.

| DeRaj – Bianchini | Avant | Après |
|---|---:|---:|
| Réglage, 44 frappes : trouvées / inventées | 12 / 0 | 41 / 2 |
| Réglage : bon joueur parmi les trouvées | 7 sur 12 | 39 sur 41 |
| **Contrôle, 61 frappes : trouvées / inventées** | 7 / 0 | **45 / 3** |
| **Contrôle : bon joueur parmi les trouvées** | 5 sur 7 | **33 sur 45** |
| Points avec 0 / 1 / plusieurs séquences, sur 129 | 67 / 51 / 11 | 11 / 99 / 19 |
| Gagnants justes / faux | 7 / 1 | 56 / 2 |
| Séquences pendant l’échauffement | 5 | 0 |

Frappes relevées à l’œil, à ±0,5 s. Le contrôle vient de points tirés au hasard, figé avant le code et ouvert une seule fois, moteur figé. Les lignes sur les 129 points et les gagnants ont servi au réglage : elles ne prouvent rien pour un autre match. Seule la règle de placement au service a été vérifiée ailleurs, 8 serveurs justes sur 8 quand elle se prononce (7 abstentions).

**Autre vidéo, jamais vue.** Trois échanges amateurs d’un autre gymnase, caméra à 1,7 m, lignes proches coupées par le cadre : 6 → 20 frappes trouvées sur 22, aucune inventée, bon joueur 3 → 19. L’ancien moteur refusait deux des trois extraits. L’échantillon reste petit. Vidéo sans licence, utilisée seulement pour mesurer : absente du dépôt et de tout réglage.

**Bons cadrages.** Mêmes résultats avant et après sur les cinq cadrages du tableau « Mauvais cadrages » (F1 83,1 / 82,3 / 82,5 / 83,0 / 82,0) et sur Bianchini – Agustino, caméra haute, gardé en contrôle : 40 frappes sur 49, 93 gagnants justes, aucun faux. Sur les matchs complets 0016 et 0018 : 34 et 24 gagnants justes, aucun faux. Les 18 rapports de ces vidéos sont identiques, fichier par fichier.

**Rapport réduit.** Au fond du terrain, 2 m de profondeur tiennent en 9 pixels. Types de coups, style, pourcentages, zones, distances, vitesses et conseils ne sont donc ni calculés ni affichés (`ShuttleReview.lowCamera`). Restent les échanges, les frappes par joueur, le rythme et la vidéo. L’avertissement « Caméra trop basse » apparaît dès que le terrain est placé, avant le calcul, et le rapport demande une confirmation avant tout débit.

**Limites.** Sur ce contrôle, une frappe trouvée sur quatre est donnée au mauvais joueur (mesure du 30 décembre ci-dessus) : le nombre de frappes par joueur est une estimation. Le double en caméra basse garde l’ancien moteur, avec le même avertissement. Tests : `LowCameraTests`.

## Présentation du rapport · 21 décembre 2026

Le rapport vendu ne montre que des valeurs mesurées et des conseils clairs. Le moteur et les données enregistrées sont inchangés.

- **En haut** : la vidéo avec la trajectoire du volant. Un rapport rouvert propose d’abord de rechoisir la vidéo d’origine, dans un cadre de la taille du lecteur ; la trajectoire enregistrée s’affiche dès qu’elle est rouverte. Les rapports antérieurs au 21 décembre n’ont pas de trajectoire enregistrée.
- **Résumé du match** (remplace « Estimations automatiques ») : échanges, frappes du côté choisi, frappes par échange, distance, vitesse moyenne et vitesse maximale. Plus de gagnants, de fautes, de points gagnés, de fins identifiées ni de points non attribués.
- **Profil du match** (`MatchProfile`) : style de jeu selon la famille de coups dominante parmi les frappes reconnues hors service (attaque : smash et drive ; filet : contre-amorti et bloc ; construction : dégagé et amorti ; défense : lob), au moins 20 frappes reconnues ; rythme des échanges ; puis deux ou trois recommandations d’entraînement courantes avec le chiffre du match qui les justifie. Règles : lobs ≥ 25 %, attaque < 15 %, construction ≥ 40 %, filet < 15 %, temps au fond ou à l’avant ≥ 40 %, en double côte à côte ≥ 60 % ou ≤ 35 %, échanges moyens ≤ 4 ou ≥ 10 frappes. Pas d’appel et début d’échange complètent la liste. Le temps de retour au centre n’est pas utilisé tant qu’il n’est pas étalonné.
- **Retirés** : fautes directes, ratio coups gagnants / fautes directes, vérification des fautes, résultats par situation, gagné ou perdu et nature de la fin dans le fil des échanges, frappes non reconnues, visibilité du volant et avertissements de précision. Les anciennes annotations manuelles restent lisibles sans la ligne des fautes directes.
- Une seule note en bas : la qualité de l’analyse dépend de la qualité de la vidéo, avec les conditions de tournage. L’aperçu avant débit montre seulement le nombre d’échanges détectés.

## Reconnaissance des échanges

1. [TrackNetV3](https://github.com/qaz812345/TrackNetV3/tree/6eda442ada1740573f200f836d93edc9a541ee86) fournit le réseau de détection TrackNet. Les auteurs incluent explicitement les poids dans la licence MIT. Conversion en Core ML FP16 à partir de \`TrackNet_best.pt\`, SHA-256 \`df867641a02712b021f04548ff4b1208ddfdb47f629ab2094ceb978667e83b1a\`. Le fond médian de neuf images et huit images vidéo successives sont ramenés à 512 × 288 pixels. Une image au maximum tous les 1/32 s. Centre local du maximum dès 0,40. Pas de remplissage des absences par InpaintNet.
2. Les variations de vitesse et de direction dans l’image sont rapprochées des pieds des joueurs. Les lancements depuis une position stable sont des services probables. Lors d’une courte perte du volant en mouvement, le moteur conserve les fragments ensemble sans interpoler les positions manquantes. Un arrêt confirmé ou un changement de côté interrompt le suivi. Une séquence peut donc être incomplète ou un échange se trouver scindé. Le temps d’une frappe reste approximatif.
3. Le classifieur BCR embarqué \`AnalystShots.json\` est entraîné avec [ShuttleSet](https://github.com/wywyWang/CoachAI-Projects/tree/45517f7d4cb936b03f3eabf939cc7959d39226fe/ShuttleSet) de Wang et coll., KDD 2023. Les six entrées sont le temps de vol, la profondeur de chaque joueur au moment de sa frappe, leur écart latéral, le temps de vol précédent et la profondeur du frappeur précédent. Les familles comprennent le jeu au filet, le bloc, le lob, le dégagé, l’amorti, le smash ou l’attaque au filet et le drive ou la poussée. Le seuil du réseau est de 0,60 et monte à 0,73 pour le drive. Une trajectoire très haute et longue et les coups terminaux sans retour utilisent des règles géométriques distinctes. Une frappe ambiguë reste non classée. Le double est expérimental, sans distinction individuelle des partenaires.
4. Pour qualifier la fin, le moteur cherche une descente puis un arrêt ou un petit rebond. Il projette au sol la position de l’impact. Un volant nettement dans le camp opposé sans reprise détectée indique un coup gagnant probable. Une sortie indique une faute du dernier frappeur. Une décélération brusque près du ruban suivie d’une chute au pied du filet indique une faute au filet probable. Sans autre indice, les marges sont de 22 cm autour des limites et de 46 cm autour du filet. Le service suivant peut préciser le résultat selon les critères ci-dessous. Aucune inférence de faute directe ou provoquée, de vitesse réelle de smash, de blessure ni de score officiel.
5. Un rapport nécessite les critères de déplacement, au moins douze détections de volant et une séquence exploitable d’au moins deux frappes. Si ces conditions échouent, aucun appel de consommation. Seule la trajectoire du volant est conservée avec le rapport, pour la relecture. Aucun changement aux services de compte ou de paiement pour cette évolution.

### Détecter la mise en jeu en simple

Le moteur cherche deux joueurs stables dans des zones de service en diagonale pendant au moins 0,58 s. Le joueur le plus proche de la ligne centrale est le serveur probable si son placement est suffisamment distinct. Il faut aussi un déplacement du receveur, un vol suivi et une reprise du mouvement du serveur. Une fente plus marquée et un vol mieux suivi peuvent compenser la superposition des joueurs. Ce repérage ne s’applique pas au double.

À partir de trois services séparés en moyenne d’au plus une minute, la série sert à isoler le jeu des préparatifs. Le départ est estimé au dernier placement stable et la fin combine le ralentissement des déplacements, la perte du volant et les arrêts visibles. Le moteur recherche aussi une reprise de jeu entre ces segments avant d’utiliser le service suivant. Si les services sont rares ou absents, il essaie de retrouver les échanges par leurs trajectoires. Il peut manquer un échange entier, inclure une partie de la pause ou confondre deux joueurs proches de l’axe central.

En simple, un modèle de placement départage les préparations moins stables en comparant les distances à la ligne médiane et au filet. Pour recalculer les trois coefficients avec NumPy, exécuter `python3 ios/Tools/fit_service.py /chemin/ShuttleSet/set`. Les 1 934 positions de service de 36 matchs servent à l’ajustement. Huit matchs distincts (identifiant divisible par cinq) fournissent 459 positions annotées filtrées pour le contrôle. Ce test sur coordonnées connues ne mesure pas la capacité à retrouver un service dans une vidéo.

Sur une longue vidéo où le joueur du fond est rarement détecté, le moteur recherche des positions stables répétées au premier plan, suivies d’un déplacement et d’un vol. Il estime le décalage latéral du centre d’après ces positions. Il peut identifier le receveur sans inventer une position pour le serveur masqué. Les préparations isolées et les postures ambiguës sont écartées. Une série de services peu habituels ou une activité sur le court voisin peut encore tromper le moteur. Le suivi des déplacements conserve ses critères de visibilité.

La géométrie du court et le format de l’image permettent, si la perspective est exploitable, d’estimer une hauteur à la profondeur supposée du filet ou d’un joueur. La profondeur réelle d’un volant en vol reste inconnue. La dernière descente, le freinage, le glissement, la distance aux lignes et le prochain serveur servent à interpréter la fin. Un contact avec le ruban qui passe de l’autre côté peut encore être pris pour une faute.

### Vérifier le point avec le service suivant · 20 décembre 2026

Dans **Fil des échanges**, la mention « Mon côté sert ensuite » ou « L’autre côté sert ensuite » indique que le moteur s’est servi de ce service pour attribuer le point précédent. Déplier l’échange puis toucher **Revoir le service suivant** pour vérifier la décision avec la vidéo. En double, le point revient à l’équipe. Les rapports antérieurs restent lisibles et conservent leurs estimations d’origine.

- Seul le premier coup de la séquence suivante peut servir à cette vérification. Si la préparation collective ne peut pas être vérifiée, le moteur exige un départ stable près d’un serveur en position plausible, un déplacement visible du volant puis un retour adverse ou une chute. Il écarte les changements de côté signalés et cherche les reprises de jeu intermédiaires avant de relier deux échanges. Le délai accepté est de 0,75 à 35 secondes. Il peut atteindre 100 secondes pour une série régulière de services avec préparation des deux joueurs et sans reprise détectée. Le dernier échange garde l’estimation issue de la vidéo seule.
- Si le service contredit la dernière frappe observée, le côté au service reçoit le point. Sans autre indice fiable sur la chute, la cause reste incertaine. Un point peut aussi être attribué quand la fin est coupée. Dans ces deux cas, le bilan ne compte ni faute ni coup gagnant. Seuls les points sans côté gagnant sont exclus du dénominateur de « Points gagnés ».
- Pour la détection par trajectoire seule, si la chute et le service concordent, une marge supérieure à 8 cm par rapport aux lignes, un arrêt très peu mobile de 0,12 à 0,18 seconde ou une décélération moins forte suivie d’une chute à moins de 25 cm du filet peuvent suffire à qualifier la fin. Un service seul ne distingue jamais une sortie d’une faute au filet.

Les seuils restent à étalonner. Dans les fichiers locaux de ShuttleSet, 2 176 des 2 178 paires d’échanges consécutifs d’une même manche avec gagnant renseigné et service court ou long identifié donnent le même côté gagnant et serveur. Ce contrôle porte sur les annotations humaines. La précision sur des vidéos de club reste à mesurer, notamment en cas de montage, de point rejoué ou d’échange entièrement manqué.

## Accès et paiement

- **Sans URL de paiement**, l’app appelle directement `bcr_analyst_access_v1` sur le projet Supabase de sa compilation (BCR-staging en Debug, production en Release de BCR.xcodeproj). Un essai par compte confirmé, y compris après réinstallation et changement d’appareil. Le serveur revérifie le compte connecté et, pour l’exemption privée, le rôle admin et l’empreinte du courriel confirmé. L’autre administrateur garde son propre solde. La vidéo reste sur l’appareil.
- Après calcul, avant d’envoyer le rapport pour débit, l’app demande confirmation pour un essai, une unité ou le quota mensuel si elle attribue moins des deux tiers des points détectés, identifie moins des deux tiers des fins ou détecte moins d’un échange par 90 secondes en moyenne. Ces seuils mesurent la quantité de résultats disponibles. Ils ne mesurent ni la justesse des décisions ni le nombre réel de rallyes. L’aperçu montre les trois compteurs et permet de corriger le cadre, d’annuler sans consommation ou d’utiliser une analyse pour ouvrir le rapport. Aucun rapport en attente n’est créé avant cette confirmation. Les comptes illimités et la récupération d’un rapport déjà en attente conservent le fonctionnement précédent.
- Le premier appel lit les droits, puis seul un rapport utilisable envoie son UUID. Si la connexion se coupe après le débit, « Récupérer » envoie le même identifiant. Aucune consommation en cas d’annulation avant enregistrement.
- L’achat unitaire coûte 9,99 $ CA. Le forfait à 10,99 $ CA donne cinq analyses par période de facturation, sans report. Coachs / Parents à 29,99 $ CA par mois est illimité et ouvert à tous les comptes. Le forfait est utilisé avant l’essai restant, puis les unités. Les relectures ne consomment rien. Le compteur revient à cinq au renouvellement.
- `BCR_ANALYST_URL` et `BCR_PRIVACY_URL` doivent être réglés en HTTPS pour vendre (production : faits dans `BCR-Production.xcconfig`). Les achats passent par StoreKit ; les routes `/analyst/` du service média les vérifient auprès d’Apple et tiennent le registre dans Supabase. Contrat et exploitation : `docs/abonnements-analyste.md` sur `dev/backend`. L’ancien service local `BCR-analyst-service` et sa vente web Stripe ne sont pas utilisés.
- La vidéo de 45 minutes ne génère aucuns frais d’inférence ou de stockage vidéo sur serveur. Le traitement reste sur iPhone. Les coûts de compte, d’hébergement et de paiement sont distincts. Le temps de traitement sur appareil reste à mesurer.
- Le raccourci Administration dans Plus et la section Administration de Ma fiche dépendent du rôle `admin` retourné par `bcr_me_v1`. Tirer vers le bas pour actualiser. Aucun privilège fondé sur le texte d’un courriel dans l’app.

## Sources et vérifications

Les trois adaptations Swift suivantes concernent le déplacement. Mentions et licences dans `BCR/Analyst/AnalystLicenses.txt` dans l’app.

- [Badminton-Tracker](https://github.com/m11ahmed/Badminton-Tracker/tree/34eeaea56ff336cae94a6bffbed73be1a749250f), repère des quatre coins extérieurs, zones, filtrage et métriques de suivi.
- [OneEuroFilter](https://github.com/jaantollander/OneEuroFilter/tree/f96d1e75226bf169a0b298b2a2b301c2e1cc5f42), filtre adaptatif vectoriel.
- [SwiftKMeansPlusPlus](https://github.com/daprice/SwiftKMeansPlusPlus/tree/5f82335f004e3882c860da5b8f4a0d86bba1d7f5), adaptation à deux groupes de vitesse, initialisation déterministe et limite d’itérations.

Le simulateur iOS 26.2 ne contient pas les poids de la pose Vision. Le [MobileNetV2 + SSDLite de TensorFlow converti par Matthijs Hollemans](https://github.com/hollance/coreml-survival-guide/tree/4dfcbb97c065726a3da240c55d90b2075959801d/MobileNetV2%2BSSDLite) est donc inclus dans `AnalystPerson.mlmodel` (8,8 Mio, SHA-256 `63bf091fe5ca85a7bb88b73b1c4f2a88cdcbf4d5252dca695d933aafdc362ab7`). En simulateur ou si la pose système échoue, ce modèle projette le milieu du bas des silhouettes détectées avec au moins 45 % de confiance. L’écran indique alors la précision réduite. Les licences du convertisseur et de TensorFlow Models figurent dans les mentions de l’app.

Les essais locaux sur Mac utilisent deux vidéos publiques de simple, sans redistribution des vidéos. [TrackNetV3](https://github.com/alenzenx/TrackNetV3/blob/d1d96f39d275970d3597a45926f4f46e6ee85e2c/raw_data2/00013.mp4), 2,7 s, avec les [coins fournis](https://github.com/m11ahmed/Badminton-Tracker/blob/34eeaea56ff336cae94a6bffbed73be1a749250f/configs/sample_court.json). [Good-Badminton](https://github.com/dybtom/Good-Badminton/blob/f53e0b8f7bbeda10ba7848cba7a19fa91406861c/videos/demo.mp4), 14,2 s, coins (437,269), (844,268), (981,645), (306,645) sur 1280 × 720. Les deux sommes SHA-256 concordent avec les références de Badminton-Tracker. Le second extrait a fourni l’ancien exemple de 14 secondes. Sur Mac, quatorze contacts dont douze classés et une faute au filet du côté proche. Sur le premier extrait, deux contacts et un gagnant du côté proche. Vérification visuelle des deux fins. Aucun de ces deux essais ne mesure la fiabilité générale des issues.

Le classifieur seul a été entraîné sur 23 247 coups filtrés, hors services et coups terminaux. Sur les 4 857 exemples admissibles des huit matchs réservés (identifiants divisibles par cinq), il a donné 4 001 bonnes familles en prenant la première prédiction sans seuil, soit 82,4 %. Ce test utilise les temps et les pieds annotés. Il n’évalue ni la détection des contacts dans la vidéo, ni les services, ni les gagnants ou les fautes. Les erreurs peuvent se cumuler dans l’app.

Vérifier sur appareil physique le sélecteur Photos, la température et les interruptions pendant un match long, la rotation des vidéos, les deux côtés, les changements de côté et le double avec occultations. Comparer aux mesures annotées avant de fixer les seuils ou de vendre une analyse.

### Fins de rallye et contrôle sur un quatrième match · 20 décembre 2026

Comparaison avec `6d0020d` sur les mêmes positions de joueurs et du volant, avec les mêmes coins et changements de côté. Le calcul en simple distingue désormais le rebond de la position d’arrêt, cherche une déviation basse en présence d’un déplacement du défenseur et vérifie de quel côté le volant retombe après le ruban. La zone retenue sur caméra basse dépend du sens de la perspective. Le score et les annotations servent uniquement à la vérification. Le moteur embarqué, les vidéos et le code de vérification restent séparés. L’exemple livré et les rapports sauvegardés ne sont pas recalculés.

**Contrôle indépendant.** La version à évaluer a été fixée avant lecture de ses résultats sur [Chou Tien Chen – Rasmus Gemke](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/videos/0018.mp4), 55 min 53 s. Lecture intégrale sur Mac. Coins sur 960 × 540, (278,249), (683,248), (785,509), (181,509). Chou côté caméra au départ, changement à 21 min 30 s. Les 76 points ont été transcrits à partir du score, 13–21 et 20–22, avec correction de l’affichage à 10 min 49 s. Les 33 fins publiées dans [FineBadminton-20K](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K) sont le seul contrôle des fins de ce match.

Les valeurs sont données dans l’ordre **concordances / erreurs / abstentions**. Les fins sans référence sont exclues du tableau.

| Match | Gagnant avant et après | Fins vérifiables | Fin avant | Fin après |
|---|---:|---:|---:|---:|
| Chou – Gemke, contrôle | 58 / 1 / 17 | 33 | 19 / 3 / 11 | 19 / 3 / 11 |
| Shi – Lin, réglage | 67 / 0 / 1 | 67 | 54 / 0 / 13 | 55 / 0 / 12 |
| Shi – Su, réglage | 79 / 0 / 4 | 81 | 63 / 1 / 17 | 65 / 0 / 16 |
| Moncton, réglage | 41 / 0 / 8 | 21 | 15 / 2 / 4 | 17 / 0 / 4 |

Sur Chou – Gemke, la dernière frappe doit se situer entre deux mises à jour du score, au plus 45 s avant la seconde. Pour les points annotés, elle doit également se situer entre une seconde avant le début et deux secondes après la fin de la référence vidéo. Le dernier fragment fournit le verdict. Le premier rallye est manqué, 72 points ont un seul segment et trois fenêtres ont chacune deux segments (10, 18, 24). Aucun fragment supplémentaire ne marque de point. Sur les 43 fins sans référence, 25 réponses sont invérifiables et 18 indéterminées. Les 47 fins renseignées sur 78 segments déclenchent l’aperçu des rapports partiels.

Les 54 points attribués avec le service suivant concordent avec le score. Au point 49, sans cette confirmation, la dernière faute au filet est manquée et une sortie donne le point au mauvais joueur. Au point 38, le coup gagnant est classé au filet. Au dernier point, la faute au filet est classée en coup gagnant. Ces erreurs sont conservées dans le bilan. Aucun réglage sur ce contrôle.

**Trois matchs de réglage.** Même protocole que ci-dessous. Sur les seules 88 fins publiées, les résultats passent de 67 / 1 / 20 à 69 / 0 / 19. Avec les relectures complémentaires et Moncton, 137 concordances, aucune erreur observée, trois réponses invérifiables et 60 abstentions sur 200. Les gagnants restent identiques. Les contrôles de Moncton reposent en partie sur le service suivant, indice partagé avec l’algorithme. Les 200 verdicts de point et de fin sont identiques après réflexion horizontale des trajectoires, des joueurs et du terrain. Le test porte sur ces données, sans relancer le détecteur sur des images inversées.

Le contrôle télévisé avec coupures reste à 21 / 3 / 51 pour les gagnants et 17 / 7 / 51 pour les fins, avec deux points en trop. Ces résultats ne valident pas une utilisation générale en double, sur une vidéo montée ou en club.

### Comparaison historique sur 200 rallyes en simple · 20 décembre 2026

Ces chiffres décrivent la version `6d0020d`. Les rapports enregistrés et l’exemple embarqué gardent leurs données d’origine. Les vidéos complètes ont été lues sur Mac. Les deux moteurs Swift, celui de `e1bb188` et le moteur révisé, ont été exécutés sur les mêmes détections Vision et TrackNet, les mêmes coins et les mêmes changements de côté. L’ancienne version reproduit les séquences sauvegardées à l’identique. Aucun score, nom ou horodatage de référence n’entre dans les décisions. Les trois matchs ont servi au réglage.

Pour chaque verdict, les trois nombres donnent les réponses correctes, les erreurs puis les abstentions. Sur [Shi – Lin](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/videos/0016.mp4) et [Shi – Su](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/videos/0013.mp4), le score affiché fournit les gagnants et [FineBadminton-20K](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K) fournit 88 fins annotées.

| Référence | Avant | Après |
|---|---:|---:|
| Gagnant Shi – Lin, 68 points | 63 / 0 / 5 | 67 / 0 / 1 |
| Gagnant Shi – Su, 83 points | 66 / 1 / 16 | 79 / 0 / 4 |
| Fin annotée Shi – Lin, 36 points | 24 / 0 / 12 | 28 / 0 / 8 |
| Fin annotée Shi – Su, 52 points | 25 / 4 / 23 | 39 / 1 / 12 |

Avec la relecture visuelle des points complémentaires, les 151 fins donnent 90 puis 117 réponses concordantes, 8 puis 1 erreur, 2 réponses invérifiables dans les deux versions et 51 puis 31 abstentions. Sur Shi – Su, le point 56 reste classé au filet pour un coup gagnant annoté. Le bilan exclut les points fictifs, détaillés séparément.

| Match | Serveur à ±1 s | Un segment | Limites à ±1 s et ±2 s | Points fictifs |
|---|---:|---:|---:|---:|
| Shi – Lin | 68 → 68 | 68 → 68 | 62 → 62 | 0 → 0 |
| Shi – Su | 77 → 78 | 81 → 83 | 70 → 72 | 2 → 0 |
| Moncton | 0 → 47 | 21 → 49 | 3 → 39 | 1 → 0 |

Association par la dernière frappe entre une seconde avant le début et deux secondes après la fin. Le dernier fragment associé fournit le verdict. Les autres points comptés en trop sont des points fictifs. Les cinq autres services de Shi – Su et les deux autres à Moncton sont décalés de plus d’une seconde.

**[Moncton](https://youtu.be/ob7njBgXCeQ)** · Plan fixe oblique, 21 min 52 s, sans score incrusté. Repères approximatifs sur 1280 × 720, (729,355), (1079,365), (1279,676), (55,521). Le coin droit proche est au bord du cadre. Sun côté caméra au départ, changement signalé à 13 min 36 s. Sur 4 289 observations des joueurs, seules 158 montrent la paire. Après un premier essai sans aucun service détecté, le mode au premier plan a été réglé sur cette vidéo.

Les 49 rallyes ont été repérés manuellement. Le serveur suivant observé à l’image et les fins de manche servent de contrôle. Cette méthode partage un indice avec le moteur et reste moins fiable qu’un score indépendant. Les gagnants passent de 4 / 1 / 44 à 41 / 0 / 8. La relecture des fins proposées donne 4 puis 15 concordances, 0 puis 2 erreurs probables, 1 cas ambigu dans les deux versions et 44 puis 31 abstentions. Les points 1 et 40 ont été classés au filet au lieu d’une sortie et d’un coup gagnant probables. Le point 34 est incertain.

En contrôle complémentaire sur le match télévisé avec coupures de 75 rallyes, les deux versions donnent les mêmes nombres de gagnants (21 / 3 / 51) et de fins (17 / 7 / 51). Le gain observé concerne les plans fixes en simple.

### Vue d’ensemble et exemple gratuit · 21 décembre 2026

Pour ajuster les coins, agrandir l’image du terrain puis déplacer les repères à 1× ou 2×. Confirmer le cadre après modification. « Mon côté » et « Autre côté » changent les exercices. En double, les résultats concernent la paire. Le bilan compare les taux de réussite au service, en réception, selon la longueur et avec au moins un coup au filet. Il faut six points attribués et deux tiers de résultats connus dans une catégorie. Le meilleur taux à partir de 55 % est présenté comme point fort. Un taux inférieur peut être affiché comme meilleur taux relatif. Les exercices proposés suivent les catégories retenues. Ces seuils sont des choix de présentation.

« Plus » contient la comparaison, les échanges de 1 à 3, 4 à 8 et 9 frappes ou plus, le plus long en nombre de frappes et la chronologie. Les pertes rapides exigent un service détecté. Les frappes non classées comptent dans la longueur. Pour le fond en simple, le dernier tiers est estimé avec les pieds du frappeur. Une réponse en 0,8 s ou moins indique un délai court, sans prouver la pression. La part des lobs et dégagements utilise uniquement les réponses classées. Les anciens rapports sans position par frappe gardent cette donnée vide.

Une sortie ou une faute au filet ne permet pas à elle seule de distinguer une faute directe d’une faute provoquée. La vérification manuelle est enregistrée localement sur les vidéos personnelles et temporaire dans l’exemple. W/UE exige la vérification de toutes les fautes détectées du côté et un dénominateur positif. Les fins inconnues sont exclues.


**Plus → Analyste IA → Voir un exemple** charge le rapport local de Shi Yuqi – Lin Hangyang (0016, 38 min 10 s). « Mon côté » suit Shi, « Autre côté » suit Lin. Les deux fiches et la chronologie reprennent l’analyse complète, sans vidéo, données de compte, correction manuelle des prédictions ou consommation de crédit. Le rapport contient 68 rallyes, 67 points attribués dont 66 à l’aide du service suivant, et 56 fins classées. Les 442 frappes donnent une moyenne de 6,5. Le plus long échange compte 22 frappes à 18 min 38 s. Les valeurs de l’exemple sont des estimations. La date est neutralisée et l’identifiant est propre à l’exemple.

### Sélection initiale du match exemple · 20 décembre 2026

Pour choisir entre les deux plans fixes, on compte les rallyes annotés dont le gagnant et la nature de la fin sont tous deux corrects. Le dénominateur inclut les abstentions. Shi – Lin obtient 24/36 (66,7 %) et Shi – Su 25/52 (48,1 %). Le premier match a servi au réglage du moteur. La sélection de cet exemple ne mesure donc pas la fiabilité générale.

**Test indépendant** · Shi Yuqi – Su Li-yang, Open du Japon 2024, 21–18 et 23–21. [Vidéo 0013](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/videos/0013.mp4) de [FineBadminton-20K](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K), 54 min 29 s. Lecture intégrale de 81 069 images sur Mac avec le moteur de `809a0f3`. Coins extérieurs en pixels sur 1912 × 1080 (554,480), (1374,480), (1512,1020), (414,1020). Shi commence côté proche. Changement de côté saisi à 26 min 40 s. Aucun changement de plan observé à cinq contrôles par seconde. La cadence du fichier est variable.

La progression du score à l’écran donne les 83 gagnants après stabilisation des décisions. Les 52 annotations publiques donnent les limites et la cause d’après la dernière frappe, en utilisant les temps de présentation des images. Les 31 autres rallyes sont relus visuellement. Le score et les annotations ne sont pas fournis au moteur. Même rapprochement par dernière frappe que pour 0016.

| Mesure | Corrects | Erreurs | Sans réponse |
| --- | ---: | ---: | ---: |
| Gagnant sur 83 points | 66 | 1 | 16 |
| Faute au filet sur 12 annotées | 8 | 0 | 4 |
| Sortie sur 3 annotées | 0 | 1 | 2 |
| Coup gagnant sur 37 annotés | 17 | 3 | 17 |
| Toutes les fins sur 52 annotées | 25 | 4 | 23 |

Les fins en désaccord avec les annotations sont les points 27, 42, 56 et 72. Au point 72, à 45 min 49 s, le moteur donne une sortie en faveur de Shi. Le score passe à 16–17 pour Su sur un coup gagnant. Sur les 31 fins sans annotation, la relecture suggère 18 concordances et trois erreurs probables (8, 28 et 32). La dernière touche au point 41 est difficile à vérifier et neuf fins restent indéterminées. Au total, 51 fins classées et 32 abstentions sur les 83 points.

Le moteur repère le bon serveur à une seconde près sur 77 points. Il produit 89 séquences, avec 81 rallyes en un seul segment dont 70 aux deux limites attendues (±1 s et ±2 s), deux rallyes fragmentés et quatre séquences hors rallye. Deux de ces dernières ajoutent des points fictifs à 9 min 07 s et 23 min 34 s. Ils sont comptés séparément des erreurs sur les 83 points réels. Les 62 points attribués à l’aide du service suivant concordent avec le score, même si cinq liens s’écartent de plus d’une seconde du prochain service de référence.

### Détection des fins en simple · nouvel essai du 20 décembre 2026

Sur une séquence de simple dont le service a été repéré par la préparation des joueurs, le moteur recherche la descente, le freinage et le premier impact près de la fin estimée. Il vérifie la stabilisation après un rebond ou une glissade. Il recherche aussi un passage à hauteur du ruban suivi d’une chute près de la base du filet. La superposition des joueurs, la perspective et les volants du court voisin peuvent encore induire une erreur.

Avec un gagnant confirmé au service suivant, un impact dans le camp perdant à plus de 4 cm à l’intérieur des lignes peut indiquer un coup gagnant. Un impact dans le camp gagnant à plus de 4 cm à l’extérieur peut indiquer une sortie. Cette marge projetée ne représente pas la précision réelle de la caméra. En l’absence de service suivant, le nouveau contrôle du filet exige un arrêt visible près de sa base et une dernière frappe récente. Les statistiques attribuent le coup gagnant au gagnant du point et la faute au perdant. Les frappes masquées ne sont pas ajoutées à la liste.

**Même match 0016, mêmes positions du volant et des joueurs**, relues sur Mac avec les deux versions du moteur. Les 68 services, les limites et les frappes des segments sont identiques. Le réglage a utilisé cette vidéo. Le détail de la source et des temps figure dans le protocole ci-dessous.

| Référence publiée | Nombre | Correctes avant | Correctes après | Indéterminées après |
| --- | ---: | ---: | ---: | ---: |
| Faute au filet | 8 | 0 | 7 | 1 |
| Sortie | 4 | 2 | 3 | 1 |
| Coup gagnant | 24 | 3 | 14 | 10 |
| Total | 36 | 5 | 24 | 12 |

Sur ces 36 rallyes, aucune des 24 réponses ne contredit les annotations. Sur les 32 autres, sept fins restent indéterminées. La relecture des 25 décisions suggère 23 concordances, une erreur probable au sixième rallye (retour de Lin au filet compté comme coup gagnant de Shi) et un cas incertain au 17ᵉ. La faute au filet à 7–7 dans la première manche est désormais reconnue. La relecture visuelle est moins sûre que les annotations.

Au total, 49 fins classées contre 8 auparavant, dont 20 filets, 12 sorties et 17 coups gagnants. Les gagnants corrects passent de 61 à 63 sur 68, sans erreur observée et avec cinq abstentions. Sur les 75 rallyes télévisés de contrôle, les fins correctes passent de 12 à 17 avec sept erreurs et les gagnants corrects de 16 à 21 avec trois erreurs. Ces deux essais restent à compléter sur un autre terrain et sur iPhone physique.

### Comparaison sur deux matchs complets · 20 décembre 2026

Sur Mac, l’analyse vidéo avec Vision et le modèle embarqué a fourni les mêmes observations aux deux versions Swift. La relecture de ces observations avec la version de départ reproduit les séquences initiales. Aucune information de score, de serveur ou de fin ne sert d’entrée. Les seuils ont été ajustés pendant ces essais. Ils restent à vérifier sur des matchs indépendants, notamment en club et sur appareil physique.

**Plan fixe en simple** · Shi Yuqi – Lin Hangyang, 21–14 et 21–12. [Vidéo 0016](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/videos/0016.mp4) de FineBadminton-20K, 38 min 10 s à 25 images/s. Sur 1280 × 720, coins saisis (353,255), (927,254), (1023,601), (246,605). Shi côté caméra au départ, changement signalé à 21 min 40 s. Vérification des gagnants par les incréments du score. Le premier serveur est annoté et les suivants correspondent aux gagnants précédents. Les [annotations](https://huggingface.co/datasets/iLearn-Lab/Finebadminton-20K/blob/main/finebadminton-20K/0016_updated.json) couvrent 36 rallyes après un décalage de +10,5 s vérifié à l’image. Les autres limites sont estimées à la vidéo.

| Mesure sur 68 rallyes | Avant | Après |
| --- | ---: | ---: |
| Bon serveur à ±1 s | 11 | 68 |
| Un seul segment associé | 37 | 68 |
| Un seul segment, début à ±1 s et fin à ±2 s | 13 | 62 |
| Rallyes fragmentés / manqués | 25 / 6 | 0 / 0 |
| Séquences hors rallyes | 36 | 0 |
| Gagnants corrects / erronés / sans réponse | 7 / 1 / 60 | 61 / 0 / 7 |
| Fins correctes / erronées / sans réponse sur 36 annotées | 3 / 1 / 32 | 5 / 0 / 31 |

Une séquence est associée par sa dernière frappe, entre une seconde avant le début et deux secondes après la fin de référence. Seule la dernière séquence associée compte pour le verdict. Les sept points non attribués correspondent à cinq pauses de plus de 35 s, au changement de côté et au dernier point. Les trois autres types de fin proposés ont été revus à l’image. Les rallyes 36 et 56 semblent corrects, le 14 paraît être un retour au filet compté comme coup gagnant. Le bilan avec ces vérifications visuelles est de sept fins correctes, une erreur probable et 60 fins indéterminées.

**Match télévisé** · An Se Young – Pornpawee Chochuwong, 75 rallyes de référence dans ShuttleSet. Les bons serveurs passent de 1 à 34 et les rallyes en un seul segment de 43 à 59. Les deux versions donnent 16 gagnants corrects, trois erronés et 56 sans réponse. Les coupures limitent la vérification par le service suivant.

### Contrôle du suivi du volant · 17 décembre 2026

Essai local de la conversion Core ML sur Mac. Les neuf autres vidéos annotées du dossier [raw_data2](https://github.com/alenzenx/TrackNetV3/tree/d1d96f39d275970d3597a45926f4f46e6ee85e2c/raw_data2) ont été utilisées après réglage sur 00013. Les fichiers ont été vérifiés par identifiant de contenu Git. Le sous-ensemble de neuf vidéos est distinct du réglage de l’app. Un recoupement avec les données d’entraînement de TrackNet reste possible.

| Vidéo | Images | Volants visibles annotés | Détections | À moins de 12 px |
|---|---:|---:|---:|---:|
| 00001 | 1394 | 1246 | 1237 | 1222 |
| 00003 | 283 | 258 | 250 | 246 |
| 00004 | 234 | 225 | 230 | 225 |
| 00005 | 228 | 202 | 146 | 144 |
| 00006 | 179 | 164 | 142 | 139 |
| 00007 | 295 | 248 | 228 | 226 |
| 00009 | 502 | 451 | 452 | 443 |
| 00011 | 251 | 251 | 232 | 227 |
| 00012 | 289 | 240 | 223 | 210 |
| **Total** | **3655** | **3285** | **3140** | **3082** |

Seuil strict de 12 pixels après mise à l’échelle sur 1280 × 720. Le rappel est de 93,8 % des positions visibles annotées et la précision de 98,2 % des détections. Sur 00005, seules 144 des 202 positions annotées sont retrouvées. Le cadre automatique est proposé dans huit vidéos sur neuf, sans validation indépendante de sa précision dans ce lot. Cette évaluation porte sur la position du volant uniquement. Les images de clubs, mobiles ou mal éclairées peuvent donner des résultats très différents.

## Lecture et résumé du match · 17 décembre 2026

Après l’analyse, la vidéo reste en haut du rapport en portrait pendant le défilement des statistiques. En paysage et avec les très grandes tailles de texte d’accessibilité, le lecteur défile avec le reste de la page. Les flèches agrandissent la vidéo, un toucher affiche les commandes. La position, la vitesse, le son et le tracé du volant suivent le même lecteur. Le bouton de vitesse permet de ralentir une frappe jusqu’à 0,25×. Les raccourcis de relecture reviennent une seconde avant l’action.

Sous la vidéo, choisir **Mon côté** ou **Autre côté** si les deux sont observables. Le résumé présente les frappes estimées, la distance, la vitesse moyenne, les coups gagnants, les fautes au filet ou dehors et les points remportés sur les échanges attribués. Les points non attribués sont comptés séparément. En double, la distance couvre l’équipe et la vitesse moyenne est donnée par joueur. Les anciens rapports sans données de volant conservent le résumé des déplacements. Les résultats restent des estimations privées.

Dans l’historique, **Revoir avec la vidéo d’origine** invite à choisir le même fichier dans Photos. Seule la durée est comparée, deux vidéos de même durée peuvent être confondues. Les horodatages et les statistiques sont réutilisés sans débit ni nouvel envoi. Le tracé image par image reste limité à la première séance, car le rapport ne contient ni la vidéo ni la trajectoire brute. L’exemple inclus avec l’app reste accessible sans vidéo.

### Essai des achats iPhone

Le catalogue local `BCRTests/Analyste.storekit` appartient uniquement aux tests. Le test `AnalystStoreKitTests` utilise le filtre de prix de l’app, simule les trois achats au Canada avec un identifiant de compte aléatoire, puis vérifie le renouvellement et l’expiration. Le schéma normal n’active pas ce catalogue. Ne pas transférer ses identifiants internes fictifs à Apple.

| Référence | Identifiant du produit | Type | Canada |
|---|---|---|---|
| Analyse à l’unité | `ca.bcrapp.analyst.single` | Consommable | 9,99 $ |
| BCR Mensuel | `ca.bcrapp.premium.monthly` | 1 mois, niveau 2 | 10,99 $ |
| Coachs / Parents | `ca.bcrapp.coach.monthly` | 1 mois, niveau 1 | 29,99 $ |

Les trois produits existent dans la [fiche BCR 2.0](https://appstoreconnect.apple.com/apps/6758222166/distribution/ios/version/inflight) pour le Canada. Les fiches sont en préparation, avec les textes français Canada, anglais Canada et anglais États-Unis. Réutiliser [le consommable](https://appstoreconnect.apple.com/apps/6758222166/distribution/iaps/6848894342) et le [groupe BCR Analyste IA](https://appstoreconnect.apple.com/apps/6758222166/distribution/subscription-groups/22723735). Le groupe comporte Coachs / Parents (6849230134) et BCR Mensuel (6849230640). Aucun achat réel activé.

Avant soumission, configurer le service et la confidentialité, vérifier les notifications V2 et ajouter les captures de l’écran d’achat de la version signée pour l’équipe de validation. Joindre les premiers produits à la version 2.0 au moment de la soumission.

Le service refuse les reçus locaux Xcode. Pour le [Sandbox Apple](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/overview-of-testing-in-sandbox/), utiliser un iPhone avec le compte Sandbox canadien, une version signée en développement et le service HTTPS configuré pour Sandbox. Contrôler les droits après chaque achat, puis après fermeture et réouverture de BCR, renouvellement et remboursement.
