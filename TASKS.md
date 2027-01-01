# Backend work queue • 2026-12-21

## Mise en production (2026-12-21, autorisée par JN) — voir docs/mise-en-production.md

- [x] Sauvegarde dans la base, migrations 01 à 51 installées, fonctions Edge bcr-stripe, bcr-media, bcr-handoff, tâches planifiées.
- [x] Fin de la reprise de l'historique, puis retrait de `bcr-reprise-historique`, `rapprocher_historique` et `refresh_v1`.
- [x] Service Cloud Run `bcr-media-prod`, réveil du traitement des photos et adresse dans l'app (2026-12-22 UTC).
- [x] Site admin relié à la production (2026-12-22, accord de JN) — [guide](docs/site-admin.md).
- [x] Matchs du premier import confirmés par tournamentsoftware remis dans les statistiques (migration 56, 2026-12-22).
- [x] Sauvegarde quotidienne de la production sur le Mac de JN (son choix du 2026-12-26, « pour l'instant ») — [guide](tools/sauvegarde-mac/README.md). Active depuis le 2026-12-26, première copie réelle restaurée en local.
- [x] Alertes de panne, site admin et courriel (migration 62) — [guide](docs/alertes-pannes.md). En production depuis le 2026-12-26. Le jeton `BCR_LOGS_TOKEN` expire : le renouveler quand l'alerte le demande.
- [x] Pas de courriel pour une erreur isolée (migration 65). En production depuis le 2026-12-27.
- [x] Recherche légère en mémoire (migration 63) et `bcr-monitor` version 2 — [récit](docs/alertes-pannes.md). En production depuis le 2026-12-26.
- [x] Recalcul des statistiques sans relecture du registre (migration 64) — en production depuis le 2026-12-27, sur accord de JN.
- [x] Migration 66, résultats bloqués par leur horaire : en production depuis le 2026-12-30, sur accord de JN.
- [ ] Cote juste entre provinces (migrations 67, 68 et 69, demande de JN du 2026-12-31) : effet mesuré — [mesures](docs/etape-10-cotes.md). Installées sur le staging. Production : sur accord de JN. Post Instagram sur la cote à corriger.
- [ ] Actualisation allégée (migration 74) : sur le staging depuis le 2026-12-31, 18 comparaisons identiques en local. Reste : durée au repos, puis accord de JN pour la production
- [ ] Archive dans la cote (75) et compactage des vieux tournois (76) : sur le staging depuis le 2026-12-31, 201 tournois rangés sans différence. Reste : accord de JN pour la production
- [ ] Stockage compact et historique complet à 0 $ (choix de JN du 2026-12-31) : archive installée sur le staging (70 à 73), saison 2018-2019 lue, 21 octets par match, 0 différence — [archive](docs/archive-matchs.md). Lecture des saisons 2009-2010 à 2025-2026 en cours sur le staging. Fonctions `bcr_history_v1` et `bcr_head_to_head_v2` prêtes. Reste : les brancher dans l'app. 118 fiches ont un nom publié différent sous le même numéro : liste à confirmer.
- [ ] Matchs encore en attente après 66 (105 lectures depuis le 13 décembre, surtout BC Junior B #3) : même nom avec deux numéros, ou l'inverse. Jamais de fusion sur le nom seul.
- [ ] Ensuite, si JN le veut : ne recalculer que les semaines de cotes touchées (essai annulé sur staging : 1,5 s au lieu de 10 s pour la v2). Traiter les corrections de vieux matchs.
- [ ] Sauvegarde — copie hors du Mac (perte ou panne) et fichiers du stockage ; répéter une restauration dans un nouveau projet Supabase.
- [ ] Examiner les 615 rencontres du premier import sans correspondance exacte (12 tournois reconnus).
- [ ] JN : créer son compte en production ; puis lui donner le rôle `admin`, première connexion 2FA et essai d'un live non répertorié dans l'app App Store.
- [ ] JN : activer Cloudflare Access sur le site admin, avec `/overlay` ouvert.
- [ ] Essai complet avec une vraie photo en production (dépôt, aperçu, achat).
- [ ] JN : Auth (Site URL, SMTP), secrets et webhooks Stripe live.
- [ ] Fil du site : `bcr-web` en production. Fil de l'app : bascule sur la production et envoi à l'App Store.

## Parcours commercial BCR APP

- [x] Classements BCR des doubles et du mixte par paires (demande du propriétaire, 2026-12-20) — [guide](docs/classements-paires.md). Migration 42 installée sur staging. À valider par le propriétaire ; affichage des deux noms à faire dans l'app.

- [x] Étape 1/20 — [Schéma central](docs/etape-01-schema-central.md) installé et testé en staging. Validé par le propriétaire.
- [x] Étape 2/20 — [Backend Auth et rôles](docs/etape-02-auth.md) en staging. Sept RPC testées, dix tests SDK et gabarits hors réseau. Signature explicite sans approbation. Validé par le propriétaire.
- [ ] Activation externe séparée — URL HTTPS, paramètres de sécurité et contrôle avant collecte, modèles, comptes de test autorisés, Google et Apple, tests réels et attribution privée au seul propriétaire vérifié. Contrat à valider avant publication. Aucun achat autorisé.
- [x] Étape 3/20 — [Stockage privé](docs/etape-03-stockage.md) installé en staging. Service Node testé localement. Validé par le propriétaire.
- [ ] Intégration réelle — hébergement du service, JWT de test, transfert interrompu puis repris, confirmation et retrait par API. Valider les aperçus et liens expirés avec le traitement de l'étape 7. Prévoir la reprise du nettoyage avant ouverture. Aucun job en staging.
- [x] Étape 4/20 — [Analytique d'utilisation](docs/etape-04-analytique.md) en staging, tests SQL, volume et serveur réussis. Validé par le propriétaire.
- [ ] Avant collecte — consentement et retrait, intégration du client, protection de la passerelle, tests HTTP et purge quotidienne hors staging même sans trafic. Vérifier les plafonds selon les volumes. Adapter le comptage des abonnements à l'étape 18.
- [x] Étape 5/20 — [Profils et chronologie](docs/etape-05-profils.md). Migration 10 installée et testée en staging. Validé par le propriétaire.
- [ ] Vérification intégrée sur deux sessions HTTP réelles autorisées, limites de lecture et recours en cas d'usurpation avant ouverture. Protéger les informations des mineurs.
- [x] Étape 6/20 — [Dépôt et attribution des photos](docs/etape-06-photos.md). Migration 11 installée sur staging le 2026-12-15, suite 11 réussie. Validé par le propriétaire.
- [x] Déclaration du photographe intégrée au [brouillon de contrat](docs/contrat-photographe-draft.md).
- [x] Contrat harmonisé, traduit et publié en production le 2026-12-22 ([version 1](docs/contrat-photographe-v1.txt)), avec l'accord de JN.
- [ ] Validation juridique du contrat publié : droit à l'image, mineurs, indemnisation, version anglaise, taxes. Une correction exige une nouvelle version et une nouvelle signature.
- [x] Étape 7/20 — [Traitement et filigrane](docs/etape-07-traitement.md). Migrations 12 et 13 installées et testées en staging (logo BCR seul, vue invité). Validé par le propriétaire.
- [ ] Avant ouverture — héberger le service média (fait le 2026-12-21 sur Cloud Run, téléchargement acheté vérifié, voir [guide](docs/hebergement-service-media.md) ; reste à brancher l'adresse dans l'app avec l'accord du propriétaire ; traitement automatique par pg_cron fait le 2026-12-21, migration 48), contrôler visuellement le logo sur une photo réelle et limiter les liens invités par adresse IP à la passerelle. Galerie publique par photographe : écartée pour l'instant.
- [x] Étape 8/20 — [Matchs officiels](docs/etape-08-matchs.md). Migration 14 installée et testée en staging : simple, double, mixte, fiche de match publique, signalements. Validé par le propriétaire (commit 1892e7e).
- [ ] Avant ouverture — lire les libellés réels après une collecte et classer les restes, limiter les lectures invitées par adresse IP.
- [x] Étape 9/20 — [Fiabilité des résultats et anti-abus](docs/etape-09-fiabilite.md). Migration 15 installée et testée en staging : état des matchs et de la collecte, suivi des corrections, blocage des associations, alertes, suspension de compte, `rls_auto_enable` fermé. Validé par le propriétaire (commit 78891cb).
- [x] Association d'une fiche — l'étiquette `[Q]` ne bloque plus (migration 57, staging et production, 2026-12-22, accord de JN).
- [ ] Association d'une fiche — 6 fiches de production ont de vraies variantes de nom pour un même numéro : à trancher une par une.
- [ ] Association d'une fiche — 1 291 fiches de production sans numéro, dont 574 ont un homonyme numéroté : à examiner, jamais fusionner sur le nom seul.
- [ ] Avant ouverture — limite par adresse IP à la passerelle (Cloudflare), suivi des matchs disparus de la source, mesure sur une vraie journée de collecte.
- [ ] Live amateur filmé par un abonné, pointage automatique simple par IA, section séparée sans cote : à placer dans les étapes vidéo et abonnement.
- [x] Étape 10/20 — [Cote BCR Glicko-2 v2](docs/etape-10-cotes.md). Migration 16 installée et testée en staging : simple, double et mixte séparés, moyenne d'équipe, provisoire sous 15 matchs, tournois Canada, ABC et RSEQ seulement. Validé par le propriétaire (PR 1, commit 8edd90f).
- [ ] Avant classements publics — lire les organisateurs réels après une collecte et trancher les tournois en attente, calibrer la moyenne d'équipe et le seuil de 15 sur de vrais tournois.
- [x] Étape 11/20 — [Classements BCR](docs/etape-11-classements.md). Migration 17 installée et testée en staging : simple et double par sexe, mixte, Canada, province et catégorie d'âge (pas de ville), provisoires et inactifs (12 mois) écartés, variation hebdomadaire, « Ma position ». Validée par le propriétaire le 2026-12-15.
- [ ] Avant classements publics — mesurer après la première collecte la part de sexes inconnus ou en conflit et les trancher, vérifier les catégories d'âge réelles, calibrer la cote (étape 10).
- [x] Étape 11 (suite) — Général BCR (`OM`/`OW`) et classement national Badminton Canada (migration 18, collecte et RPC `bcr_national_rankings_v1`) installés et testés en staging. Validée par le propriétaire le 2026-12-15.
- [x] Classement national — première collecte publiée en production le 2026-12-22 (2 005 entrées, semaine 51-2026, 1 096 joueurs sur 1 238 reliés à leur fiche BCR). Collecte hebdomadaire programmée le même jour (migration 54, mercredi 10 h UTC), avec l'accord du propriétaire. Première exécution planifiée à vérifier le 2026-12-23.
- [x] Étape 12/20 — [Chaîne de montage des shorts](docs/etape-12-video.md). Migration 19 installée et testée en staging : file d'extraits, découpage vertical 9:16 avec fond flouté et logo, aperçu, reprises, effacement des sources sous 72 h. Validée par le propriétaire le 2026-12-15 (PR 5).
- [ ] Avant ouverture — essai sur un vrai enregistrement OBS, hébergement du service média, copie des enregistrements vers la machine de traitement, planification de `clips` et `sources`.
- [ ] Étape dédiée — IA qui choisit les meilleurs moments (projets libres repérés : TrackNetV3, badminton-pipeline-repro, BadmintonStudio, sous licence MIT ; éviter les modèles YOLO sous AGPL). Nécessite une vraie vidéo de match autorisée.
- [ ] Étape dédiée — lives : diffusion YouTube intégrée à l'app (direct dominant dans la fiche du tournoi, bandeau à l'accueil), habillage OBS avec noms tirés de tournamentsoftware et score saisi à la main, puis lives amateurs des abonnés.
- [x] Étape 13/20 — [Moments forts](docs/etape-13-moments-forts.md). Migration 20 installée et testée en staging : attribution automatique depuis le match, candidats de l'IA, décisions de l'administrateur, retrait par le titulaire, lectures publiques prêtes mais vides avant le consentement. Validée par le propriétaire (PR 9).
- [ ] Avant ouverture — remplacer `bcr_app.highlight_consented` à l'étape 17, vérifier le titre sur de vrais noms au premier live, limiter `bcr_highlight_url_v1` par adresse IP à la passerelle.
- [ ] Publication automatique sur Instagram : après l'étape 17, sur accord du propriétaire.
- [x] Divisions et jalons de la cote BCR — [guide](docs/divisions.md), migration 22 installée et testée sur staging, noms (métaux) confirmés. Fusionné (PR 11) le 2026-12-20.
- [x] Étape 14/20 — [Notifications](docs/etape-14-notifications.md). Migration 21 installée et testée en staging : boîte de réception, préférences par catégorie, appareils iPhone, file d'envoi avec heures de silence, service APNs et courriel en journal. Validée par le propriétaire (PR 12).
- [ ] Avant ouverture — compte Apple Developer et clé .p8 APNs, essai sur un vrai iPhone ; fournisseur de courriel (Resend envisagé, sur accord) avec domaine authentifié et page de désabonnement ; planifier `notify` chaque minute, `notify-cleanup` chaque jour et `bcr_notify_ratings_v1` après chaque `bcr_stats.refresh_v1`.
- [ ] Étape 17 — appeler `bcr_app.notify_highlight` quand le consentement rend un moment fort visible.
- [x] Faux « N° 1 au Canada » — migration 53 installée sur staging et en production le 2026-12-22, sur accord de JN ([guide](docs/divisions.md#jalons)).
- [ ] Plus tard — notifier les jalons de la migration 22 (`bcr_stats.milestones_v1`), sur accord du propriétaire.
- [x] Étape 15/20 — [Joueurs favoris et carte de partage](docs/etape-15-favoris.md). Migration 23 installée et testée en staging : favoris pour tout compte (500 au plus), liste pour « Trouve un joueur », tournois du joueur puis de ses favoris en tête (14 jours), carte publique pour le partage Instagram. Fil, J'aime et commentaires écartés par le propriétaire. Validée par le propriétaire le 2026-12-17 (PR 13).
- [ ] Avant ouverture — identifiant d'app Facebook (gratuit) côté app pour Instagram Stories ; page web publique si un lien de retour vers BCR est voulu dans la story ; collecte des inscriptions si les tournois doivent apparaître avant le premier match.
- [x] Annonces « à la une » de l'accueil — [Guide](docs/annonces-accueil.md). Migration 27 installée et testée en staging : annonces de l'administrateur, bilingues, programmables, épinglables, avec lien web, fiche ou tournoi, historique et contrôle de révision. En attente de validation.
- [ ] Annonces — côté app : brancher le carrousel sur `bcr_home_announcements_v1` et un écran d'administration ; nommer un administrateur sur staging pour l'essai de bout en bout ; push facultatif à la publication sur accord.
- [x] Changements faits hors dépôt (17–19 déc.) rendus officiels le 2026-12-20 — [Guide](docs/changements-hors-depot-2026-12.md). Migrations 31 à 36 et fonction Edge `bcr-media`, identiques à staging, contrôles d'intégrité et de staging réussis.
- [ ] 31 à 35 — suites comportementales en transaction annulée sur staging ; rejouer les retraits.
- [x] 2026-12-22 — Achats Analyste (StoreKit) : migration 55 et routes `/analyst/` du service média, staging et production. L'analyse tourne sur l'iPhone, sans fournisseur d'IA. Voir [le guide](docs/abonnements-analyste.md).
- [ ] Achats Analyste — régler les notifications App Store, essais Sandbox sur un vrai iPhone.
- [ ] App — photo des annonces (`photo_id`, `bcr_announcement_photo_v1`), publication et édition des moments forts, offre analyste.
- [x] Fusionner les PR ouvertes dont dépendent 31 et 36 : 30 (PR 23) et 26 (PR 16). Fait le 2026-12-20 : le SQL des migrations 23 (face-à-face), 24, 25, 26 et 41, resté sur la branche de l'app, est versé dans dev/backend.
- [x] Étape 16/20 — [Outils des photographes](docs/etape-16-photographes.md). Migration 28 installée et testée en staging : séances de dépôt par tournoi, réservation de 20 photos par appel, attribution et publication en lot (50), recherche de rencontre par nom de joueur, demandes de retrait d'une photo par le titulaire avec file admin et notifications, masquage immédiat si le demandeur est mineur. Parents écartés jusqu'à l'étape 17 par le propriétaire. Validée par le propriétaire le 2026-12-20 (PR 22).
- [ ] Avant ouverture — relire les textes des notifications de retrait avec le propriétaire ; essai d'un lot réel depuis l'app (TUS) avec un vrai JWT.
- [x] BCR Photos — [vente sans filigrane avec Stripe Connect](docs/bcr-photos-stripe.md) (demande du propriétaire, 2026-12-21). Migration 47 et fonction Edge `bcr-stripe` sur staging, mode test, photographes payeurs des frais Stripe, commission BCR 10 %. En attente de validation.
- [ ] BCR Photos — propriétaire : clé `sk_test_` dans les secrets Supabase staging, Connect activé en test, deux webhooks et leurs secrets (voir guide). Puis essai de bout en bout avec une carte de test.
- [x] BCR Photos — achat par un invité sur le site (migration 50, 2026-12-21, staging).
- [x] BCR Photos — attribution photo par photo dans un lot (migration 51), logo rouge plus visible sur les photos, contrôle serveur « photographes seulement » (2026-12-21, staging). En attente de validation.
- [ ] BCR Photos — site : grille d'attribution par photo avec `bcr_media_attribute_each_v1` ; retraiter les photos déjà publiées si le propriétaire veut le logo rouge partout.
- [ ] BCR Photos — app : écrans « Vendre mes photos », prix, achat et téléchargement ; pages de retour Stripe ; inscription dans Safari, pas dans une vue web.
- [x] BCR Photos — taxes incluses dans les tarifs de BCR ([guide](docs/taxes-bcr.md)), décision de JN du 2026-12-22. Reste : mention « taxes incluses » sur le site.
- [ ] BCR Photos — relire l'abonnement Pro avant un achat d'invité, pour garder 6 % après un renouvellement.
- [ ] BCR Photos — avant ventes réelles : validation juridique de la clause 7 et des conditions d'achat, Radar for Platforms, passage en live avec l'accord du propriétaire.
- [x] Suppression du compte (52) — en production le 2026-12-22 ([guide](docs/suppression-compte.md)).
- [ ] Suppression du compte — plus tard, avant la première échéance : purge des commandes payées et des contrats de photographe après six ans (durée approuvée par le propriétaire le 2026-12-22). Aucune purge automatique n'existe. Prévoir les originaux des photos vendues, les traces anonymes `bcr_app.users` et le déclencheur `preserve_acceptance`, qui interdit d'effacer une acceptation.
- [ ] Suites 47 et 50 — lire la commission dans les réglages au lieu d'attendre 10 %.
- [ ] Étape 17 — Consentement, autorisations parentales (droit de retrait et de demande pour la fiche sous tutelle) et modération.
- [ ] Étapes 18–20 — Abonnements, reprise des profils BCR existants, validation et documentation de lancement.

- [x] Site web d'administration — [Guide](docs/site-admin.md). `admin-web/`, migrations 38 (2FA obligatoire pour l'admin) et 39 (comptes, journal des actions, santé de la collecte) installées sur staging, `bcr-media` v3 (CORS). En attente de validation.
- [ ] Site admin — créer le compte Cloudflare (propriétaire), projet Pages (`admin-web`, branche `dev/backend`), application Access limitée aux courriels admin, puis `BCR_ADMIN_ORIGINS` dans les secrets de `bcr-media` ; essai de bout en bout avec 2FA et import d'une vraie vidéo.
- [x] Site admin — section Journal BCR branchée (2026-12-20, migration 44). Reste : aperçu des photos quand le service média sera hébergé.
- [ ] App iPhone — retirer les écrans d'administration (fil iPhone) ; côté serveur, ils sont déjà fermés aux sessions sans 2FA.
- [x] Live YouTube — migration 40, section Live du site et tableau `/overlay` pour OBS. En attente de validation.
- [ ] Live YouTube — essai réel avec OBS ; afficher la vidéo YouTube du live dans l'app (fil iPhone, `bcr_live_v1`).

- [x] Fluidité du backend (demande du propriétaire, 2026-12-21) — [guide](docs/fluidite-backend.md). Migration 49 installée sur staging : rapprochement des identités 23 s → 0,3 s, classements 3,5 fois plus rapides, réponses identiques. Validé par le propriétaire le 2026-12-21 (PR 44).
- [ ] Fluidité — production : même requête lente de `rapprocher()` ; à appliquer seulement avec l'accord du propriétaire. Mesurer la latence HTTP réelle et les index inutilisés une fois l'app en usage.

## Nouvelles demandes du 2026-12-17 (à planifier, rien de commencé)

Demandées par le propriétaire le 2026-12-17. Inscrites seulement : aucun développement autorisé sans son accord, étape par étape. Les points d'affichage relèvent de l'app ; le backend fournit les données. Regroupées selon ce qui se fait ensemble.

### Groupe A — Tournois et tableaux (draws) : à faire ensemble

Une même lecture des tableaux d'un tournoi sert les deux écrans.

- [ ] Fiche joueur — dans la liste des matchs, chaque tournoi est cliquable et ouvre sa fiche : tableaux (draws) et informations (dates, lieu, organisateur, épreuves).
- [ ] Onglet Tournois — afficher les tableaux du tournoi. S'il n'y en a pas encore, afficher « Voir le site Badminton Canada » avec le lien vers la page du tournoi sur tournamentsoftware.
- [x] Backend fait le 2026-12-20 : migration 37 installée et testée sur staging, `bcr_event_v1` et `bcr_event_draw_v1` ([guide](docs/tournois-tableaux.md)). En attente de validation.
- [x] Collecte en direct des tournois principaux (migration 43, staging) le 2026-12-20 : l'ABC 4 en cours est lu chaque minute, identités toutes les 5 minutes, statistiques toutes les 15 minutes. Validé par le propriétaire le 2026-12-20 (PR 31).
- [x] App iPhone : onglets « Principaux » (à gauche, par défaut) et « Tous », « Autres » retiré (demande du 2026-12-20, PR 32 fusionnée dans dev/frontend).
- [ ] App iPhone : rendre le tournoi et le tableau cliquables dans la fiche joueur, écran de tableau tour par tour, lien Badminton Canada si `has_draws` est faux.
- [x] Backend à prévoir : une RPC de fiche de tournoi (infos, épreuves, tableaux et tours à partir des matchs collectés, lien source). Vérifier ce que la collecte conserve déjà des tableaux et des tours avant d'étendre quoi que ce soit (rythme et permissions de la source).

### Groupe B — Rappel des tournois enregistrés à l'accueil : seul

- [x] Backend fait le 2026-12-20 (migration 46, [guide](docs/mes-tournois.md)) : bouton « J'y participe » choisi par le propriétaire, rappel par `bcr_home_events_v1`. Reste : écrans de l'app iPhone.
- [ ] Un tournoi enregistré par le joueur parce qu'il y participe apparaît comme rappel sur l'accueil à chaque connexion, jusqu'à la fin du tournoi. Réutiliser « les miens » de l'étape 15 et la boîte de réception de l'étape 14. À trancher : enregistrement manuel par le joueur ou inscriptions collectées (voir étape 15, avant ouverture).

### Groupe C — Texte du classement sur la carte de partage : seul, correction rapide

- [x] Backend fait le 2026-12-17 : migration 29 installée et testée sur staging, champ `headline` de `bcr_profile_card_v1` ([contrat](docs/etape-15-favoris.md)). En attente de validation.
- [ ] App iPhone : afficher `headline.label` et `headline.detail` sur la story à la place de « Rang BCR au Canada ».
- [x] La carte de partage doit décrire le vrai meilleur classement de chaque athlète, avec la bonne portée. Exemple : Yanqing est affiché « #1 aux Cabanes » alors qu'il s'agit de « #1 au Québec ». Retenir pour chaque joueur son meilleur rang parmi Canada, province, catégorie d'âge et club, et renvoyer un libellé clair (portée, discipline, catégorie). Vérifier d'abord d'où vient « aux Cabanes » (la RPC de l'étape 15 ne renvoie que des rangs Canada) : texte de l'app ou donnée du backend.

### Groupe D — Consentement photo : documentation, seul, avant toute inscription de photographe

- [ ] Corriger la contradiction : l'étape 6 et la décision du 2026-12-15 (DECISIONS.md) laissent entendre que la case du photographe suffit pour publier, alors que le contrat (clauses 3 et 6) dit l'inverse. La case prouve ce que le photographe a accepté, pas que la personne photographiée a consenti. Appliquer les règles de la CAI pour les mineurs (autorisation du parent ou tuteur, volonté du jeune). Revoir aussi la déclaration du photographe (« lorsque requis par la loi »). Le propriétaire confirme la règle retenue avant la réécriture ; elle sera appliquée aux étapes 16 et 17. Validation juridique toujours requise.

### Groupe E — « Le Journal BCR » mensuel : grand chantier, après l'étape 17

Dépend des classements (11), moments forts (13), notifications (14), carte de partage (15) et surtout du consentement et de la modération (17) : aucun joueur, mineur surtout, ne paraît sans consentement. À découper en sous-étapes, dans cet ordre :

- [ ] E1 — Fait le 2026-12-20 : parution programmée, compte à rebours et couverture fraîche (`bcr_journal_home_v1`). Notifications faites le 2026-12-20 (migration 45, accord du propriétaire). Reste : écrans de l'app. Rendez-vous : une édition par mois, parution le 1er à 19 h (heure de Montréal), compte à rebours sur l'accueil les jours avant (« Le Journal de décembre paraît dans 3 jours »), le soir même l'app s'ouvre sur la couverture. Notification à tous à la parution, et message spécial « Tu es dans le Journal de décembre » envoyé avant les autres aux joueurs qui y figurent.
- [x] E2 (backend et site admin, 2026-12-20, migration 44, [guide](docs/journal-bcr.md)) — sauf classements par club. Contenu généré automatiquement et figé à la parution : couverture (joueur ou moment du mois en pleine page, avec son highlight vidéo) ; classements du mois (élite, mais aussi par catégorie, province, club et âge) ; mentions (plus grande progression de cote, plus longue série de victoires, match le plus serré, retour du mois, première victoire, joueur le plus actif, etc.) ; highlights du mois. Relecture par l'administrateur avant parution.
- [ ] E3 — Fait le 2026-12-20 : `bcr_journal_personal_v1` (sauf rang dans son club). Reste : écran de l'app. Édition personnelle : une page par joueur, « Ton mois en chiffres » (matchs joués, progression, meilleur highlight, rang dans son club), même s'il n'est pas dans l'édition publique.
- [ ] E4 — Cartes partageables : chaque mention devient une carte format Story avec le logo BCR (« Joueur le plus actif de décembre — Club X »), partage Instagram en un geste (même mécanisme que l'étape 15).
- [ ] E5 — Votes du public pendant le mois : highlight du mois et joueur du mois, un vote par compte, résultat dévoilé dans le journal. Protéger contre les abus (étape 9).
- [ ] E6 — Fait le 2026-12-20 : `bcr_journal_archive_v1`, `bcr_journal_player_v1` (badge). Reste : écrans de l'app. Archive et trophée : chaque édition reste consultable ; « J'étais dans le Journal de mars 2027 » devient un badge permanent sur le profil.
- [ ] E7 — Commandites : « Le Journal BCR, présenté par [marque] », une page par commanditaire, couverture commanditée. Sur accord du propriétaire (aspect commercial et contrats).

## Travaux sportifs existants

- [x] P0 schema rehearsal, private grants, trigger and ID checks, source reconciliation, default query plan and profile performance in staging. See STATE.md.
- [x] Validated player statistics and exclusion tests in staging.
- [x] Glicko-2 v1 weekly replay, uncertainty and doubles tests.
- [x] Staging RPCs, ordered score snapshots, 15/21 scoring compatibility, access and contract tests.
- [ ] Run an authenticated HTTP smoke check with a staging user, then measure gateway latency. No user JWT available during SQL tests.
- [ ] Review supporting historical roster evidence before publication.
- [ ] Production rollout requires separate authorization. Retain the original archive.

## P1 • Data reliability

- [ ] Audit identity holds and local aliases. Keep the 172 historical cases and 31–30 exception quarantined until evidence resolves them. Retain manual decisions. Check candidates older than 14 days, missing IDs and source corrections.
- [ ] Check stale and failed tournament days, unsupported formats, missing courts and repeated versions. Add monitoring only when authorized. Measure actual freshness before changing polling or expanding permissions.
- [ ] Verify current national edition, rankings history and competition coverage. Identify stable event and bracket edges. Map discipline, phase, scoring format and time zone before comparing performances.

## P2 • After validation

- [ ] Calibrate weekly periods and doubles predictions on reviewed event holdouts before public rankings.
- [ ] Player-facing web/mobile, accounts, social and private features, tournament tools and live operations per PROJECT.md.

## Done

- [x] Classement BCR rempli sur staging avec les vrais matchs depuis septembre 2025 (docs/historique-ts.md). Reste : revue des 6 258 matchs aux identités incertaines, collecte continue, province par préfixe du numéro (décision), calibration.

- [x] Data inventory, isolated pilot, two baseline feeds and local read-only console.
- [x] Rolling identity registry, historical participation seed, match polling and reconciliation.
- [x] Historical scores uploaded and linked in private views. See P0 for remaining verification.
- [ ] App publique — pages de retour Stripe `/photographe/stripe/retour`, `/photographe/stripe/relancer` et `/photos/<id>?achat=ok|annule` (hors de ce dépôt ; comportement attendu décrit dans le [guide Stripe](docs/bcr-photos-stripe.md#pages-de-retour-sur-bcrappca)).
