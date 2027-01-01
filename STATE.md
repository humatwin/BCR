# BCR handoff • 2026-12-20

## Version 2.0.3 soumise à la revue d'Apple · 31 décembre 2026

Demande de JN : préparer une soumission avec toutes les mises à jour récentes. Version 2.0.3, build 20270101 : historique par saison, recherche H2H, blocages à l'actualisation corrigés (PR 104, 105 et 107). L'App Store montre la 2.0.1 jusqu'à la sortie de la 2.0.3. Apple a approuvé la 2.0.2, mais JN a choisi de la sauter : la 2.0.3 la remplace et reprend ses nouveautés. 261 tests réussis, archive Release signée et vérifiée (commit `f61d80e`), essai en lecture avec la production au simulateur. Build envoyé le 31 décembre à 21 h 07 et soumis à 21 h 13, à la demande de JN. Sortie automatique dès l'approbation d'Apple, à la demande de JN. Fiche en français et en anglais seulement. Les notes annoncent les matchs depuis 2009-2010, en production depuis le soir même, avec l'accord de JN. Pas essayé : iPhone physique, mise à jour par-dessus la 2.0.1, connexion et achats. Notes : [README](ios/README.md).

## iPhone · Prêt pour l'historique complet · 2026-12-31

Demande de JN, avant la mise en production de tous les matchs depuis 2010.

- H2H : les dix adversaires de simple les plus fréquents, puis une recherche par nom pour tous les autres. Sans la version 2 du serveur, l'app lit une fois toute la liste actuelle et cherche dedans.
- Matchs : une saison à la fois, avec recherche par adversaire, partenaire ou tournoi. Forfaits montrés, jamais comptés. Jour non publié : « tournoi du … ».
- Face-à-face : dix matchs d'abord, puis « Voir plus ».
- `Archive.swift` : une fonction absente (404), trop lente (5xx, après un nouvel essai) ou sans `recent:true` laisse l'écran actuel. L'archive est lue environ une semaine après un tournoi ; `recent` confirme que le serveur y ajoute les derniers matchs.
- Reste : tournois par saison et pages des anciens tournois (`bcr_find_events_v4`, à créer côté serveur), application Android.

## Version 2.0.2 soumise à la revue d’Apple · 30 décembre 2026

Demande de JN. Version 2.0.2, build 20261231 : partage avec code QR, défi du face-à-face, demande de note, nouvel Analyste, caméra basse, appels groupés et photos d’annonces gardées. Une première archive (build 20261230) gardait l’ancien Analyste à cause des droits sur les vidéos de l’apprentissage. JN a demandé le même jour d’inclure le nouveau, en disant avoir vérifié. 255 tests réussis sur simulateur, archive Release signée et vérifiée, rangée dans Xcode → Organizer. Soumise le 30 décembre à 21 h 12, à la demande de JN. Sortie manuelle : après l’approbation, il faut publier la version dans App Store Connect. Build pas essayé par Claude sur iPhone physique. Notes de mise à jour : [README](ios/README.md).

## Analyste IA · frappes et coups appris · 30 décembre 2026

Demande de JN : une analyse beaucoup plus juste. Fusionné dans `dev/frontend` le 30 décembre 2026 avec l’accord de JN, pour ses essais sur iPhone, sans publication. En simple filmé de haut, deux petits réseaux repèrent les frappes et nomment les coups. Sur 819 coups de matchs non vus à l’apprentissage : bon joueur 619 → 710, bien nommés 299 → 510, coups en trop 36 → 43. Sur un match filmé en direct, jamais utilisé : 93 → 112 coups au bon joueur sur 118, coups inventés 1 → 5, aucun faux gagnant. Caméra basse et double inchangés. Pas encore essayé sur iPhone. JN a décidé le 30 décembre 2026 de l’inclure dans la 2.0.2. Constat sur les droits des vidéos de l’apprentissage : voir ANALYSTE.md. Mesures et limites : [ANALYSTE.md](ios/ANALYSTE.md).

## Analyste IA · bon joueur en simple · 30 décembre 2026

Demande de JN : trop de coups donnés au mauvais joueur. Cause : un coup manqué inversait les joueurs jusqu’à la fin de l’échange. L’échange est maintenant résolu en entier, puis le coup oublié est recherché. Contrôle à l’aveugle, 106 coups d’échanges tirés au hasard : caméra haute, bon joueur 42 sur 52 → 54 sur 58 ; caméra basse, 28 sur 34 → 29 sur 34, avec une frappe inventée de plus. 93 gagnants justes et aucun faux, inchangé, sur le match en caméra haute. Sur les 333 coups annotés de trois autres vidéos, bon joueur 85 % → 95 %, F1 83,1 → 85,6, mais coups en trop 19 → 32 et deux gagnants de moins, sans aucun faux. Plus de la moitié de ces coups en trop sont de vrais coups mal datés : à 0,5 s près, 6 → 11. Sur 486 autres coups, jamais utilisés pour régler, bon joueur 84 % → 91 %, coups en trop 22 → 31. JN a choisi de garder la correction après avoir vu ce recul. 254 tests réussis sur simulateur, compilation Release réussie ; rien d’essayé sur iPhone. Fusionné dans `dev/frontend` le 30 décembre avec l’accord de JN ; pas encore dans une build. Voir `ios/ANALYSTE.md`, « Bon joueur en simple ».

## Analyste IA · caméra basse · 28 décembre 2026

Demande de JN après DeRaj – Bianchini. Quand la caméra est à moins de 3 m du sol (mesuré avec les coins du terrain), `LowCamera` résout chaque échange en entier. Sur 61 frappes de contrôle : 7 → 45 trouvées, bon joueur 33 sur 45. Sur une autre vidéo jamais vue : 6 → 20 frappes sur 22, bon joueur 19. Bons cadrages inchangés. Types de coups, style, distances et conseils sont masqués dans ce cas, avec un avertissement avant tout débit. 251 tests réussis sur simulateur ; avertissement pas encore vu à l’écran avec une vraie vidéo, rien d’essayé sur iPhone. Sur la branche `claude/project-thread-1jx3k8`, non fusionné. Voir `ios/ANALYSTE.md`, « Caméra basse ».

## Partage avec lien, défi et demande de note · 26 décembre 2026

Demande de JN, pour faire connaître l’app. Les images partagées portent un code QR vers l’App Store (`AppLink`). Le bouton de partage ouvre un aperçu (`StoryShare.swift`) : image seule pour Instagram, image avec texte et lien pour Messages, ou lien copié pour l’autocollant d’une story. Le face-à-face a son image (`HeadToHeadShare.swift`) : « Défie ce rival » quand la fiche du compte est l’une des deux, « Partager ce face-à-face » sinon. `ReviewPrompt` demande une note après un partage terminé ou quand le titulaire regarde sa fiche après une hausse de sa cote établie, à partir de trois jours d’utilisation, une fois par version et au plus tous les quatre mois ; Apple décide de l’affichage. « Voir les photos » ouvre `bcrapp.ca/?photos`, car l’accueil du site présente maintenant l’app (dépôt `bcr-site`). Aucun changement du serveur. Pas dans la 2.0.1 : à inclure dans la prochaine version.

## Titres de tournois lus en un appel · 26 décembre 2026

La fiche d’un joueur appelait `bcr_event_status_v1` pour chaque tournoi de sa chronologie, seulement pour afficher son nom. Un seul appel, `bcr_event_titles_v1`, les lit maintenant ensemble (`EventTitles`). Migration 60 (`dev/backend`) installée en production le 26 décembre avec l’accord de JN : la version peut partir. 236 tests réussis sur simulateur ; pas encore essayé sur iPhone.

## Noms Élite lus en un appel · 26 décembre 2026

`EliteDirectory` demandait la fiche complète (`bcr_profile_v1`) de chaque joueur affiché pour savoir si son nom est en cristal. Les noms qui apparaissent ensemble partent maintenant dans un seul appel, `bcr_elite_players_v1`, par lots de 100. Même règle Élite, même revérification après 5 minutes, même réaction à une fiche devenue privée. Migration 59 (`dev/backend`) installée en production le 26 décembre avec l’accord de JN : la version peut partir. 232 tests réussis sur simulateur ; pas encore essayé sur iPhone.

## Analyste IA · mauvais cadrages · 25 décembre 2026

L’Analyste compense une caméra qui tremble ou un trépied déplacé (`CameraMotion`), agrandit le terrain dans une vue large ou verticale et retrouve mieux le joueur éloigné. Un coin coupé par le cadre se place dans une marge autour de l’image. Sur 333 coups annotés, F1 des coups : 81 → 83 sur le plan d’origine, 25 → 82 en caméra tremblée, 76 → 83 en vue large ; une vidéo verticale, refusée avant, donne 82. Aucun nouveau modèle, aucune dépendance, aucun coût. Suite iOS complète réussie sur simulateur. À vérifier sur iPhone réel : durée d’analyse et déplacement des coins. Voir [le guide](ios/ANALYSTE.md). Fusionné dans dev/frontend le 25 décembre 2026, après l’envoi de la 2.0.1 (build 20261226) à Apple : à inclure dans la prochaine build. Demande de JN le 2026-12-25 : inclus dans la 2.0.1 (build 20261227), qui remplace la build 20261226 en revue chez Apple.

## Moments forts gardés sur l’iPhone · 22 décembre 2026

Une vidéo déjà vue et son affiche restent dans les caches de l’app (`HighlightStore`, 200 Mo au plus, 30 jours sans lecture) : elles s’ouvrent sans téléchargement, même après un redémarrage. L’affiche remplace l’écran noir pendant le départ. À l’ouverture de l’accueil, les quatre moments forts se téléchargent d’avance, en Wi-Fi seulement (demande de JN). Le premier se télécharge aussi hors Wi-Fi ; dans le lecteur, les deux vidéos suivantes se préparent. Jamais en mode données réduites. L’affiche tient lieu d’attente : la roue n’apparaît qu’après 2 s, et une coupure brève est réessayée avant d’afficher une erreur. Aucun changement du serveur. Part avec la 2.0.1 (build 20261226).

## Rappel des courriels indésirables · 22 décembre 2026

Après une inscription et dans « Mot de passe oublié », le rappel « Rien reçu ? Regarde dans tes courriels indésirables (pourriel). » est maintenant encadré et plus gros ; pour le mot de passe, il est placé au-dessus du champ du code. Français, anglais et chinois. Part avec la 2.0.1 (build 20261227).

## Abonnements Analyste dans la 2.0 · 22 décembre 2026

`BCR_ANALYST_URL` est réglé en production : BCR Mensuel, Coachs / Parents et l’analyse à l’unité s’affichent et s’achètent dans l’app. Le serveur (`dev/backend`, migration 54 et routes `/analyst/`) vérifie chaque achat auprès d’Apple. Le prix affiché est celui de la boutique Apple de la personne. Le manifeste de confidentialité déclare l’historique d’achats. Achat Sandbox réel pas encore essayé.

Un tarif n’est jamais inerte sans explication : un invité voit « Créer un compte ou me connecter » sur chaque offre, un compte connecté lit que l’App Store ne propose pas encore l’achat quand Apple ne fournit pas le produit. Build 20261224.

## Lien vers BCR Photos dans la version App Store · 22 décembre 2026

La fiche joueur affiche « Voir les photos sur bcrapp.ca » en production aussi, même sans photo publiée (`BCR_PHOTO_URL`). Aucun texte d’achat en Release. Build 20261223.

L’espace photographe explique que les photos se mettent en ligne sur bcrapp.ca et garde « Vendre mes photos » en production. Sans contrat signé, « Signer le contrat » ouvre le contrat. Le contrat est publié en production depuis le 22 décembre 2026.

## App Store · iPad conservé · 22 décembre 2026

La version 1.0 en ligne est universelle et Apple refuse une mise à jour qui retire l’iPad. L’app et le widget visent donc iPhone et iPad. Sur iPad, la mise en page de l’iPhone tient dans une colonne centrée sur fond noir. Pas encore compilé ni vérifié sur simulateur iPad. Un bouton « Signaler » sur les fiches et les photos ouvre un courriel à BCR (règle Apple 1.2).

## Tournois et fiche joueur · 21 décembre 2026

L’étoile de favori n’est plus à côté des tournois dans la liste ; elle reste en haut à droite de la page d’un tournoi. Le filtre des favoris à côté de la recherche est conservé. « À propos » (PR 28, reprise ici) s’affiche seulement dans l’onglet Progression de la fiche et se modifie dans Réglages.

## Mot de passe oublié dans l'app iPhone · 21 décembre 2026

Sur l'écran de connexion, « Mot de passe oublié » envoie un code par courriel (`/auth/v1/recover`). La personne l'entre dans l'app avec son nouveau mot de passe (`/auth/v1/verify`, puis `PUT /auth/v1/user`) et se retrouve connectée. Rien ne passe par bcrapp.ca. Le message est le même que l'adresse ait un compte ou non. Le modèle « recovery » de Supabase doit afficher `{{ .Token }}`, et sans lien : un antivirus de messagerie qui ouvre le lien consomme aussi le code.

## BCR Photos · « Vendre mes photos » sans reconnexion · 21 décembre 2026

Dans l’espace photographe de l’app (versions de test), « Vendre mes photos » ouvre bcrapp.ca/photographe déjà connecté au même compte. L’app demande un code de 2 minutes à usage unique (`bcr_web_handoff_v1`, migration 50) et le place dans le fragment `#connexion=` : aucun serveur Web ne le reçoit, le site l’efface aussitôt et l’échange via la fonction Edge `bcr-handoff`, qui génère une connexion Supabase sans courriel. Aucun jeton de session dans le lien. Code expiré ou déjà utilisé : le site affiche la connexion habituelle. Sous Photos, la fiche des joueurs invite à parcourir le catalogue sur bcrapp.ca. Intègre le correctif iPhone de ChatGPT (`BCR-Photos-Web-iOS.patch`, aperçus signés) en visant bcrapp.ca. Migration 50 appliquée sur staging le 21 décembre (13/13 vérifications de `db/tests/50_web_handoff.sql`, transaction annulée) ; `bcr-handoff` déployée le même jour (version 1, verify_jwt désactivé, refus vérifiés : autre origine 403, code inconnu 400) ; le site (`src/handoff.js`) est à publier par JN. Suite iPhone 177/178 (échec antérieur `AppLanguageTests`, clés zh-Hans d’annonces et de moments forts).

## Analyste IA · analyse du match prête à vendre · 21 décembre 2026

La vidéo avec la trajectoire du volant ouvre le rapport, y compris pour un rapport rouvert (trajectoire enregistrée sur l’appareil). Le résumé ne garde que des valeurs mesurées. Le profil du match décrit le style de jeu et donne des recommandations d’entraînement de badminton. Fautes directes, ratio, vérification des fautes et textes d’incertitude retirés, remplacés par une note sur la qualité de la vidéo. Détails dans `ios/ANALYSTE.md`. Aucun changement au serveur, aux crédits ni au moteur.

## Analyste IA · vue d’ensemble · 21 décembre 2026

Les conseils varient selon le côté. « Plus » regroupe la comparaison, la longueur des échanges, la vérification des fautes et les détails. L’exemple Shi – Lin a été recalculé avec le moteur actuel. Les coins du terrain se règlent aussi en plein écran. Voir `ios/ANALYSTE.md`. Aucun changement au serveur ni aux crédits.

## Analyste IA · fins de rallye et rapports partiels · 20 décembre 2026

L’Analyste examine le premier rebond et le déplacement du défenseur. Les 200 points des trois plans fixes de réglage donnent les mêmes décisions en miroir. Sur 169 fins vérifiables, les concordances passent de 132 à 137, les erreurs de 3 à 0 et les abstentions de 34 à 32. Les gagnants restent à 187 concordances et 13 abstentions. La référence est en partie visuelle.

Sur Chou – Gemke, match distinct réservé au contrôle, les deux versions donnent 58 gagnants corrects, une erreur et 17 abstentions pour 76 points. Sur 33 fins annotées, 19 correctes, 3 erreurs et 11 abstentions. Voir `ios/ANALYSTE.md` pour le protocole et les limites. L’écran de confirmation des rapports partiels précède l’utilisation d’un essai ou d’un crédit. Aucun changement des tarifs, du serveur ou de l’exemple gratuit.

Sur simulateur iPhone 17 Pro, les 49 tests de l’Analyste passent, y compris les achats StoreKit simulés. Suite complète, 172/173. Le test antérieur `AppLanguageTests.testAllLanguagesHaveMatchingStringKeys` reste en échec. Les nouvelles clés de l’Analyste sont vérifiées dans les trois langues.

## Analyste IA · contrôle de 200 rallyes en simple · 20 décembre 2026

La préparation au service, la continuité de jeu et la perspective du dernier vol sont réévaluées sur l’appareil. Le mode de secours sur caméra basse utilise les placements répétés au premier plan. Sur les deux matchs avec score, 146 gagnants corrects sur 151, aucune attribution erronée observée et cinq abstentions. Sur 88 fins annotées, 67 correctes, une erreur et 20 abstentions. À Moncton, contrôle visuel séparé, 41 gagnants concordants et huit abstentions sur 49. Ces trois vidéos ont servi aux réglages. Voir `ios/ANALYSTE.md` pour le protocole. L’exemple gratuit reste celui de `e1bb188`.

Les 44 tests de l’Analyste passent sur le simulateur iPhone 17 Pro. Suite complète, 167/168. Échec antérieur de `AppLanguageTests.testAllLanguagesHaveMatchingStringKeys`. Aucun changement au serveur, aux achats ni aux clés de traduction.

## Mes tournois dans l’app iPhone · 20 décembre 2026

Bouton « J’y participe » sur la fiche d’un tournoi à venir ou en cours et rangée « Mes tournois » en haut de l’accueil (migration 46, comptes connectés). Aucun changement du serveur.

## Journal BCR dans l’app iPhone · 20 décembre 2026

L’app lit les cinq fonctions publiques du Journal (migration 44) : carte de l’accueil avec compte à rebours puis nouvelle édition ouverte une fois sur la couverture, écran de l’édition, archive, badges sur la fiche joueur et « Ton mois en chiffres ». L’alerte locale « Annonces et journal » annonce les parutions. Aucun changement du serveur. Voir [le parcours](ios/README.md) et [les fonctions](ios/FONCTIONS.md).

## Analyste IA · exemple de match complet · 20 décembre 2026

Le rapport gratuit affiche les 68 rallyes de Shi Yuqi – Lin Hangyang, sans correction des prédictions. Sur les points annotés, le moteur identifie à la fois le gagnant et la fin pour 24/36 sur ce match de réglage, contre 25/52 sur le nouveau test Shi Yuqi – Su Li-yang. Sur les 83 points du nouveau test, 66 gagnants corrects, une erreur, 16 abstentions et deux points supplémentaires hors rallye. Voir le protocole et les limites dans `ios/ANALYSTE.md`. Aucun changement de moteur, de crédit ou de serveur.

## Analyste IA · fins des rallyes en simple · 20 décembre 2026

Sur le même match en plan fixe, les fins classées passent de 8 à 49 sur 68. Parmi les 36 fins annotées, 24 sont correctes et 12 indéterminées. La relecture visuelle des 25 autres décisions indique 23 concordances probables, une erreur probable et un cas ambigu. Le moteur retrouve 63 gagnants corrects et laisse cinq points sans réponse. Les 68 services et les limites des segments restent identiques. Les 22 tests du suivi du volant passent. Sur 143 tests de BCR-Staging, seule la parité des traductions échoue comme avant. Voir [le protocole et les réserves](ios/ANALYSTE.md).

## Analyste IA · services et rallyes en simple · 20 décembre 2026

Le moteur recoupe la préparation des deux joueurs, le déplacement du receveur et le vol du volant. Sur la vidéo 0016 de FineBadminton-20K utilisée pour le réglage, il retrouve les 68 serveurs et 68 séquences. Les deux limites sont dans les tolérances pour 62 rallyes. Le contrôle avec le service suivant donne 61 gagnants corrects et laisse sept points sans réponse. Seules huit fins sont classées, dont une erreur probable à 7–7 dans la première manche. Voir [le protocole et les limites](ios/ANALYSTE.md).

Les 17 tests de suivi du volant passent sur iPhone 17 Pro simulé. Sur 138 tests BCR-Staging, seul le contrôle de parité des traductions échoue. Les 122 clés en écart entre français et chinois simplifié étaient déjà présentes dans le commit de départ 233dcad. Aucun changement des traductions, du serveur ou des droits d’analyse.

## Analyste IA · 20 décembre 2026

Le rapport vérifie le gagnant avec le service suivant et propose de le revoir. Les fins incertaines peuvent donner un point sans ajouter de faute ni de coup gagnant. Les 139 tests de BCR-Staging ont réussi sur iPhone 17 Pro simulé. Les deux extraits de référence ont conservé leur résultat sur Mac. Les essais de plusieurs échanges utilisent des trajectoires assemblées ou simulées. La validation sur des matchs entiers de club reste à faire. Voir [le guide](ios/ANALYSTE.md).

## Widgets et notifications iPhone · 19 décembre 2026

Les projets BCR et BCR-Staging intègrent la variante sombre fournie et deux widgets WidgetKit. Les alertes locales facultatives utilisent les classements, l’essai Analyste IA, les moments forts et les annonces de l’accueil. Les 132 tests de BCR-Staging ont réussi sur iPhone 17 Pro simulé. Écran des notifications vérifié en français en mode invité. Aucun envoi APNs, changement du serveur ou déploiement. Voir [les parcours iPhone](ios/README.md).

## Connexion et fiche joueur · 19 décembre 2026

Avant le choix du mode, l’app propose le français, l’anglais et le mandarin en chinois simplifié. La langue est modifiable dans Réglages. Les contenus du serveur en mandarin utilisent le repli anglais. Une seule entrée regroupe le changement de compte et de mode. Les favoris de tournois sont locaux et séparés par compte, avec une liste pour les invités. Les en-têtes de Matchs ouvrent les tournois par UUID. Classement affiche la division de chaque discipline. Les 125 tests de BCR-Staging ont réussi sur iPhone 17 simulé. Voir [les parcours](ios/README.md).

## Analyste IA · 19 décembre 2026

Dans Plus → Analyste IA, les invités voient l’invitation à créer un compte ou à se connecter pour profiter de la première analyse gratuite. L’exemple reste accessible. Le compte connecté conserve ses droits existants.

## Fiche joueur « À propos » · 20 décembre 2026

Migration 41 appliquée sur BCR-staging seulement : `valid_profile_patch` accepte `birth_year`, `playing_since` (entiers), `idol` (80 caractères) et `play_style` (120) ; `city` existait. 20 vérifications SQL réussies ([test](db/tests/41_profile_about.sql)), retrait dans [rollback](db/rollback/41_profile_about.down.sql). Dans l'app, le questionnaire suit l'association de la fiche (facultatif, « Plus tard ») et la section « À propos » s'affiche seulement dans l'onglet Progression, en lecture seule, et se modifie dans Plus → Réglages (demande du 21 décembre) ; les champs d'un compte mineur restent visibles du seul titulaire (règle de l'étape 5). Retirés : « N adversaires rencontrés » (H2H), « sur N joueurs classés » (image partagée), les boutons Guide de style et Statistiques d'utilisation. « de victoires » / « win rate » suit le pourcentage sur la fiche et l'image partagée. Aucun changement en production.

## Tournois · 18 décembre 2026

Sur iPhone, Tournois s’ouvre sur Tous. Huit tournois à venir étaient absents du filtre Principaux au moment de la vérification. Les liens par UUID ont ouvert les tableaux d’ABC 4 Québec et le palmarès d’ABC 1 Sherbrooke dans le navigateur. Après 14 jours révolus depuis la fin, seules les catégories avec une finale unique validée et un côté gagnant public complet figurent dans BCR. Les autres restent à consulter à la source. Voir [le parcours](ios/README.md).

Avec accord du propriétaire sur BCR-staging uniquement, pg_cron est actif et la tâche `bcr-staging-upcoming-14d` exécute `select bcr_sync.upcoming_refresh(14);` tous les jours à 10 h 40 UTC. Première exécution manuelle réussie, lot 61, trois lectures et 13 tournois du 18 décembre au 1ᵉʳ janvier inclus, dont huit à venir. La tâche ne lit pas les matchs. Pour la retirer sur staging, utiliser `select cron.unschedule('bcr-staging-upcoming-14d');`. Aucun changement en production.

## Favoris et noms Élite · 18 décembre 2026

Dans l’app iPhone, les favoris locaux sont accessibles sans recherche dans Joueurs. Le palier 6 actuel d’une discipline suffit pour l’effet cristal bleu argenté sur les lettres seules. La fiche affiche uniquement le pourcentage pour le bilan annuel. Les raccourcis en double et la mention « Source lue » ont été retirés. La gestion du compte et l’effacement local avec confirmation se trouvent dans Réglages. Voir [les parcours](ios/README.md).

## Lancement depuis Xcode · 18 décembre 2026

Les projets BCR et BCR-Staging partagent le même dossier iOS et les réglages de lancement [documentés ici](ios/README.md). Sur le Mac de développement, les anciens projets BCR-frontend et l’export du 14 décembre ciblent les mêmes sources par chemins relatifs. Leurs fichiers de configuration sont locaux et sauvegardés dans le dossier voisin BCR-Sauvegarde-Xcode-20261218. Les quatre compilations iPhone ont inclus les 56 mêmes fichiers Swift. Les applications issues de BCR-frontend et BCR-Staging ont été installées et lancées à tour de rôle sur iPhone 15 Plus, version 2.0, build 121803. La configuration Release du projet BCR conserve son identifiant de distribution.

## Modification et suppression · 18 décembre 2026

BCR-staging et prévisualisation iPhone. Dans Moments forts → Gérer, la modification du type et de la légende est visible sans compte. La suppression confirmée retire le moment fort et les fichiers privés. Essai automatisé réussi sur iPhone 15 Plus, y compris le refus d’une modification périmée et la vérification côté invité. 107 tests réussis sur simulateur.

## Publication publique · 18 décembre 2026

Sur BCR-staging, ajouter un moment fort le garde privé. Après prévisualisation, toucher « Publier sur l’accueil » puis « Je confirme et je publie » après vérification des droits. Toute personne, même sans compte, peut alors le voir. Gérer → Suspendre bloque les nouveaux liens. Les liens déjà émis restent valides jusqu’à 60 secondes. Test iPhone 15 Plus réussi avec vidéo BCR de six secondes, accès anonyme au fil, au MP4 et à la miniature puis suspension. 107 tests simulateur réussis.

## Médias sur BCR-staging · 2026-12-18

La migration des photos et la fonction Edge `bcr-media` v2 sont actives en préproduction. Sur iPhone 15 Plus avec la session administrateur, les tests automatisés ont enregistré puis relu une photo de brouillon et vérifié un moment fort de six secondes, sa miniature et le refus de lecture publique. Les médias et entrées d’essai ont été supprimés. Le sélecteur Photos n’a pas été manipulé sur l’appareil. La version de développement sans tests a été installée sur la copie de prévisualisation. 107 tests réussis sur simulateur. Voir [les parcours](ios/README.md). Aucun changement en production.

## Fiche et publications · 2026-12-17

Copie iPhone sur dev/frontend. La fiche associée s’ouvre par le logo, le menu ☰ donne accès à l’administration. Aide de la cote, cadrage, recherche des liens, photo des annonces et gestion des moments forts. Voir [les parcours](ios/README.md). 106 tests réussis sur iPhone 17 simulé. Dans le dossier voisin BCR-home-media, la migration de couverture et son retrait sont testés sur PostgreSQL en mémoire, et neuf tests d’import vidéo ont réussi avec les appels serveur simulés, dont la lecture locale de deux MP4 par ffprobe. Aucun déploiement ou changement de base distante. La publication des médias nécessite l’intégration du complément serveur et, pour les vidéos, le consentement à l’image.

## App Store · préparation de la revue · 2026-12-22

Suppression du compte dans Réglages (`bcr_account_delete_v1`, en production depuis le 2026-12-22). En production : lignes « Bientôt », mention « Préproduction » et tarifs Analyste indisponibles masqués, lien de confidentialité dans Réglages dès que `BCR_PRIVACY_URL` est réglé. Build 20261222. Pas encore compilé. Voir [ios/README.md](ios/README.md).

## App Store · environnements staging / production · 2026-12-21

Plus aucune adresse ni clé Supabase dans le code Swift. Debug et BCR-Staging lisent `ios/BCR-Staging.xcconfig` (BCR-staging), la Release du projet BCR lit `ios/BCR-Production.xcconfig` (production `lzqcugneykyvfzttbjdm`, clé publiable fournie par le backend). Une phase de build bloque une archive sans clé, pointée vers le staging ou sans réglages de production. Aperçus photo signés par `bcr_media_url_v1` (service média, sinon `bcr-web`, déployée sur staging et en production), plus de route `/preview`. `BCR_MEDIA_URL` de production pointe vers le service Cloud Run `bcr-media-prod` (2026-12-21). Reste à remplir : `BCR_PRIVACY_URL`. Manifeste de confidentialité et déclaration de chiffrement ajoutés. Démo Analyste toujours exclue de Release. Tests à lancer sur Mac (aucun Xcode dans l’environnement de travail). Voir [ios/README.md](ios/README.md#environnements--21-décembre-2026).

## BCR 2.0 · 2026-12-17

La mise à jour reprend la fiche Apple 6758222166, l’identifiant `com.badmintoncanada.bcr`, la version 2.0 et, depuis le 2026-12-21, le build 20261221 (`ios/BCR-Production.xcconfig`). Les cibles iOS 17 conservent le projet de préproduction. [Réglages et validation](ios/README.md). La version 1.0 reste distribuée tant que la mise à jour n’est pas publiée.

## Abonnements Analyste IA · 2026-12-18

Trois tarifs en CAD dans l’iPhone et le service voisin BCR-analyst-service. Achat unitaire 9,99 $, cinq analyses par période mensuelle 10,99 $, Coachs / Parents illimité 29,99 $ par mois pour tous. Voir [le guide](ios/ANALYSTE.md). 107 tests iOS et 11 tests du service réussis localement. StoreKit Test a validé les trois produits du catalogue local, un renouvellement et une expiration sur simulateur. Dans App Store Connect, BCR 2.0 et les trois produits sont en préparation. Prix en CAD vérifiés, Canada seul, trois localisations par produit et pour le groupe. Aucun envoi en validation ni déploiement de facturation. Le prototype frontend reste séparé de la page de facturation. Configurer les URL HTTPS, les notifications et les essais Apple Sandbox et Stripe Test avant toute vente.

## Administration retirée de l'app · 2026-12-20 (Montréal)

L'app iPhone n'a plus d'écran d'administration : plus de groupe Administration dans Ma fiche, plus de tuile dans Plus, plus d'écran Annonces de l'accueil. Un compte admin se connecte comme athlète. L'accueil lit toujours les annonces publiées. La publication passera par le site d'administration séparé. Compilation sans avertissement, 120 tests réussis.

## Analyste IA intégré localement · 2026-12-17 (Montréal)

L’application iPhone dans `BCR-frontend` et la copie de travail `BCR` intègrent les quatre commits de `248dae5` à `eee8dff`, dont le moteur automatique `7313b80` et la relecture plein écran. Ne pas réappliquer les correctifs Analyste ou Relecture à ces copies. Les réglages Xcode locaux restent séparés. Aucun envoi distant, changement de base de données ou paiement activé lors de l’intégration.

Les 96 tests iOS ont réussi depuis la copie principale sur iPhone 17 simulé. Parcours de contrôle dans **Plus → Analyste IA → Voir un exemple**. Pour une vidéo personnelle, se connecter puis sélectionner le fichier dans Photos. Voir [le guide](ios/ANALYSTE.md) pour les limites et les essais. L’offre commerciale reste à définir séparément.

## Analyste IA · détection automatique · 2026-12-17 (Montréal)

Évolution limitée à la copie isolée. L’écran vérifie le cadre suggéré et le côté. Le téléphone suit le volant et les joueurs, estime les coups, gagnants, sorties et fautes au filet puis affiche le fil des échanges et la trajectoire. Les issues douteuses restent indécises. Aucun changement de rôle, de score, d’essai ou de paiement. Les modèles, limites et essais sont détaillés dans [le guide](ios/ANALYSTE.md). L’évaluation sur matchs entiers de club reste à faire avant la vente.

## Compte et accès Analyste IA · 2026-12-16 (Montréal)

BCR-staging uniquement. `bcr_claim_abc_order_v1` corrige la comparaison ABC « Nom, Prénom » sans assouplir le contrôle du numéro, des candidats ou des liens. Rôle admin accordé au deuxième compte confirmé avec l’accord du propriétaire, compte initial conservé. La fiche demandée est associée au niveau `linked`. `bcr_analyst_access_v1` centralise l’essai unique et l’exemption du seul compte désigné. Tests SQL d’accès sur données fictives annulés après succès. Les fichiers SQL et de retrait sont dans le dossier voisin BCR-account-fix. Aucun changement en production. Voir [le guide](ios/ANALYSTE.md).

## Tournois · Les deux prochaines semaines · 2026-12-16

Demande du propriétaire : « dans tournoi mets les tournois 2 semaines dans le futur ».

- Constat : le staging n'avait aucun tournoi après le 13 décembre (la reprise de l'historique lisait le calendrier jusqu'au jour de la reprise). L'app savait déjà afficher « À venir » ; il manquait les données.
- Backend : migration 26 (`db/backend/26_upcoming_events.sql`), installée sur le staging le 2026-12-16. `bcr_sync.upcoming_refresh(p_days)` lit la recherche de tournamentsoftware d'aujourd'hui à aujourd'hui + 14 jours (plages de 7 jours, une seconde de pause, arrêt sur toute réponse autre que 200), dans un lot « ts » publié seulement s'il est complet. Aucun match lu. `bcr_find_events_v3` remplacée (même signature, même ordre) : rien qui commence plus de 14 jours après aujourd'hui (Montréal) ; champ `horizon_days`.
- Staging rempli le 2026-12-16 : 13 tournois du 16 au 30 décembre, dont ABC 4 - Québec SJE (18 décembre) en tête des Principaux. Ils apparaissent en haut de chaque liste (les plus récents d'abord), avec « À venir » ou « En cours ».
- Suite `db/tests/26_upcoming_events.sql` réussie sur le staging (sans réseau, tout annulé). Retrait : `db/rollback/26_upcoming_events.down.sql`.
- Reste à faire : relancer `select bcr_sync.upcoming_refresh();` chaque jour. Le staging n'a pas pg_cron ; la planification (par exemple 10 h 40 UTC, après les collecteurs) attend l'accord du propriétaire.

## iPhone · Photo de profil des athlètes · 2026-12-16

Demande du propriétaire : chaque athlète peut mettre une photo de profil, visible par tous. Choix du propriétaire (carte de décision) : envoi direct depuis l'iPhone, sans attendre l'hébergement du service photo.

- Sur sa propre fiche (compte athlète associé), toucher l'avatar ouvre un menu : « Choisir une photo » (photothèque, sans autorisation à donner) ou « Retirer la photo ». L'iPhone recadre au centre en 512×512, compresse en JPEG sous 1 Mo, dépose dans Supabase Storage puis publie.
- La photo remplace la silhouette partout : en-tête de la fiche, classements et podium, classement national quand la fiche est reliée, recherche, fiche de match, onglet H2H et face-à-face, Ma fiche, « Joueurs de ton niveau ». Les liens sont lus par lots de 100 et gardés en mémoire.
- Backend : migration 24 (`db/backend/24_avatars.sql`). Compartiment public `bcr-avatars` (JPEG, 1 Mio au plus), un seul chemin permis `<id_bcr>/avatar.jpg`, écriture réservée au titulaire athlète de la fiche (politiques Storage), `bcr_set_avatar_v1` pour publier ou retirer, `bcr_avatars_v1` pour tous, invités compris ; une fiche masquée de l'annuaire n'a plus de photo servie. Installée sur staging le 2026-12-16, suite `db/tests/24_avatars.sql` réussie. Les photos de photographes gardent leur circuit privé (étapes 3 et 7).
- Reste à faire avant ouverture : modération (retrait d'une photo par l'administrateur), essai d'un vrai dépôt avec un compte athlète associé (aucune fiche associée sur le staging aujourd'hui).

## iPhone · Fiche (photos d'abord, partage), recherche mise en avant, tournois par circuit · 2026-12-16

Demande du propriétaire.

- Fiche joueur : l'onglet Photos est tout à gauche de la barre d'onglets et s'ouvre par défaut. Bouton de partage en haut à droite, sur la ligne de la flèche de retour (choix confirmé par JN) : il lit `bcr_profile_card_v1` (étape 15), dessine une image story 1080 × 1920 (logo, nom, lieu, trois cotes avec « Provisoire », rang BCR au Canada, bilan sur 12 mois) et ouvre la feuille de partage d'iOS (Instagram, Messages, Enregistrer l'image). Pas d'envoi direct vers Instagram Stories : il faudrait un identifiant d'app Facebook.
- Recherche de joueurs : à recherche égale, les mieux cotés et les plus actifs passent en premier. Un nom identique à la recherche reste en tête. Chaque ligne montre la meilleure cote et le nombre de tournois des 12 derniers mois.
- Tournois : deux listes, « Principaux » (circuit ABC de Badminton Québec, RSEQ universitaire, tournois de Badminton Canada, Canadian International Challenge, nationaux CCAA) et « Autres » (tout le reste, dont RSEQ collégial et scolaire, séries provinciales, circuit junior québécois, internationaux à l'étranger). Étiquette du circuit sur chaque carte. Staging : 42 tournois principaux sur 848 (13 ABC, 1 RSEQ universitaire, 28 canadiens).
- Backend : migration 25 (`db/backend/25_search_circuits.sql`, numérotée 25 car la photo de profil a pris le 24), installée sur le staging le 2026-12-16. `bcr_find_profiles_v1` remplacée (même signature, champs `best_rating`, `best_pool`, `tournaments` ajoutés) ; indice = meilleure cote prudente (cote − incertitude) + 10 points par tournoi des 365 derniers jours, plafonné à 10. `bcr_app.event_circuit` et `bcr_find_events_v3` (`p_scope` main, other ou all ; ordre de v2). Dépend de la migration 23 des favoris (PR 13). Suites `db/tests/25_search_circuits.sql` et `recherche.sql` réussies, retrait `db/rollback/25_search_circuits.down.sql` vérifié en transaction annulée. Temps mesurés : recherche « ma » 41 ms, « jean » 51 ms, tournois 21 ms.

## iPhone · Face-à-face (H2H) et manches gagnées en rouge · 2026-12-16

Demande du propriétaire (captures de référence à l'appui).

- Fiche joueur : cinquième onglet « H2H », la liste de tous les adversaires rencontrés **en simple seulement** (décision du propriétaire, 2026-12-16), du plus fréquent au moins fréquent, avec le bilan « victoires – défaites ». Toucher un adversaire ouvre l'écran Face-à-face : les deux joueurs, leurs victoires l'un contre l'autre, leur cote BCR de simple (les « points » de la référence), puis « Carrière en simple » réduite au taux de victoire de chacun, et tous leurs matchs, du plus récent au plus ancien.
- Partout où un score de match est affiché (matchs de la fiche, fiche de match, face-à-face), les chiffres des manches gagnées sont en rouge. Sur une ligne du point de vue d'un joueur (« 21-15 · 18-21 »), seuls ses points des manches qu'il a gagnées sont rouges. Sur la fiche de match, le côté gagnant perd son fond dégradé rouge (le rouge y serait illisible) au profit d'un liseré et d'une étiquette « Gagnant » rouges.
- Backend : migration 23, `bcr_head_to_head_v1`, lecture seule ouverte aux invités comme les matchs eux-mêmes (rien de plus que ce que `bcr_matches_v1` et `bcr_match_v1` publient déjà, regroupé). Installée sur le staging le 2026-12-16, suite `db/tests/23_head_to_head.sql` réussie. Une fiche masquée n'apparaît jamais comme adversaire et reste « masquée » dans les matchs.

## iPhone · Accueil de connexion et modes · 2026-12-16

- Avant l'app, un accueil propose quatre modes (demande du propriétaire) : Joueur, Coach / Parent, Photographe et Invité. Le choix est gardé sur l'appareil ; un invité peut revenir à l'accueil depuis Ma fiche (« Créer un compte ou me connecter ») ; pas de bouton « Chercher ma fiche » (le joueur l'associe à l'inscription), un compte depuis Ma fiche › « Changer de mode ».
- Inscription dans l'ordre du backend (étape 2) : âge (14 ans ou plus), province et « J'ai compris » d'abord, puis courriel et mot de passe (8 caractères ou plus), courriel de confirmation de Supabase, connexion. À la première connexion : `bcr_onboard_v1` avec le rôle du mode (`athlete`, `parent` ou `coach` ; aucun pour un photographe), puis l'étape du mode.
- Joueur : association de la fiche par nom complet et numéro de membre Badminton Canada (`bcr_claim_profile_v1`, format vérifié comme le serveur), ou « Plus tard ». Ma fiche montre alors « Voir ma fiche ». Coach / Parent : favoris (étoile sur la fiche d'un joueur, liste dans Ma fiche), gardés sur l'appareil faute de fonction backend. Photographe : contrat (`bcr_contract_v1`, encore « non publié » sur le staging) ; l'espace photographe n'apparaît que dans ce mode.
- Connexion réelle sur le staging autorisée par le propriétaire le 2026-12-16 (carte de décision). Appels REST `/auth/v1` sans SDK, jetons dans le trousseau de l'appareil, renouvelés une minute avant l'expiration, joints à chaque appel ; « Me déconnecter » ferme la session. Mot de passe oublié : branché le 2026-12-21, voir plus haut. Google et Apple restent désactivés.
- Sur le staging, l'adresse de retour de Supabase est encore `http://localhost:3000` : le lien de confirmation confirme bien l'adresse, mais la page qui s'ouvre ensuite ne charge pas. Revenir dans l'app et toucher « J'ai confirmé, me connecter ».

## iPhone · Les deux classements affichés · 2026-12-15

Demande du propriétaire : afficher dès maintenant les deux classements. Contrats de la PR backend 3 (étape 11), déjà installés sur le staging.

- Choix du classement par le titre : « CLASSEMENTS ⌄ » ouvre un menu Cote BCR / Badminton Canada (demande du propriétaire, capture à l'appui) ; sous le titre, la source et sa date (mise à jour de la cote ou semaine publiée). Dans ce menu et dans la note de source, la Cote BCR est désignée par le mini logo BCR (feuille rouge sur fond blanc), plus par le symbole f(x). Le filtre de portée est une seule pastille « Canada ⌄ » qui ouvre la liste des provinces (noms complets, ordre alphabétique) ; elle devient rouge quand une province est choisie.
- Cote BCR (`bcr_rankings_v1`) : Général hommes (`OM`) et Général femmes (`OW`), moyenne des cotes classées, puis SH SD DH DD DX. Général hommes par défaut. Provinces et catégories d'âge par `bcr_ranking_filters_v1`.
- Badminton Canada (`bcr_national_rankings_v1`) : cinq listes, filtre par province (le rang reste national), rang et variation publiés, joueur ou paire relié à sa fiche BCR seulement quand le lien est sûr, points, nombre de tournois, « Source : Badminton Canada, semaine … ». Sans édition publiée (aucune collecte encore) : « Classement national à venir ».
- Fiche joueur : rang au Général et rang national (`national` de `bcr_ranking_position_v1`).
- Sur le staging, les deux classements sont vides au 2026-12-15 : aucune cote calculée, aucune collecte nationale.

## iPhone · Diffusion en direct · 2026-12-15

Demande du propriétaire : dans Tournois, le direct vidéo d'un tournoi doit dominer sa fiche ; sur l'accueil, une petite notification en haut permet de rejoindre le direct comme spectateur.

- Fiche du tournoi : image du direct pleine largeur en tête (16:9, lecture muette), étiquette « En direct » et terrain, choix du terrain s'il y a plusieurs directs, bouton « Rejoindre en spectateur ». Un toucher ouvre le plein écran avec le son (image entière, son même en mode silencieux, changement de terrain, couper le son).
- Accueil : notification compacte en verre dépoli en haut de l'écran (« En direct », tournoi, terrain, « Regarder »), masquable. Tournois : section « En direct » au-dessus du calendrier et étiquette sur la carte.
- Aucune fonction du backend ne sert encore de direct et le fournisseur vidéo n'est pas choisi : `LiveDirectory` renvoie une liste vide, donc rien n'apparaît. Jamais « En direct » sans diffusion réelle.
- Vérification : mode démo réservé aux compilations Debug, `-BCRLiveDemo 1` (notification), `detail` (fiche du tournoi), `spectator` (plein écran), avec le flux de test public d'Apple et un tournoi marqué « démo ».

## iPhone · Chaque fonction du backend reliée à l'app · 2026-12-15

Demande du propriétaire : chaque fonction du backend doit avoir une représentation visible dans l'app ; celles qui ne sont pas prêtes s'affichent « Bientôt ». Tableau complet : [ios/FONCTIONS.md](ios/FONCTIONS.md).

- Classements branchés sur l'étape 11 (PR backend 3, installée sur le staging) : `bcr_rankings_v1` (podium, rangs, variation depuis la semaine précédente, pagination par instantané, `conflict` recharge la première page) et `bcr_ranking_filters_v1` (Canada, provinces, catégories d'âge, seulement les listes non vides). Pas de liste « Général » ni de lecture Badminton Canada côté backend : ces deux choix restent « Bientôt ».
- Fiche joueur : place au classement (`bcr_ranking_position_v1`, avec la raison d'une absence : provisoire, inactif, sexe à vérifier…), nombre de photos publiées (`bcr_player_media_v1`, images à venir avec le service photo), entrée « Associer cette fiche ».
- Ma fiche : étiquette « Invité » lue par `bcr_me_v1`, puis 11 entrées « Bientôt » pour les fonctions du compte. Match : « Signaler une erreur ». Plus : espace photographe avec 6 entrées « Bientôt ».
- Réglages : statistiques d'utilisation (`bcr_track_event_v1`), désactivées par défaut. Après accord, identifiant aléatoire local gardé 90 jours, effacé au retrait ; signaux ouverture, classements, tournois, fiche, match, recherche (jamais les termes), une fois par lancement.
- Les fonctions d'administration (17) restent hors de l'app publique ; les 7 fonctions internes n'ont pas d'écran.

## iPhone · Retours visuels du propriétaire · 2026-12-15

- Bouton central « Ma fiche » : fond blanc et feuille BCR rouge.
- Accueil : le mot « BCR » seul en haut à gauche, sans logo.
- Plus de surtitre rouge au-dessus des titres d'écran.
- Moments forts façon Reels : un toucher sur une carte ouvre un lecteur plein écran ; on glisse vers le haut pour le suivant, vers le bas pour le précédent, un toucher met en pause. Seuls l'écran visible et ses voisins sont créés. Aucune vidéo n'existe encore : chaque écran affiche « Moment fort à venir ». La lecture vidéo (AVPlayer en boucle, plein cadre, sans commandes) est prête pour quand le backend servira les extraits.
- 232 clés FR et EN identiques.

## iPhone · Design v2 · 2026-12-15

Demande du propriétaire : garder l'esprit, mais se différencier de l'inspiration et améliorer le design. Ajouter les moments forts (reels tirés des lives) à l'accueil et deux classements seulement : la cote BCR et le classement de Badminton Canada.

- Identité propre : grands titres condensés, très gras et italiques, alignés à gauche sous un surtitre rouge. Dégradé érable vers noir au lieu d'aplats rouges. Motif de terrain vu de dessus au lieu des lettres géantes. Coins continus.
- Barre du bas flottante en verre dépoli, point rouge sous l'entrée active, bouton central carré arrondi en dégradé avec la feuille BCR.
- Accueil : cartes « à la une » arrondies avec indicateur en points, section « Moments forts » en cartes verticales 9:16 marquée « Bientôt » (aucune vidéo inventée), tournois en bloc calendrier, accès aux joueurs.
- Classements : sélecteur Cote BCR / Badminton Canada, pastilles de disciplines (Général seulement pour la cote BCR), note sur la source, état vide par source. Podium et lignes prêts pour l'étape 11.
- Plus : carte du mode invité et grille de tuiles. Ma fiche et fiche joueur en cartes héros arrondies.
- 160 clés FR et EN identiques.

## iPhone · Navigation et écrans publics · 2026-12-15

Branche `claude/project-thread-rr72hs`, à fusionner dans `dev/frontend` après validation du propriétaire. Direction visuelle demandée le 2026-12-15 : très inspirée des captures fournies (structure et ambiance), simple et professionnelle, identité BCR, aucune photo.

- L'app s'ouvre sur `RootView` : thème sombre forcé, barre du bas à cinq entrées (Accueil, Classements, **Ma fiche** au centre en disque rouge avec la feuille BCR, Tournois, Plus). Une pile de navigation par onglet, conservée au changement d'onglet. Le guide de l'étape 1 reste accessible dans Plus › Réglages.
- Écrans : accueil en carrousel rouge (messages BCR, aucune actualité inventée) et tournois récents ; tournois avec recherche, journées, état de la collecte et rencontres ; fiche de match ; recherche de joueurs ; fiche joueur avec trois cotes BCR v2 (provisoire sous 15 matchs, jamais 1500 par défaut) et chronologie ; « Ma fiche » invité ; menu Plus ; réglages.
- Lecture réelle du staging `tfhofsevbgrdeypryuqk` par `URLSession`, clé **publiable** seulement, aucune session : `bcr_find_events_v1`, `bcr_event_status_v1`, `bcr_event_day_v1`, `bcr_match_v1`, `bcr_find_profiles_v1`, `bcr_profile_v1`, `bcr_profile_timeline_v1`. Réponses `ok:false` affichées avec le message FR/EN du serveur. Le staging est vide au 2026-12-15 : les écrans affichent leurs états vides.
- Non affiché faute de backend ou d'intégration : classements (étape 11), photos (service média non déployé), connexion et association de fiche (prochaine étape frontend). Aucun statut « en direct ».
- Avatars et visuels génériques (silhouette, feuille BCR, lignes de terrain), décision du propriétaire du 2026-12-15. `BCRMark.png` reprend la feuille blanche du filigrane backend.
- Vérifié sur le Mac du propriétaire, clone temporaire : `xcodebuild` pour simulateur réussi sans erreur ni avertissement Swift (mode Swift 6), lancement sur simulateur iPhone 17 sans plantage, accueil conforme. Les 149 clés FR et EN correspondent. Restent à vérifier à la main : navigation complète, VoiceOver, texte agrandi, et des données réelles une fois le staging alimenté.

## iPhone · Étape 1/18 · 2026-12-14

Sur `dev/frontend`, ouvrir [le guide SwiftUI](ios/README.md). La prochaine étape attend la validation du propriétaire. Le prototype web reste indépendant. Aucun appel réseau, aucune modification du backend. Les contrats de préproduction figurent sur `dev/backend`, dont l’étape 4 a avancé au commit `ebbf969`.

- Guide local avec logo, palette, typographie, boutons, cartes, champ, badges, sélection de sections et états de contenu. Le logo destiné au dépôt conserve les pixels fournis sans les métadonnées d’auteur.
- Xcode 27.2 a compilé la cible iPhone pour le simulateur iOS 26.2. Logo et traductions inclus dans le paquet. Les deux ressources ont les mêmes 41 clés. Rendu hors écran de la page Identité vérifié via SwiftUI sur Mac Catalyst en français, anglais, modes clair et sombre et avec texte agrandi.
- Le simulateur a bloqué à l’installation et a été arrêté. Lancement et interactions sur iPhone, clavier, VoiceOver et taille de texte sur appareil restent à vérifier. Le rendu statique ne reproduit pas certains contrôles UIKit. Voir le parcours manuel dans le guide.

## Historique du backend avant la séparation des branches

No product development during this handoff. The historical linking migration committed in Supabase. The default combined player query timed out. Do not repeat the import.

## Production check at 17:46 UTC

Supabase BCR, project `lzqcugneykyvfzttbjdm`. Read-only counts change with ingestion.

| Object | Observed |
| --- | ---: |
| Current calendar / ABC rows | 182 / 886 |
| Registered / rolling active profiles | 3,626 / 3,626 |
| Participations including both sources | 29,650 |
| Observation versions / accepted incoming results | 3,653 / 1,629 |

All five cron jobs enabled and last executions reported succeeded. This does not imply all pages parsed. Check journees.etat, runs.state, observations and reception. Profiles can include unresolved duplicates across tournaments.

## Verified milestones

- Feed replays returned unchanged. Truncated ABC test preserved last valid data. Initial search with accents and inverted terms worked. Local Safari console tested for read-only browsing, filters, pagination, refresh and profile details. Its initial 757 ABC numbers and 181 tournaments are older counts.
- Offline collection had 8,367 ABC rows across 11 discontinuous editions, 2,005 national entries in five disciplines for week 50 of 2026, 3,375 contributions, 514 draws and 9,884 match/schedule records across 35 tournaments. This full dataset is not in Supabase.
- Activity seed covered 8,549 matches across 34 tournaments, including 15 scored retirements and 81 single-game records for activity only. 25,148 slots, 178 unresolved, 24,970 imported, 2,740 IDs. ID/name/count digest matched. Repeated run preserved IDs. Expiry test passed. One corrupted UTF-8 label corrected during seed import.
- September 12 Sherbrooke replay stayed at 445 observations. December 13 junior test found 154 records, 11 immediately accepted. First reconciliation added 105 profiles and 91 matches across events. Replay added zero. Missing numbers and conflicting identities remain possible.
- Private scores_lot1 holds 8,453 rows. Ordered player arrays agreed with participations for 8,280 eligible matches. 172 unresolved and one 31–30 game held aside. First slow transaction cancelled. Revised views committed after a transaction-local check with enable_nestloop off and a 12-second limit asserted 8,280 historical matches. Default-plan read-only aggregation with an 8-second limit returned an upstream timeout on Dec 14. Final combined totals and latency unverified.

## Not shipped

No complete historical coverage, national weekly refresh, real-time scoring, bracket graph, reliable delay estimates, notifications, accounts, private injury log, v2 statistics or Elo. Scheduled results are shared polling. The admin console does not expose the full active-player registry.

## Resume check • 2026-12-14

- Verified the target GitHub branch at `3b29204`. The attached chat workspace is empty; the sibling `bcr-console` directory is an empty Git scaffold on `main` with no remote. The Git CLI is blocked by the host's Xcode license prompt.
- Production Supabase MCP project `lzqcugneykyvfzttbjdm` was verified read-only: `transaction_read_only=on`, role `supabase_read_only_user`. No production writes were made.
- User reports staging MCP project `tfhofsevbgrdeypryuqk` configured, but no staging MCP tools are available in this session, so its project scope and write permissions could not be verified. No staging SQL, job changes or schema restore were run. Resume after staging tools become available; first disable cron jobs and external synchronization there.

## Frontend foundation • 2026-12-14

- Initialized frontend/ with React 19, TypeScript and Vite 8. Added a responsive application shell, CSS design tokens, reusable Panel and StatusBadge primitives, API contract types and a read-only GET client for existing legacy endpoints.
- The preview defaults to local mock metadata and clearly states that no live rankings, player records or tournament status are shown. No backend or database files were changed.
- npm install completed. oxlint and the TypeScript/Vite production build passed. The Vite development server started at http://127.0.0.1:5173; the page and transformed React module responded successfully over localhost.

## Analyste IA · vidéo sur iPhone · 2026-12-16 (Montréal)

Copie de travail isolée basée sur 28b963f. Plus → Analyste IA, analyse de vidéos choisies dans Photos, exemple en invité, estimations de déplacement, carte, comparaison et annotations privées. Voir [le guide](ios/ANALYSTE.md). Essai par compte sur staging. Module d’achat préparé, prix et vente désactivés. Aucune publication de cette copie.

Vérification sur iPhone 17 simulé, 85 tests réussis. Deux contrôles temporaires supplémentaires réussis, captures d’écran et analyse de 14,2 s de simple. Le modèle de pose manque dans le simulateur iOS 26.2. MobileNetV2 + SSDLite a suivi 14,0 s du côté proche et 12,4 s du côté éloigné. Essai Vision sur deux extraits de simple sur Mac. Les durées de suivi ne valident pas la précision des distances. Le service séparé a réussi ses six tests locaux.

## Relecture vidéo · 2026-12-17

Dans le rapport Analyste IA, la vidéo garde sa position en passant du mode intégré au plein écran. Les statistiques défilent sous la vidéo en portrait. Les détails figurent dans [le guide](ios/ANALYSTE.md). Aucun changement du compte ni de la facturation.

## Photos de tournoi · 20 décembre 2026

Galerie SwiftUI paginée, aperçu agrandi et passage au site en Debug. Le dossier voisin BCR-photo-service contient le studio web, la galerie invitée, le paiement Connect et une démo locale. 134 tests iPhone et 13 tests du service réussis. Compilation iPhone Release sans signature réussie. Essais Chrome avec données fictives et Stripe simulé. Aucun déploiement. Préproduction vérifiée en lecture seule, contrat absent, dix photos par photographe. Voir le guide iPhone.

## Photos d'annonces • 2026-12-26

Première des quatre corrections de performance demandées par JN. Le carrousel de l'accueil retéléchargeait la photo (environ 160 Ko) à chaque tour. `AnnouncementPhotoStore` la garde en mémoire jusqu'à la fermeture de l'app ; une photo remplacée porte un nouvel identifiant, donc rien à invalider. 229 tests réussis sur simulateur iOS 26.2. Non vérifié : appels réseau réels sur un iPhone. Absent de la build 20261227 (2.0.1).
