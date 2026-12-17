# Backend work queue • 2026-12-16

## Parcours commercial BCR APP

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
- [ ] Validation juridique du contrat et de la déclaration, harmonisation des clauses 2, 3 et 6, traduction anglaise.
- [x] Étape 7/20 — [Traitement et filigrane](docs/etape-07-traitement.md). Migrations 12 et 13 installées et testées en staging (logo BCR seul, vue invité). Validé par le propriétaire.
- [ ] Avant ouverture — héberger le service média, planifier `node server.mjs process`, contrôler visuellement le logo sur une photo réelle et limiter les liens invités par adresse IP à la passerelle. Galerie publique par photographe : écartée pour l'instant.
- [x] Étape 8/20 — [Matchs officiels](docs/etape-08-matchs.md). Migration 14 installée et testée en staging : simple, double, mixte, fiche de match publique, signalements. Validé par le propriétaire (commit 1892e7e).
- [ ] Avant ouverture — lire les libellés réels après une collecte et classer les restes, limiter les lectures invitées par adresse IP.
- [x] Étape 9/20 — [Fiabilité des résultats et anti-abus](docs/etape-09-fiabilite.md). Migration 15 installée et testée en staging : état des matchs et de la collecte, suivi des corrections, blocage des associations, alertes, suspension de compte, `rls_auto_enable` fermé. Validé par le propriétaire (commit 78891cb).
- [ ] Avant ouverture — limite par adresse IP à la passerelle (Cloudflare), suivi des matchs disparus de la source, mesure sur une vraie journée de collecte.
- [ ] Live amateur filmé par un abonné, pointage automatique simple par IA, section séparée sans cote : à placer dans les étapes vidéo et abonnement.
- [x] Étape 10/20 — [Cote BCR Glicko-2 v2](docs/etape-10-cotes.md). Migration 16 installée et testée en staging : simple, double et mixte séparés, moyenne d'équipe, provisoire sous 15 matchs, tournois Canada, ABC et RSEQ seulement. Validé par le propriétaire (PR 1, commit 8edd90f).
- [ ] Avant classements publics — lire les organisateurs réels après une collecte et trancher les tournois en attente, calibrer la moyenne d'équipe et le seuil de 15 sur de vrais tournois.
- [x] Étape 11/20 — [Classements BCR](docs/etape-11-classements.md). Migration 17 installée et testée en staging : simple et double par sexe, mixte, Canada, province et catégorie d'âge (pas de ville), provisoires et inactifs (12 mois) écartés, variation hebdomadaire, « Ma position ». Validée par le propriétaire le 2026-12-15.
- [ ] Avant classements publics — mesurer après la première collecte la part de sexes inconnus ou en conflit et les trancher, vérifier les catégories d'âge réelles, calibrer la cote (étape 10).
- [x] Étape 11 (suite) — Général BCR (`OM`/`OW`) et classement national Badminton Canada (migration 18, collecte et RPC `bcr_national_rankings_v1`) installés et testés en staging. Validée par le propriétaire le 2026-12-15.
- [ ] Classement national — première collecte réelle réussie depuis staging (annulée). Reste : mesurer les liens vers les fiches avec de vraies fiches, puis programmer la collecte hebdomadaire (proposition : mercredi 10 h UTC) avec l'accord du propriétaire.
- [x] Étape 12/20 — [Chaîne de montage des shorts](docs/etape-12-video.md). Migration 19 installée et testée en staging : file d'extraits, découpage vertical 9:16 avec fond flouté et logo, aperçu, reprises, effacement des sources sous 72 h. Validée par le propriétaire le 2026-12-15 (PR 5).
- [ ] Avant ouverture — essai sur un vrai enregistrement OBS, hébergement du service média, copie des enregistrements vers la machine de traitement, planification de `clips` et `sources`.
- [ ] Étape dédiée — IA qui choisit les meilleurs moments (projets libres repérés : TrackNetV3, badminton-pipeline-repro, BadmintonStudio, sous licence MIT ; éviter les modèles YOLO sous AGPL). Nécessite une vraie vidéo de match autorisée.
- [ ] Étape dédiée — lives : diffusion YouTube intégrée à l'app (direct dominant dans la fiche du tournoi, bandeau à l'accueil), habillage OBS avec noms tirés de tournamentsoftware et score saisi à la main, puis lives amateurs des abonnés.
- [x] Étape 13/20 — [Moments forts](docs/etape-13-moments-forts.md). Migration 20 installée et testée en staging : attribution automatique depuis le match, candidats de l'IA, décisions de l'administrateur, retrait par le titulaire, lectures publiques prêtes mais vides avant le consentement. Validée par le propriétaire (PR 9).
- [ ] Avant ouverture — remplacer `bcr_app.highlight_consented` à l'étape 17, vérifier le titre sur de vrais noms au premier live, limiter `bcr_highlight_url_v1` par adresse IP à la passerelle.
- [ ] Publication automatique sur Instagram : après l'étape 17, sur accord du propriétaire.
- [x] Étape 14/20 — [Notifications](docs/etape-14-notifications.md). Migration 21 installée et testée en staging : boîte de réception, préférences par catégorie, appareils iPhone, file d'envoi avec heures de silence, service APNs et courriel en journal. Validée par le propriétaire (PR 12).
- [ ] Avant ouverture — compte Apple Developer et clé .p8 APNs, essai sur un vrai iPhone ; fournisseur de courriel (Resend envisagé, sur accord) avec domaine authentifié et page de désabonnement ; planifier `notify` chaque minute, `notify-cleanup` chaque jour et `bcr_notify_ratings_v1` après chaque `bcr_stats.refresh_v1`.
- [ ] Étape 17 — appeler `bcr_app.notify_highlight` quand le consentement rend un moment fort visible.
- [ ] Plus tard — notifier les jalons de la migration 22 (`bcr_stats.milestones_v1`), sur accord du propriétaire.
- [x] Étape 15/20 — [Joueurs favoris et carte de partage](docs/etape-15-favoris.md). Migration 23 installée et testée en staging : favoris pour tout compte (500 au plus), liste pour « Trouve un joueur », tournois du joueur puis de ses favoris en tête (14 jours), carte publique pour le partage Instagram. Fil, J'aime et commentaires écartés par le propriétaire. Validée par le propriétaire le 2026-12-17 (PR 13).
- [ ] Avant ouverture — identifiant d'app Facebook (gratuit) côté app pour Instagram Stories ; page web publique si un lien de retour vers BCR est voulu dans la story ; collecte des inscriptions si les tournois doivent apparaître avant le premier match.
- [ ] Étape 16/20 — [Outils des photographes](docs/etape-16-photographes.md). Migration 28 installée et testée en staging : séances de dépôt par tournoi, réservation de 20 photos par appel, attribution et publication en lot (50), recherche de rencontre par nom de joueur, demandes de retrait d'une photo par le titulaire avec file admin et notifications, masquage immédiat si le demandeur est mineur. Parents écartés jusqu'à l'étape 17 par le propriétaire. En attente de validation.
- [ ] Avant ouverture — relire les textes des notifications de retrait avec le propriétaire ; essai d'un lot réel depuis l'app (TUS) avec un vrai JWT.
- [ ] Étape 17 — Consentement, autorisations parentales (droit de retrait et de demande pour la fiche sous tutelle) et modération.
- [ ] Étapes 18–20 — Abonnements, reprise des profils BCR existants, validation et documentation de lancement.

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

