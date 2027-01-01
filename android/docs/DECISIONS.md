# Décisions BCR Android

[État](ETAT.md) · [Plan](PLAN.md) · [Audit de référence](AUDIT.md)

## 31 décembre 2026 · Accueil vide sur Android 8

| Sujet | Décision | Justification |
|---|---|---|
| Barre d’onglets et pages | La navigation mesure la barre, puis donne le reste de la hauteur aux pages, sans `Column` ni `weight`. | Sur l’émulateur Android 8, `weight` rendait parfois une hauteur de zéro avec des données justes : l’app restait vide après une connexion. Hauteur fausse dans 20 lancements sur 20 avant, 0 sur 20 après. |
| Cause | Très probablement le compilateur à la volée d’Android 8, non prouvé. | App compilée d’avance : 0 lancement faux sur 12. |
| Autres écrans | Inchangés. | `weight` y reste utilisé. Aucun autre défaut vu sur Android 8. |

## 31 décembre 2026 · Analyste IA

| Sujet | Décision | Justification |
|---|---|---|
| Construction | Demandée par le propriétaire après la mesure sur son téléphone. | Voir l’[étude](ETUDE-ANALYSTE.md). |
| Joueurs | Réseaux de MediaPipe sans sa bibliothèque. | Garde Android 8, évite environ 19 Mo et les mesures d’usage de Google. |
| Téléphone sans GPU utilisable | Analyse refusée, sans débit. L’exemple reste lisible. | Sur processeur, elle serait beaucoup trop longue. |
| Relecture après fermeture de l’app | La vidéo se choisit de nouveau. | L’app ne garde ni copie ni accès durable à la vidéo. |
| Annonce « Analyse IA » | De nouveau visible sur Android. | L’Analyste y existe. |

## 30 décembre 2026 · Version de production

| Sujet | Décision | Justification |
|---|---|---|
| Variante | `productionRelease` seulement, sans version de débogage ni boutique. | Une version ordinaire d’essai ne doit jamais toucher la production. Les achats restent fermés. |
| Réglages | Adresse et clé publiable de l’app iPhone, écrites dans le projet. | Elles sont publiques par nature. Aucun secret. |
| Signature | Hors du projet, avec `jarsigner`. | La clé d’envoi et son mot de passe restent chez le propriétaire. |
| Version | 1.0, code 1. | Première version publique. Modifiable jusqu’au premier envoi. |
| Annonce « Analyse IA » | Masquée sur Android seulement, par son identifiant. | L’Analyste n’y existe pas. L’annonce et la production restent inchangées. **Retiré le 31 décembre 2026.** |
| Compte Google | Organisation, choisi par le propriétaire. | Le test de 12 personnes ne vise que les comptes personnels. |

## 27 décembre 2026 · Étape 12

| Sujet | Décision | Justification et portée |
|---|---|---|
| Portée | Code et tests seulement. | Accord du propriétaire de finir les étapes. Aucun achat, produit, dépense, publication ou changement au serveur. |
| Boutique absente par défaut | Réglage de compilation `-Pboutique=true`, puis signal `play` du serveur. | Le champ `store` vaut déjà vrai sur staging pour l’App Store. S’y fier aurait vendu sans vérification. |
| Qui accorde un droit | Le serveur seul. L’app confirme à Google uniquement ce qu’il a accepté. | Un achat non vérifié est remboursé par Google au lieu d’être perdu. |
| Produits | Mêmes identifiants que chez Apple. Prix affichés par Google. | Un abonnement pris sur iPhone compte aussi sur Android, sans second paiement. |
| Changement de forfait | Se fait dans Google Play, pas dans l’app. | Comme sur iPhone. Évite les calculs de prorata. |
| Analyste | [Étude](ETUDE-ANALYSTE.md), puis essai mesuré sans dépense, autorisé par le propriétaire le 27 décembre 2026. | La construction demande un accord séparé, après la mesure de vitesse sur un vrai téléphone. |

## 27 décembre 2026 · Étape 11 · Préparation Google Play

| Sujet | Décision | Justification et portée |
|---|---|---|
| Icône | Fond rouge et feuille blanche, comme sur l’iPhone. | L’icône provisoire était inversée. |
| Nom | « BCR » par défaut, « BCR Staging » pour la version d’essai. | Les deux peuvent être installées ensemble sans se confondre. |
| Confidentialité | Lien dans Réglages vers la page publique de BCR. | Google le demande dans l’app et dans la fiche. |
| Langues | L’App Bundle garde le français et l’anglais ensemble. | On change de langue dans l’app sans téléchargement. |
| Images de la fiche | Vraie app, joueurs fictifs, produites par `StoreShotsTest`. Aucun rang ni superlatif sur BCR. | Aucun nom réel sans choix du propriétaire. |
| Public | 14 ans et plus pour un compte. Moins de 13 ans non visés. Proposition à valider. | Règle déjà en place à l’inscription. |
| Version signée | Certificat de débogage de l’ordinateur, pour les essais seulement. La clé d’envoi sera créée par le propriétaire. | Aucun secret dans le dépôt ni créé à sa place. |

## 27 décembre 2026 · Étape 10 · Sécurité

| Sujet | Décision | Justification et portée |
|---|---|---|
| Effacement | L’intention est écrite avant d’effacer, puis retirée à la fin. Le lancement suivant termine un effacement interrompu, pour le seul compte visé. | Une app arrêtée au mauvais moment ne doit rien laisser du compte quitté. |
| Lecteur web | Témoins et stockage de YouTube effacés avec le reste. | Ils ne sont pas à BCR, mais ils viennent de BCR. |
| Bibliothèques | Guava forcé à 33.7.2, malgré une faille sans effet dans BCR. | Correctif disponible, sans coût. |
| Revue | Faite par l’auteur du code. | Le plan prévoyait un regard indépendant. Il reste à obtenir avant une publication. |

## 27 décembre 2026 · Étape 9 · Finition

| Sujet | Décision | Justification et portée |
|---|---|---|
| Tablette | Même écran, contenu centré sur 720 dp au plus. Pas de double colonne. | Rien n’est coupé et les parcours restent ceux du téléphone. |
| Mesures | Faites sur `stagingRelease`, optimisée par R8, avec un émulateur. Elles servent de référence entre deux versions. | Un émulateur ne prédit pas un vrai téléphone. Un essai sur appareil reste à faire. |
| Tests | La fermeture d’un test arrête d’abord le travail du compte, puis rend le fil principal. | Un test unitaire échouait au hasard à cause de ce retour tardif. |

## 27 décembre 2026 · Étape 8 · Partage et alertes

| Sujet | Décision | Justification et portée |
|---|---|---|
| Image d’une fiche | Dessinée sur le téléphone en 1080 × 1920, à taille fixe, à partir de `bcr_profile_card_v1` lue au toucher. | Même contenu que l’iPhone. Une fiche sans cote ni rang reste sobre, rien n’est inventé. L’image dit « Rejoins BCR » sans nommer de boutique, car l’app n’est pas publiée. |
| Prêt de l’image | Accès en lecture seule, pour la seule app choisie. Chaque partage a son fichier, les anciens partent après une heure. | Une autre app peut encore lire l’image précédente. |
| Lien public | Pas de lien. | BCR n’a pas d’adresse web confirmée pour une fiche. Voir [besoins serveur](BESOINS-SERVEUR.md). |
| Alertes | Quatre thèmes, tous éteints au départ : places gagnées, nº 1 au Canada, vidéos, annonces et Journal. La permission d’Android n’est demandée qu’au premier choix. | L’app compare ce qu’elle lit à ce qu’elle a déjà vu. Aucun service d’envoi ni identifiant d’appareil. La fin d’essai de l’iPhone relève de la V2. |
| Premier relevé | Muet. Couper puis réactiver un thème repart de zéro. | Une nouveauté ancienne n’est pas une nouveauté. |
| Doublons | Un seul relevé à la fois. Le repère est gardé avant l’affichage. | Une app arrêtée entre les deux peut manquer une alerte, jamais la répéter. |
| Nuit | Rien n’est lu ni envoyé de 22 h à 8 h, heure de Montréal. Le premier relevé du matin reprend ce qui manque. | Même règle que l’iPhone, changements d’heure compris. |
| Fréquence | Toutes les trois heures environ, avec réseau et batterie suffisante, seulement si une alerte ou un widget en a besoin. Android choisit le moment. | Aucune promesse d’heure exacte. Un échec attend le passage suivant. |
| Ouverture | Une alerte ouvre son écran sans rejouer la vidéo de lancement. Une vidéo demandée passe avant l’édition qui s’ouvre d’elle-même. | L’intention peut être imitée par une autre app : seules les formes connues passent, et elles n’ouvrent que des écrans publics ou le sien. |
| Widgets | « Mon classement BCR » et « Mes points au Canada », repris de l’iPhone. Ils lisent le dernier résumé gardé, jamais le réseau. Le résumé ne contient ni le nom ni le numéro de membre. | Parité, dans l’accord du 26 décembre au soir. Le résumé part à la déconnexion. |
| Texte des widgets | Suit la taille du téléphone jusqu’à 125 %. Trop bas, le widget retire la date et la troisième discipline. | Un widget ne défile pas. |

## 27 décembre 2026 · Étape 7 · Moments forts

| Sujet | Décision | Justification et portée |
|---|---|---|
| Section vide | Sans moment fort publié, la section est absente de l’accueil. | L’iPhone de staging montre « Bientôt ». Une carte sans contenu serait une commande factice. |
| Affiches | Une rangée ne signe rien. Elle montre une carte rouge BCR, ou l’affiche déjà gardée après une ouverture. Le lecteur demande l’affiche de la vidéo ouverte. | Le serveur signe un fichier à la fois. Une affiche par carte serait une demande par élément. |
| Préparation | Aucune vidéo préparée depuis l’accueil. Dans le lecteur, les deux suivantes au plus, une seconde après la première image. Rien en économie de données. | L’iPhone prépare de une à quatre vidéos dès l’accueil. Sur Android, seule une personne qui regarde consomme des données. |
| Copie sur l’appareil | 200 Mo au plus, 30 jours sans lecture au plus, hors des sauvegardes. La vidéo se garde pendant sa lecture. Copie effacée avec le compte. | L’iPhone joue puis télécharge la même vidéo une seconde fois. Une vidéo retirée ne s’ouvre plus depuis une liste relue. |
| Lien signé | Demandé au moment de lire, repris 45 s au plus, jamais écrit sur le disque. Adresse exacte du fichier demandé exigée. | Un lien vaut 60 s. Après un refus, le lecteur en demande un autre. |
| Son | Un seul lecteur. Pause si une autre app prend le son ou si les écouteurs sont débranchés. La reprise attend un toucher. | Un seul son actif, sans surprise au retour. |
| Décodage | Si le décodeur vidéo du téléphone échoue, celui d’Android prend le relais. | Échec constaté sur l’appareil d’essai Android 17. |

## 27 décembre 2026 · Étape 6

**Autorisation reçue** · Enchaînement des étapes et envoi sur `android`, accordés par le propriétaire le 26 décembre au soir. Mêmes limites qu’à l’étape 5.

| Sujet | Décision | Motif et contrôle |
|---|---|---|
| Palmarès | Lu en une demande avec `bcr_event_v1`. | L’iPhone en fait de 5 à 14. Comparé sur 16 tournois principaux de staging : mêmes gagnants. Un tableau d’exhibition est écarté par le nombre de joueurs attendu, un en simple et deux en double. |
| Tournoi ouvert depuis un lien | Son titre et ses dates viennent de `bcr_event_v1`. | L’iPhone les déduit des journées de matchs, ce qui décale les dates d’un tournoi sans match le premier jour. |
| Favoris de tournois | Sur cet appareil, chiffrés, un rangement par compte et un pour l’invité. | Même règle que les joueurs. |
| « J’y participe » | Visible pour un compte connecté, tournoi à venir ou en cours. Le texte rappelle que l’inscription se fait auprès de l’organisateur. | Une intention n’est pas une inscription. |
| Actualité | Un tournoi ouvert se relit au retour dans l’app après 5 min ou un changement de jour, sans effacer l’écran. | Éviter un écran vide à chaque retour. |
| Journée de plusieurs pages | Tout repart du début si le relevé change pendant la lecture. | Deux relevés ne se mélangent jamais. |
| Match dans la fiche | Le titre du tournoi se touche, pas la ligne du match. | Comme sur iPhone. |
| Diffusion BCR | Une coupure retire l’annonce de l’accueil mais n’arrête pas la vidéo ouverte. | L’iPhone dirait à tort que le direct est terminé. |
| Lecteur YouTube | Vue web isolée, domaine `youtube-nocookie.com`, liens touchés ouverts dans le navigateur. Image et son s’arrêtent hors de l’app. | Aucune bibliothèque de plus. |
| Circuit inconnu | Non affiché. | Ne pas montrer un code interne. |
| Grand texte | Le bloc calendrier garde sa taille et les dates sont écrites à côté. | Les chiffres étaient coupés à 200 %. |
| Signaler une erreur sur un match | Absent. | Sur iPhone, le bouton annonce seulement « bientôt ». |
| Résultats en direct généralisés | Absents. | Aucun service ne les fournit, voir [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). |

## 27 décembre 2026 · Étape 5

**Autorisation reçue** · Le propriétaire a accepté l’envoi de l’étape 4, Journal compris, et l’étape 5. Il a ensuite autorisé l’enchaînement des étapes et leur envoi sur `android`. Les autres limites restent : staging seulement, aucun changement du serveur, de l’iPhone, de `main` ou de la production, aucune dépense.

| Sujet | Décision | Motif et contrôle |
|---|---|---|
| Vignettes de photos | Tuiles numérotées. Une photo est signée quand on l’ouvre. | Une signature par vignette serait une demande par élément. À remplacer dès que le serveur signe une page entière. |
| Achat de photo, studio | Absents. | Le site public pointe sur la production et l’achat est hors de cette version. |
| Chronologie | Une seule lecture par pages de 50, partagée par le bilan, la courbe et les matchs, 20 pages au plus. | L’iPhone relit les premières pages. |
| Tournoi incomplet | Un tournoi coupé par une fin de page attend la suite. | Son bilan serait faux. |
| Matchs et tournois | Un match ou un tournoi de la fiche ne se touche pas encore. | L’écran arrive à l’étape 6. |
| Association | Proposée après la connexion à un joueur sans fiche, puis dans Ma fiche et sur une fiche. « Plus tard » ouvre l’app. | Comme sur iPhone. |
| Association sans dernière réponse | Considérée faite si le serveur l’a confirmée, même si la relecture du compte échoue. | Éviter un second essai qui serait refusé. |
| À propos | Seuls les champs changés partent. Si la fiche a changé ailleurs, elle est relue et la saisie reste. | Ne rien écraser. |
| Partage de la fiche, moments forts | Aux étapes 8 et 7. | Ordre du plan. |
| Grand texte | À partir de 150 %, la barre d’onglets de la fiche glisse. | Cinq mots ne tiennent pas à 200 %. |

## 26 décembre 2026 · Étape 4

**Autorisation reçue** · Le propriétaire a accepté l’envoi de l’étape 3 sur GitHub et le début de l’étape 4. L’étape 5 attend son accord.

| Sujet | Décision | Motif et contrôle |
|---|---|---|
| Journal | Inclus : carte d’accueil, édition, archives, ouverture unique. Extraits vidéo, liens vers matchs et fiches, page personnelle aux étapes prévues. | Recommandé par le plan, confirmé par le propriétaire le 26 décembre. |
| Fiches et tournois | Un nom ou un lien d’annonce vers une fiche ou un tournoi ne se touche pas encore. | Aucun lien vers un écran absent. S’active aux étapes 5 et 6. |
| Onglet Tournois | Présent, avec un message qui annonce une prochaine version d’essai. | Garder la barre définitive sans simuler de contenu. |
| Favoris de joueurs | Avancés de l’étape 5. Étoile dans la recherche, liste dans Joueurs et Ma fiche. Sur cet appareil, par compte. | Les textes de la recherche iPhone en dépendent. |
| Ta cote, joueurs du même niveau | Restent à l’étape 5. | Demandent une fiche associée. |
| Ma fiche, moments forts, photographe | Textes adaptés à ce qui fonctionne. Moments forts absents de l’accueil, tuile photographe absente de Plus. | Ne rien promettre de faux. |
| Page suivante en échec | La liste reste et le bouton réessaie. Si le classement a changé entre deux pages, il repart du début. | L’iPhone s’arrête sans le dire. Deux classements ne se mélangent jamais. |
| Actualité des listes | Annonces et Journal relus après 5 min, classements après 30 min, ou en tirant vers le bas. | Le projet vise une mise à jour quotidienne des classements. |
| Avatars | Lus par lot de 100 au plus et gardés 5 min. | Le serveur ne les joint pas aux listes. |
| Liens web | Ouverts par le navigateur, dans un onglet intégré s’il en offre un. | Pas de bibliothèque de plus. |
| Grand texte | À partir de 150 %, la cote passe sous le nom et l’avatar des classements s’efface. | Un nom d’un seul mot rétrécit au lieu de se couper. |

## 26 décembre 2026 · Étape 3

**Autorisation reçue** · Le propriétaire a accepté l’étape 3, sur staging seulement. L’étape 4 attend son accord.

| Sujet | Décision | Motif et contrôle |
|---|---|---|
| Écran après connexion | Réglages est le seul écran de l’app. La barre à cinq onglets apparaîtra avec les premiers écrans réels. | Aucun onglet vide ni commande factice. |
| Association à une fiche | Reste à l’étape 5. Un joueur entre directement dans l’app. | L’association dépend de la recherche et des fiches. |
| Contrat photographe | Inclus dans le parcours, comme sur iPhone. Refuser ou reporter ouvre l’app sans l’accès photographe. | Périmètre encore à confirmer par le propriétaire. Facile à retirer. |
| Session | Chiffrée par une clé du Keystore, hors des sauvegardes. Un seul renouvellement à la fois. Aucune demande relancée en silence. | Une demande peut modifier des données. Un appel n’est refait qu’une fois, après un refus 401 qui précède toute exécution. |
| Suppression sans réponse | L’app dit que le compte est peut-être supprimé, sans l’affirmer. Le doute est levé dès que le compte répond. | Écart voulu avec l’iPhone, qui conclut à une suppression. Voir [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). |
| Fin de session | L’accueil explique pourquoi la personne est déconnectée. | L’iPhone revient à l’accueil sans message. |
| App fermée avant la confirmation | Retour à « Vérifie ta boîte courriel ». L’âge, la province et l’adresse sont gardés chiffrés 24 h au plus. Le mot de passe n’est jamais gardé. | Reprise liée à la même adresse. |
| Textes | Repris de l’iPhone, sans les mentions Apple. « Cet appareil » remplace « cet iPhone ». Aide du choix de langue identique à l’iPhone, l’écran Réglages existant maintenant. | [account.xml](../app/src/main/res/values/account.xml) |

## 26 décembre 2026 · Étape 2

**Autorisation reçue** · Le propriétaire a validé l’étape 1, demandé l’étape 2 et accepté le contrat du SDK Android. L’étape 3 attend son accord.

| Sujet | Décision | Motif et contrôle |
|---|---|---|
| Titres | Titres condensés droits, au lieu de l’italique annoncé dans l’audit et le plan. | Le Swift demande l’italique, mais les [captures iPhone](captures/langue-fr.png) montrent des titres droits. Le rendu réel fait foi. À confirmer par le propriétaire. |
| Vidéo et réglages | Lecteur intégré d’Android, sans Media3 ni DataStore. | Une seule vidéo locale muette. La langue est déjà conservée par le système ou AppCompat. |
| Choix de langue | Français et anglais, avec une coche sur la langue active. Texte d’aide adapté. | Le mandarin est hors demande. L’écran Réglages n’existe pas encore, l’aide ne peut donc pas y renvoyer. |
| Environnements | Identifiants distincts. Seule la variante staging de débogage se compile. | Aucune sortie possible vers la production à cette étape. |
| Tests sur Android 17 | Espresso 3.7.0 fixé pour les tests seulement. | La version fournie par Compose appelait une méthode retirée d’Android 17 et faisait échouer les essais. |

## 26 décembre 2026 · Étape 1

**Autorisation reçue** · Le propriétaire a validé l’étape 0 et demandé le plan documentaire uniquement. L’arrêt indiqué dans la section historique est levé pour cette seule étape. [Le plan](PLAN.md) reste soumis à validation. Aucun choix technique ci-dessous ne vaut accord de développement.

| Sujet | Proposition ou règle | Motif et contrôle |
|---|---|---|
| Minimum | Proposer Android 8.0, API 26. | 99,0 % en cumulant les parts par API du [fichier Google](https://dl.google.com/android/studio/metadata/distributions.json) du 1er octobre 2026, consulté le 26 décembre. Dates civiles et canaux natifs. Mesure de version du système, sans estimation propre au Canada ou à BCR. Recalcul et comparaison dans le plan. |
| Architecture | Kotlin, Compose, Material 3 BCR, MVVM, coroutines et Flow. Un module applicatif, injection par constructeur, Navigation 3 et cinq piles. | Garder navigation, session, règles sportives et accès aux données testables séparément. Choisir les versions stables compatibles avant chaque ajout. Aucune bibliothèque installée. |
| Données | Transport OkHttp et sérialisation Kotlin proposés. Une demande de données par liste ou page à froid, y compris identités, titres et signatures nécessaires. | Les lots supplémentaires restent des appels. Mesurer aussi les fichiers séparément. Suspendre la validation du parcours incomplet et consigner tout besoin dans [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). |
| Sécurité | Staging seul pour les essais. Session chiffrée, renouvellement unique, reprise d’inscription liée à la même adresse confirmée et limitée à 24 h. | Vérifier purge et changement d’identité. Une session refusée après perte de réponse ne prouve aucune suppression. Aucune répétition automatique de l’opération. |
| Parité | Viser le sombre iPhone en FR/EN, soumettre les adaptations Apple et de contraste. Proposer Journal et parcours photographe en V1. Les deux widgets restent à délimiter. | Les captures validées ne couvrent qu’une partie des états. Comparer chaque vue et consigner les écarts. Les fonctions conditionnelles attendent leur contrat et leur validation. |
| Direct et partage | Distinguer diffusion BCR, résultats de journée et éventuel flux général. Séparer story, lien public et retour du widget. Alertes locales volontaires. | Seule la diffusion avec tableau facultatif est repérée. Domaine, repli Web et ressource publique du lien restent à confirmer. Aucun push présumé. |
| Arrêt | Présenter l’étape 1 et attendre un accord explicite pour l’étape 2. | Aucun projet Gradle, installation, développement, test applicatif, envoi distant ou changement serveur à cette étape. La V2 requiert son propre accord. |

## 26 décembre 2026 · Étape 0 · Historique

| Sujet | Décision ou consigne retenue | Justification et portée |
|---|---|---|
| Base de comparaison | `dev/frontend` à `5b7cb5a69e3c8e9a4c6b3c951996d3a970d18618`, fusion de la [PR 88](https://github.com/humatwin/BCR/pull/88). | La branche de destination et le commit ont été vérifiés sur GitHub et dans le clone. Le code de référence est celui de cette révision, sans présumer de la version distribuée. |
| Isolation | Clone dédié dans `/Users/jeen.nico/BCR-android`, branche locale `android`. Seul `android/docs/` est livré à cette étape. | Les instructions Android du propriétaire priment sur le flux iPhone de [AGENTS.md](../../AGENTS.md). Ne pas ouvrir l’autre copie du projet, modifier iOS, basculer sur main, pousser vers dev/frontend, publier ou fusionner. Aucun envoi distant réalisé. |
| Autorisations | Staging uniquement. Aucune modification de base ou fonction serveur. Aucun achat, abonnement réel, service payant, déploiement ou publication. | Les questions techniques sont inscrites dans [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). Les accès et identités restent hors des livrables. |
| Preuve | Quand une ancienne note contredit le code, le parcours Swift à cette révision fait foi pour cet audit. Les observations visuelles, les tests isolés et les métadonnées sont distingués. | Le filtre initial est Principaux, l’onglet Autres est retiré, la fiche s’ouvre sur Photos et les favoris locaux survivent à la déconnexion. Le direct YouTube est distinct de la démo par terrain. |
| Localisation | Android en français et anglais. Les textes iPhone sont indexés dans les deux langues, y compris les clés anciennes. | Le mandarin présent sur iPhone est hors de la demande Android. Douze clés marquées ◇ et le logo de la story concernent la plateforme Apple. Aucune formulation de remplacement n’est arrêtée à ce stade. |
| Identité et sport | Conserver UUID, numéro de membre textuel, rôles, scores bruts, ordre des côtés, dates civiles de Montréal et provenance. Aucune fusion sur le seul nom ni déduction médicale. | Règles de [DECISIONS.md côté iPhone](../../DECISIONS.md) et [AGENTS.md](../../AGENTS.md). Aucune donnée fictive, promesse de direct ou commande factice. |
| Performance | Une requête groupée par liste ou page, aucune par élément. Les demandes de signature et de métadonnées sont comptabilisées indépendamment du transfert des fichiers. | La PR 88 supprime une source de requêtes unitaires. Les autres écarts sont consignés. Le cache seul ne démontre pas la conformité à froid. |
| Portée des preuves | Les images contenant des noms de joueurs sont exclues du dépôt. Les captures restantes montrent l’interface de staging sans compte personnel. | Respecter la confidentialité et éviter un export d’identités. Les raccourcis Debug ne prouvent pas le parcours complet. |
| Point d’arrêt | Étape 0 uniquement. L’étape 1 attend l’accord du propriétaire. | Technologies demandées pour la suite, Kotlin, Jetpack Compose, Material 3 adapté, MVVM, coroutines et Flow. Aucune bibliothèque ajoutée. La proposition de version minimale et de couverture chiffrée relève du plan. Les abonnements et l’Analyste restent une seconde version après accord distinct. |

### Sujets ouverts à la fin de l’audit

- Degré de couverture des résultats en direct au-delà de la seule diffusion BCR, URL publiques de partage et destinations disponibles en staging.
- Périmètre des widgets, du Journal et de l’espace photographe au regard des écrans iPhone. Leur inventaire ne vaut pas autorisation de vente ni de publication.
- Contrats groupés réellement utilisables et confirmation des comportements d’inscription et de suppression sur staging.
- Écarts à soumettre pour les textes propres à Apple, la confidentialité, l’accessibilité et les états inconnus. Une reproduction visuelle ne doit pas transformer une donnée absente en résultat.
