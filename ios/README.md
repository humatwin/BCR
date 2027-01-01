## BCR 2.0 pour iPhone

### Icône sombre, widgets et notifications

- Sur l’écran d’accueil d’iOS, choisir l’apparence sombre des icônes pour voir la feuille blanche sur fond bordeaux. L’icône claire reste inchangée.
- En mode Joueur, se connecter avec une fiche associée, puis ajouter **Mon classement BCR** ou **Mes points au Canada** depuis la galerie des widgets. Le petit format présente la discipline prioritaire pour BCR ou le meilleur rang national. Le format moyen présente jusqu’à trois lignes. Toucher un widget ouvre Ma fiche. L’extension lit uniquement le dernier résumé local. Sans connexion, les chiffres sont effacés au départ du compte. Sans rang publié, une cote disponible reste visible.
- Dans **Plus → Réglages → Notifications**, activer les thèmes souhaités. L’autorisation iOS est demandée au premier choix. Les alertes de progression comparent le même classement et la même zone. Le suivi du numéro un porte sur le classement BCR canadien toutes catégories de la discipline choisie. Les annonces et le journal utilisent les publications de l’accueil. Un toucher ouvre le contenu s’il est encore disponible.
- L’essai gratuit fait l’objet d’un rappel unique le lendemain à 18 h 30, heure de Montréal, après confirmation des droits. La consommation de l’essai sur cet appareil annule le rappel. Un changement sur un autre appareil nécessite une nouvelle lecture.
- Les alertes sont locales. Les changements sont relevés à l’ouverture, au rafraîchissement de l’accueil et lorsque iOS accorde du temps en arrière-plan. Le premier relevé initialise chaque thème sans annoncer les éléments existants. Entre 22 h et 8 h, heure de Montréal, l’envoi attend le matin. Aucune garantie d’immédiateté ni d’exhaustivité entre deux relevés. Le service APNs n’est pas activé par ces réglages.
- Sur appareil, vérifier la signature App Groups des deux cibles. Le groupe est `group.ca.bcrapp.designpreview` pour Staging et Debug, `group.com.badmintoncanada.bcr` pour BCR Release. L’extension ajoute `.widgets` à l’identifiant de l’app. Le lancement Debug `-BCRTab alerts` ouvre les préférences pour inspection.

### Vérifier Analyste IA en invité

Dans Plus → Analyste IA, vérifier que la première analyse gratuite est annoncée et que « Voir un exemple » ouvre le rapport sans proposer l’importation de vidéo. Revenir et toucher « Créer un compte ou me connecter » pour retrouver l’accueil de connexion. Une fois connecté, vérifier les droits du compte dans Analyste IA.

### Lancer sur iPhone

Ouvrir [BCR-Staging.xcodeproj](BCR-Staging.xcodeproj), choisir le schéma **BCR-Staging**, sélectionner l’iPhone physique et lancer avec **⌘R**. Le schéma **BCR** du [projet principal](BCR.xcodeproj) utilise les mêmes réglages en Debug. Les deux compilent les sources enregistrées dans `ios/BCR` et utilisent les tests dans `ios/BCRTests`. Pour incorporer des modifications distantes, les intégrer d’abord à cette copie de travail.

Le fichier [BCR-Staging.xcconfig](BCR-Staging.xcconfig) fixe le nom « BCR Staging », l’identifiant `ca.bcrapp.designpreview` et la version de préproduction. Le fichier facultatif `ios/BCR-Signing.local.xcconfig`, ignoré par Git, peut fournir `DEVELOPMENT_TEAM` sur chaque Mac. Le bouton Exécuter reconstruit les fichiers modifiés. La commande Exécuter sans compiler réutilise le binaire précédent.

### Environnements · 21 décembre 2026

Aucune adresse ni clé n’est écrite dans le code Swift. `BCRConfig` lit `BCREnvironment`, `BCRSupabaseURL` et `BCRSupabaseKey` dans Info.plist, remplis par les réglages de build :

| Compilation | Fichier | Backend |
| --- | --- | --- |
| BCR-Staging (Debug et Release), BCR en Debug | [BCR-Staging.xcconfig](BCR-Staging.xcconfig) | BCR-staging `tfhofsevbgrdeypryuqk` |
| BCR en Release (archive App Store) | [BCR-Production.xcconfig](BCR-Production.xcconfig) | production `lzqcugneykyvfzttbjdm` |

Dans un `.xcconfig`, `//` ouvre un commentaire : écrire les adresses `https:/$()/hôte`. La phase « Vérifier les réglages BCR » de la cible BCR arrête la compilation si l’environnement, l’adresse Supabase ou la clé publiable manque, si la production pointe vers BCR-staging, ou si l’identifiant App Store est compilé en Release avec les réglages de préproduction. Elle avertit si `BCR_MEDIA_URL` ou `BCR_PRIVACY_URL` est vide en production.

- Moments forts gardés sur l’iPhone : `HighlightStore` (Data) enregistre l’extrait et l’affiche par `clip_id` dans Caches/Highlights. Un extrait publié ne change jamais de contenu ; une nouvelle vidéo reçoit un nouvel identifiant.
- Moments forts : `BCR_MEDIA_URL`, sinon la fonction Edge `bcr-media` en préproduction seulement. Vide en production, ils restent masqués.
- Aperçus photo : toujours un lien signé de 60 s par `bcr_media_url_v1`, au service média (`BCR_MEDIA_URL`) s’il est réglé, sinon à la fonction Edge `bcr-web` du projet configuré (staging et production). Plus aucune route `/preview`. Seul un lien `bcr-previews` du même projet est affiché.
- `BCR_PHOTO_URL` (site BCR Photos) sert au lien neutre « Voir les photos sur bcrapp.ca » de la fiche, et au bouton « Vendre mes photos » de l’espace photographe, présents dans toutes les versions. Les liens d’achat restent réservés au Debug. Si Apple refuse ces liens (règle 3.1.1), vider ce réglage dans `BCR-Production.xcconfig` les retire.
- `BCR_PRIVACY_URL` vide : l’Analyste n’offre aucun achat.

### Archiver pour l’App Store

Utiliser le projet **BCR.xcodeproj** et le schéma **BCR**. Sa configuration Release conserve `com.badmintoncanada.bcr` pour la [fiche Apple existante](https://appstoreconnect.apple.com/apps/6758222166/distribution/info) et lit `BCR-Production.xcconfig` pour l’app et le widget : version 2.0.3, build `20270101`, à augmenter à chaque envoi. Le projet BCR-Staging reste en préproduction dans les deux configurations. Les produits Analyste conservent leurs identifiants. Le serveur des achats vérifie cet identifiant et l’app Apple 6758222166 ; l’adresse des notifications App Store est dans `docs/abonnements-analyste.md` (branche `dev/backend`).

L’extrait vidéo de l’exemple Analyste n’entre jamais dans l’archive : dossier `BCR/Analyst/Demo` ignoré par Git, `EXCLUDED_SOURCE_FILE_NAMES` en Release et `AnalystDemo.load()` vide hors Debug. L’app déclare `ITSAppUsesNonExemptEncryption = NO` (HTTPS du système seulement) et un manifeste de confidentialité `BCR/PrivacyInfo.xcprivacy` (aucun pistage, UserDefaults pour ses propres réglages).

Une installation sous l’identifiant App Store remplace la version publiée sur l’appareil. Avant diffusion, vérifier la signature, la mise à jour depuis la version publiée, les comptes et les données locales, le serveur de production et les achats Sandbox.

### Notes de la 2.0.3 · 1er janvier 2027

Les saisons depuis 2009-2010 sont en production (vérifié le 31 décembre 2026). La fiche App Store annonce cette année en français et en anglais ; elle n'existe pas en chinois. La 2.0.2, approuvée par Apple mais jamais publiée, est remplacée par cette version (décision de JN) : ses nouveautés sont reprises ici.

Français :

```
• Historique : retrouve les matchs d’un joueur saison par saison, depuis 2009-2010, en simple, en double et en mixte.
• Cherche dans une saison par adversaire, partenaire ou tournoi.
• H2H : les adversaires de simple les plus fréquents d’abord, et une recherche pour tous les autres.
• Face-à-face : tous les matchs de simple publiés entre deux joueurs, sur toutes ces saisons.
• Actualiser une fiche, un face-à-face ou un tournoi ne bloque plus l’écran.
• Partage ta fiche avec un code QR et un lien vers l’app.
• Défie un rival : partage l’image de votre face-à-face.
• Analyste : en simple filmé de haut, les coups sont mieux repérés, mieux nommés et attribués plus souvent au bon joueur.
• Analyste : une vidéo filmée de trop bas donne un rapport réduit, et tu le sais avant d’utiliser une analyse.
• L’accueil et les fiches se chargent avec moins de données.
• Corrections et améliorations de la stabilité.
```

Anglais :

```
• History: browse a player’s matches season by season, back to 2009-2010, in singles, doubles and mixed.
• Search a season by opponent, partner or tournament.
• H2H: most frequent singles opponents first, and a search for all the others.
• Head-to-head: every published singles match between two players across all these seasons.
• Refreshing a profile, a head-to-head or a tournament no longer freezes the screen.
• Share your profile with a QR code and a link to the app.
• Challenge a rival: share an image of your head-to-head.
• Analyst: in singles filmed from above, shots are detected and named better, and matched to the right player more often.
• Analyst: a video filmed from too low gives a shorter report, and you know before using an analysis.
• The home screen and profiles load with less data.
• Fixes and stability improvements.
```

Chinois simplifié :

```
• 历史记录：按赛季查看球员的单打、双打和混双比赛，最早可查到 2009-2010 赛季。
• 可在赛季内按对手、搭档或赛事搜索。
• 交手：优先显示交手最多的单打对手，其他对手可通过搜索找到。
• 交手记录：显示两位球员在这些赛季中所有已发布的单打比赛。
• 刷新球员主页、交手记录或赛事时，屏幕不再卡住。
• 分享你的球员主页，附带二维码和 App 链接。
• 向对手发起挑战：分享你们的交手记录图片。
• 分析师：从高处拍摄的单打视频中，击球的识别、命名和球员归属更准确。
• 分析师：机位过低的视频会生成精简报告，并在使用分析次数之前提示你。
• 首页和球员主页加载时使用更少的数据。
• 修复问题并提升稳定性。
```

### Notes de la 2.0.2 · 30 décembre 2026

À coller dans « Nouveautés de cette version ».

Français :

```
• Partage ta fiche avec un code QR et un lien vers l’app.
• Défie un rival : partage l’image de votre face-à-face.
• Analyste : en simple filmé de haut, les coups sont mieux repérés, mieux nommés et attribués plus souvent au bon joueur.
• Analyste : une vidéo filmée de trop bas donne un rapport réduit, et tu le sais avant d’utiliser une analyse.
• L’accueil et les fiches se chargent avec moins de données.
• Corrections et améliorations de la stabilité.
```

Anglais :

```
• Share your profile with a QR code and a link to the app.
• Challenge a rival: share an image of your head-to-head.
• Analyst: in singles filmed from above, shots are detected and named better, and matched to the right player more often.
• Analyst: a video filmed from too low gives a shorter report, and you know before using an analysis.
• The home screen and profiles load with less data.
• Fixes and stability improvements.
```

Chinois simplifié :

```
• 分享你的球员主页，附带二维码和 App 链接。
• 向对手发起挑战：分享你们的交手记录图片。
• 分析师：从高处拍摄的单打视频中，击球的识别、命名和球员归属更准确。
• 分析师：机位过低的视频会生成精简报告，并在使用分析次数之前提示你。
• 首页和球员主页加载时使用更少的数据。
• 修复问题并提升稳定性。
```

### Revue Apple · 22 décembre 2026

- Suppression du compte dans Réglages (`bcr_account_delete_v1`, en production depuis le 2026-12-22). Rien n’est effacé sur l’iPhone tant que le serveur n’a pas confirmé.
- iPhone et iPad (`TARGETED_DEVICE_FAMILY = "1,2"`) : la version 1.0 en ligne est universelle, et Apple refuse une mise à jour qui retire l’iPad. Sur iPad, l’app garde la mise en page de l’iPhone dans une colonne centrée (`PadColumn`, RootView.swift). La fiche demande aussi des captures iPad 13 pouces.
- Signalement d’une fiche ou d’une photo par courriel à bcrinfos@gmail.com (`ReportLink.swift`), exigé par la règle Apple 1.2 pour le contenu fourni par les utilisateurs. BCR doit y répondre et retirer le contenu fautif rapidement.
- En production, l’app masque les lignes « Bientôt », la mention « Préproduction » et les tarifs de l’Analyste si `BCR_ANALYST_URL` ou `BCR_PRIVACY_URL` est vide. Les deux sont réglés depuis le 22 décembre 2026 : les trois achats Analyste font partie de la 2.0 et doivent être joints à la version dans App Store Connect. En préproduction, rien ne change.
- `BCR_PRIVACY_URL` ajoute le lien « Confidentialité » dans Réglages. Il est exigé avant la soumission.

## Mes tournois · 20 décembre 2026

- Connecté, ouvrir un tournoi à venir ou en cours et toucher « J’y participe ». Le bouton devient « Dans Mes tournois » ; le retoucher retire le tournoi. Aucun bouton pour un invité ni pour un tournoi terminé. L’inscription officielle reste chez l’organisateur.
- En haut de l’accueil, « Mes tournois » rappelle chaque tournoi jusqu’à sa fin, avec le libellé du serveur (« Dans 5 jours », « Demain », « Aujourd’hui », « En cours, jour 2 »). Un tournoi en cours où une fiche du compte a joué cette semaine s’y ajoute seul. Toucher une carte ouvre la fiche du tournoi.

## Journal BCR · 20 décembre 2026

- Sur l’accueil, sous le carrousel : avant la parution, le compte à rebours rédigé par le serveur (« Le Journal de décembre paraît dans 3 jours ») et le lien vers les éditions précédentes. Pendant 48 h après la parution, une grande carte « Nouvelle édition » ; à la première arrivée sur l’accueil, l’édition s’ouvre d’elle-même une seule fois sur cet iPhone. Ensuite, une ligne sobre vers la dernière édition. Rien tant qu’aucune édition n’est programmée ou parue.
- L’édition montre la couverture (fiche, moment fort en plein écran, légende), « Ton mois en chiffres » pour une fiche associée, les mentions regroupées par type (le match le plus serré ouvre la rencontre), les moments forts, puis les classements figés : élite canadienne, meneurs par province et par âge repliés. Les noms ouvrent les fiches ; une paire n’a pas de fiche commune.
- Sur une fiche joueur, un badge « Dans le Journal de novembre 2026 » par édition où elle figure ouvre l’édition.
- L’alerte locale « Annonces et journal » annonce une nouvelle édition encore fraîche, avec « Tu es dans le Journal » quand la fiche associée y figure. Un toucher ouvre l’édition. Le premier relevé n’annonce rien, sauf la toute première édition. Les notifications push du serveur (migration 45) attendent APNs.
- Sur BCR-staging, aucune édition n’est encore parue (novembre 2026 est un brouillon). Pour vérifier, programmer une édition depuis le site d’administration.

## Connexion, favoris et fiche joueur · 19 décembre 2026

- Avant le choix du mode, toucher Français, English ou 普通话（简体中文）. Le globe permet de corriger ce choix. Une session restaurée utilise la préférence de cet iPhone. Le sélecteur se trouve aussi dans Plus → Réglages. Les annonces et messages du serveur restent en français ou en anglais. Pour le mandarin, l’app demande la version anglaise et traduit les noms des divisions.
- Dans Réglages → Compte, « Changer de compte ou de mode » réunit les deux actions. Changer de mode conserve la session, changer de compte déconnecte et rouvre le choix de langue.
- Dans Tournois, ouvrir un tournoi et toucher l’étoile en haut à droite de sa page. L’étoile à côté de la recherche affiche uniquement les tournois enregistrés sur cet iPhone, même ceux qui ne sont plus dans la page du calendrier. La recherche y filtre les favoris par titre. Retoucher l’étoile du filtre pour retrouver le calendrier.
- Dans Fiche joueur → Matchs, toucher l’en-tête d’un tournoi pour ouvrir sa fiche. Sans UUID valide, le titre reste du texte. Dans Classement, vérifier les rangs en simple, double et mixte, les matchs qui manquent avant la première division ou l’absence de cote. Les positions chiffrées restent dans l’onglet principal Classements.

## Joueurs, favoris et réglages · 18 décembre 2026

- Dans Joueurs ou Explorer, toucher l’étoile d’un résultat ou celle en haut de la fiche. L’étoile pleine rouge indique un favori. Effacer la recherche dans Joueurs pour les retrouver. Chaque compte et le mode invité ont leur liste sur cet appareil.
- Un nom en lettres de cristal bleu argenté indique la division Élite dans au moins une discipline. Les listes sans division demandent au serveur, en un appel par écran, lesquels de leurs joueurs sont Élite (`bcr_elite_players_v1`). La surbrillance disparaît quand la dernière division Élite est perdue et que la fiche est actualisée.
- Plus → Réglages → Compte permet de changer de mode ou de compte. « Supprimer mes données » demande confirmation, efface les favoris de la session et les rapports locaux du compte, réinitialise les statistiques d’utilisation et ferme la session. Le compte et les données sur le serveur restent en place.

## Fiche et médias de l’accueil · 18 décembre 2026

- Un toucher sur le logo de la barre du bas revient à la racine de Ma fiche. Un athlète associé y voit sa fiche et peut y déplacer et agrandir sa photo avant de confirmer le JPEG de 512 pixels. Les autres modes conservent l’accès à leur action principale. Dans Classements, « Comprendre ma cote » explique le calcul et les conditions de classement.
- Annonces (photo de couverture et lien) : retirées de l'app le 2026-12-20, gérées sur le site d'administration. L'accueil affiche toujours la photo d'une annonce publiée (`bcr_announcement_photo_v1`).
- Moments forts (import, revue, publication, retrait) : retirés de l'app le 2026-12-20, gérés sur le site d'administration. L'accueil et le lecteur lisent toujours les moments forts publiés (`bcr_highlights_v1`, `bcr_highlight_url_v1`). Le réglage `BCR_MEDIA_URL` désigne toujours la passerelle HTTPS du service vidéo ; vide sur BCR-staging, l'app utilise la fonction Edge `bcr-media`.

# BCR sur iPhone

## App · navigation et écrans publics (2026-12-15)

Titres des écrans principaux centrés. Fiche joueur épurée façon profil Instagram (2026-12-16) : avatar et trois cotes en tête, nom, lieu, bio, une étoile de favori et l’action d’association si applicable, puis trois onglets à icônes : classement, chronologie, photos. Classements : discipline, province et âge dans des menus, et la note sur la source derrière un petit « i ». Fiche : un menu choisit la liste affichée (Général, discipline, Badminton Canada), les matchs sont regroupés par tournoi (nom lu avec `bcr_event_status_v1`) et le % de victoires de l'année est calculé sur la chronologie publique et affiché seul. En Debug, `-BCRPlayer <id_bcr>` ouvre une fiche à la place de l'accueil et `-BCRProfileTab timeline` ou `photos` choisit l'onglet.

Refonte autour de la cote BCR, étape 1 sur 6 (2026-12-16) : fondations visuelles. Variation de rang sans tiret quand elle est nulle (flèche et nombre sinon, jamais la couleur seule), squelettes de chargement à la forme du contenu dans les listes (accueil, tournois, classements, joueurs), pulsation coupée par « Réduire les animations », retour haptique léger sur la barre du bas, les onglets de la fiche et les filtres des classements, cartes de tournoi et états vides sans dégradé ni filigrane.

Étape 2 sur 6 (2026-12-16) : navigation. L’onglet Plus propose Explorer avec la recherche de joueurs en haut, dont les résultats remplacent le reste de l'écran pendant la saisie ; `-BCRTab more` l'ouvre en Debug (`explore` reste accepté). Le bouton central ouvre directement la fiche associée. Le menu ☰ en haut à gauche regroupe les réglages et les sept fonctions à venir. Les cartes de tournoi disent « En cours », « À venir » ou « Terminé » (jour de Montréal) au lieu de répéter la date du bloc calendrier. Accueil : carrousel d'actualités un peu moins haut, puis les moments forts en vidéo et l'accès aux joueurs. Pas de tournois récents sur l'accueil, à la demande du propriétaire : ils sont dans l'onglet Tournois.

Étape 4 sur 6 (2026-12-16) : fiche centrée sur la cote. Les trois cotes de l'en-tête se touchent pour choisir la discipline (par défaut celle qui a le plus de matchs) et portent l'écusson de leur division. Sous le nom : division de la discipline choisie, incertitude, barre et « Platine dans 88 points », ou les matchs qui manquent avant la première division. Quatre onglets avec libellé : Progression (une courbe hebdomadaire, seuils du palier actuel et du suivant, record, puis les jalons), Matchs (chaque tournoi montre la cote avant et après sa semaine, jamais un gain par match), Classement, Photos. Divisions et jalons viennent du backend (migration 22, `docs/divisions.md`) ; l'app ne garde que le palier pour la couleur (`Design/DivisionViews.swift`).

Étape 5 sur 6 (2026-12-16) : cote en contexte. Pour un joueur connecté dont la fiche est associée (`Data/MyRating.swift`, relu quand la fiche change ou après cinq minutes) : « Ta cote » sous le carrousel de l'accueil (cote de la discipline principale, division ou « Provisoire », prochain palier), une ligne « Toi · 40ᵉ sur 308 » épinglée au-dessus de la barre du bas dans les classements de la cote BCR quand il figure dans la liste affichée, et « Joueurs de ton niveau » en bas de l'onglet Plus (trois au-dessus, trois au-dessous dans la liste de sa province, du Canada à défaut ; sa ligne surlignée). Écusson de division à côté de la cote dans les lignes et le podium des classements (pas sur le Général, qui n'en a pas). Un invité ne voit aucun de ces éléments ; en Debug, `-BCRMe <id_bcr>` simule une fiche associée pour les captures. Les résultats de recherche n'ont pas d'écusson : la recherche ne renvoie pas de cote.

Face-à-face (2026-12-16) : onglet H2H de la fiche (adversaires et bilan), écran Face-à-face (victoires, cote BCR, taux de victoire en carrière, résultats) avec `bcr_head_to_head_v1` (migration 23). Les chiffres des manches gagnées sont rouges partout où un score est affiché (`Design/ScoreViews.swift`). En Debug, `-BCRProfileTab h2h` ouvre l'onglet.

Photo de profil (2026-12-16) : sur sa propre fiche, toucher l'avatar pour choisir, cadrer par glissement et zoom ou retirer sa photo (`Data/Avatars.swift`, migration 24) ; `BCRAvatar(player:)` l'affiche partout, silhouette sinon.

Fiche, recherche et tournois (2026-12-16) : onglet Photos à gauche et ouvert par défaut ; bouton de partage en haut à droite (`Screens/ProfileShare.swift`, image story depuis `bcr_profile_card_v1`) ; recherche classée par cote et activité, avec la meilleure cote et les tournois de l'année ; Tournois en deux listes, Principaux et Autres (`bcr_find_events_v3`, migration 25).

### Tournois et tableaux · 18 décembre 2026

- Ouvrir Tournois → Tous. Les 14 prochains jours regroupent les circuits par date de début croissante, jusqu’à J+14 inclus à Montréal. Les filtres Principaux et Autres restent disponibles, y compris avec la recherche.
- Sur la fiche d’un tournoi récent, en cours ou à venir, « Voir les tableaux » ouvre la page Draws de Badminton Canada dans le navigateur intégré. Le lien repose sur l’UUID du tournoi. Si BCR a reçu des rencontres, choisir le jour puis le tableau. Un match en attente reste sans pastille, sans fiche et sans gagnant.
- Dès le 15ᵉ jour après la fin, la fiche montre les gagnants des finales publiées et le lien « Voir le palmarès officiel ». BCR croise les rencontres par tournoi, journée, clé de match et catégorie. Les catégories sans finale unique validée ou sans équipe gagnante complète restent consultables à la source, selon la publication de l’organisateur. Aucun historique n’est effacé.
- Le calendrier sur BCR-staging est actualisé chaque jour à 10 h 40 UTC. Cette tâche lit le calendrier uniquement. Elle ne collecte ni les tableaux ni les matchs.

Vidéo d'ouverture et icône (2026-12-17) : au lancement, `BCR/BCRSplash.mp4` (3 s, sans son, 0,7 Mo) passe en plein écran par-dessus l'accueil qui démarre dessous, puis s'efface en fondu sur le logo (`App/SplashVideo.swift`). Toucher l'écran la passe ; elle ne coupe pas la musique en cours ; filet de sécurité à 5 s. Elle est sautée avec « Réduire les animations », pendant les tests, et en Debug avec `-BCRNoSplash` pour les captures. L'écran de lancement est noir (`BCR-Info.plist`, couleur `LaunchBackground`) pour enchaîner sans flash avec la première image. Icône de l'app : feuille et volant blancs avec « BCR » sur le rouge de la vidéo (#C71518), `Assets.xcassets/AppIcon`.

Annonces « à la une » (2026-12-17) : le carrousel de l'accueil montre les annonces publiées depuis le site d'administration (`bcr_home_announcements_v1`, migration 27, `docs/annonces-accueil.md` sur dev/backend), 10 au plus, épinglées d'abord, dans la langue de l'app avec repli sur le français. Sans annonce, sans réseau ou pendant la lecture : les trois cartes BCR habituelles, sans message d'erreur. Une annonce avec lien affiche « En savoir plus » : page web `https` dans le navigateur intégré, fiche joueur ou tournoi poussés sur l'accueil. Relue au plus toutes les cinq minutes et au tirage vers le bas. La publication des annonces se fait sur le site d'administration, hors de l'app (décision du 2026-12-20) : l'app n'a plus aucun écran d'administration.

Texte du classement sur l'image de partage (2026-12-17) : la story affiche en très gros le meilleur classement rédigé par le serveur (`headline` de `bcr_profile_card_v1`, migration 29, `docs/etape-15-favoris.md`), par exemple « #1 au Québec » ou « #1 U15 en Ontario », avec dessous la discipline et la source (« Simple messieurs · Classement BCR ») et, pour un classement BCR, le nombre de joueurs classés. Plus jamais « Rang BCR au Canada » avec un « #1 » sans portée. Sans aucun rang (`headline` nul), la meilleure cote, comme avant.

Tests unitaires : cible `BCRTests` (dossier `ios/BCRTests`), lancée avec ⌘U dans Xcode ou `xcodebuild test -project ios/BCR.xcodeproj -scheme BCR -destination 'platform=iOS Simulator,name=iPhone 16'`. Elle couvre la variation de rang, l'état des tournois d'après leurs dates, la mise en forme des cotes et des dates, le contrat des divisions et des jalons, la courbe hebdomadaire, l'effet d'une semaine de tournoi, le bilan de l'année, les manches gagnées, le contrat du face-à-face, la photo de profil, la recherche mise en avant, les circuits, l'image de partage, la vidéo d'ouverture et les annonces (contrat, liens sûrs, état, actions, contrôles et champs envoyés).

Lancer avec ⌘R : l'app s'ouvre sur l'accueil sombre. En Debug, elle lit le staging BCR en invité (clé publiable, aucune session). Sans réseau ou sans données, chaque écran montre un état vide ou une erreur avec « Réessayer ».

- `BCR/App` : racine, barre du bas, destinations de navigation communes.
- `BCR/Screens` : accueil, classements, tournois et match, joueurs et fiche, Ma fiche, Plus et réglages.
- `BCR/Data` : client des RPC, modèles des contrats publics, mise en forme, états de chargement.
- `BCR/Design/Theme.swift` et `Components.swift` : jetons sombres et composants (pastilles, en-têtes, avatar générique, cartes, états vides).

Parcours manuel : chaque onglet, le bouton central, Explorer et une recherche de deux lettres, Ma fiche › ☰ › Réglages › Guide de style, puis le même parcours en anglais et avec texte agrandi.

Au premier lancement, choisir la langue puis le mode Joueur, Coach / Parent, Photographe ou Invité. Les comptes sont réels sur le staging (courriel de confirmation de Supabase). En Debug, `-BCRWelcome` ouvre l'accueil sur une étape (`language`, `athlete`, `follower`, `photographer`, `eligibility`, `signup`, `signin`, `email`, `claim`, `contract`) et `-BCRTab …` le saute en invité.

Chaque fonction du backend et son écran : [FONCTIONS.md](FONCTIONS.md). Moments forts : toucher une carte de l'accueil ouvre le lecteur plein écran, glisser vers le haut passe au suivant. Réglages › Statistiques d'utilisation : désactivées par défaut. Directs : aucun tant que le backend n'en sert pas ; en Debug, `-BCRLiveDemo 1`, `detail` ou `spectator` affiche un direct de démonstration (flux de test d'Apple).

# Guide de style · Étape 1/18

Ouvrir `ios/BCR.xcodeproj` dans Xcode 16 ou plus récent, choisir le schéma BCR et un simulateur iPhone sous iOS 17 ou plus récent, puis lancer avec ⌘R. Aucune dépendance externe ni clé requise. La cible BCR utilise l’identifiant de la fiche existante.

## Vérification du guide

1. Dans **Identité**, vérifier le logo, le slogan, les quatre couleurs et les spécimens typographiques. Agrandir la taille du texte dans les réglages d’accessibilité du simulateur et vérifier le défilement.
2. Dans **Composants**, saisir un libellé, toucher **Appliquer** et vérifier le badge. Un libellé vide ou composé d’espaces désactive le bouton. **Réinitialiser** rétablit l’exemple. **Action importante** ouvre une alerte locale.
3. Dans **États**, sélectionner chacun des quatre états de la carte. **Réessayer** passe de l’erreur au contenu disponible sans appel réseau. Le chargement reste affiché jusqu’à la sélection d’un autre état.
4. Dans Réglages, passer du français à l’anglais, puis au mandarin. Vérifier la langue du guide et les dates du calendrier après chaque changement.

## Structure

- `BCR/Design` regroupe les couleurs, la typographie système, les espacements, les composants et les états de contenu.
- `BCR/Preview` contient le guide interactif. Ses onglets servent uniquement à examiner les composants. Les valeurs saisies sont éphémères.
- `BCR/fr.lproj`, `BCR/en.lproj` et `BCR/zh-Hans.lproj` contiennent les textes. Le PNG fourni est utilisé dans le guide. L’icône de l’app est dans `Assets.xcassets/AppIcon` (2026-12-17).

## Contrats de référence

Aucun appel réseau dans ce guide. Avant chaque intégration, vérifier les versions courantes sur `dev/backend`. Au commit `ebbf969`, les [statistiques, matchs et cotes](https://github.com/humatwin/BCR/blob/ebbf96937d7a27c396f76ec69f182055b183e1d1/docs/backend-interface.md) sont décrits pour le projet de préproduction. Voir aussi [l’authentification](https://github.com/humatwin/BCR/blob/ebbf96937d7a27c396f76ec69f182055b183e1d1/docs/etape-02-auth.md) et [les photos privées](https://github.com/humatwin/BCR/blob/ebbf96937d7a27c396f76ec69f182055b183e1d1/docs/etape-03-stockage.md). [L’analytique](https://github.com/humatwin/BCR/blob/ebbf96937d7a27c396f76ec69f182055b183e1d1/docs/etape-04-analytique.md) est documentée, sans collecte dans cet aperçu. La liaison des profils, les essais avec de vraies sessions et l’hébergement du service photo restent à confirmer. Ne jamais embarquer de clé secrète.

## Galerie de tournoi · 20 décembre 2026

Dans Fiche joueur → Photos, l’app lit les identifiants publiés par pages de 50. Sans réglage, elle garde le compteur et l’état vide. Avec BCR_PHOTO_URL, origine HTTPS du site BCR Photos, la fiche montre les vignettes filigranées et ouvre la grande version. Ce réglage est distinct de BCR_MEDIA_URL, réservé aux vidéos.

En Debug, tester « Toutes les photos du site » même sur une fiche vide et « Acheter » sur une image en vente. Le site permet l’achat invité. Ma fiche → Photographe ouvre le studio web par code temporaire si le contrat est accepté. Le studio associe Stripe, propose la publication par lot et gère l’abonnement. Seul « Acheter » est exclu de Release en attendant la validation du parcours externe. La démo web du dossier voisin BCR-photo-service utilise des données fictives. La fiche iOS reste sur les données BCR.
