# Fonctions du backend et leur place dans l'app iPhone

Mise à jour le 2026-12-16, d'après les droits d'exécution relevés sur le staging `tfhofsevbgrdeypryuqk` : 71 fonctions publiques `bcr_*`, dont 19 ouvertes aux invités, 26 pour les comptes, 17 pour l'administrateur et 7 internes. L'app n'appelle que le staging, avec la clé publiable, et le jeton de la session une fois connecté (Supabase Auth, courriel et mot de passe).

## Légende

- **Branchée** : l'app appelle la fonction et affiche sa réponse.
- **Bientôt** : une entrée visible existe, marquée « Bientôt ». La fonction exige un compte ou le service photo, que l'app n'a pas encore.
- **Couverte** : pas d'appel direct. Les mêmes données sont affichées par une autre fonction, indiquée dans la ligne.
- **Hors app** : outil d'administration web séparé, réservé au propriétaire (voir `frontend-ecrans.md`, section 4).
- **Interne** : service photo ou tâche planifiée, sans écran.

## Lectures ouvertes aux invités (17)

| Fonction | Écran et élément | État |
| --- | --- | --- |
| `bcr_find_events_v3` | Tournois · Tous, Principaux et Autres, recherche et 14 prochains jours (migration 26) | Branchée |
| `bcr_find_events_v1` | Remplacée par v3 dans l'app | Plus utilisée |
| `bcr_profile_card_v1` | Fiche joueur : bouton de partage en haut à droite, image story (étape 15) ; le classement en gros vient de `headline` (migration 29), la meilleure cote sans rang | Branchée |
| `bcr_event_status_v1` | Journées et état de la collecte du tournoi. Le titre dans Fiche joueur → Matchs ouvre la fiche du tournoi par UUID. | Branchée |
| `bcr_event_titles_v1` | Nom des tournois de la chronologie, Fiche joueur → Matchs, lus par lots de 100 (migration 60, en production) | Branchée |
| `bcr_event_day_v1` | Tournoi · Rencontres par tableau et par jour, finales des éditions passées | Branchée |
| `bcr_match_v1` | Match : joueurs, manches, gagnant, correction en cours | Branchée |
| `bcr_find_profiles_v1` | Joueurs : recherche (deux lettres minimum), les mieux cotés et les plus actifs d'abord, meilleure cote et tournois de l'année sur chaque ligne (migration 25) | Branchée |
| `bcr_profile_v1` | Fiche joueur : bandeau, lieu déclaré, bio, trois cotes avec leur division (`division`, `matches_to_division`), prochain palier de la discipline choisie. Aussi « Ta cote » sur l'accueil pour le titulaire connecté | Branchée |
| `bcr_profile_timeline_v1` | Fiche joueur : chronologie des matchs et des cotes, paginée ; lue par lots de 50 pour le bilan de l'année, la courbe de l'onglet Progression et l'effet de chaque semaine de tournoi | Branchée |
| `bcr_head_to_head_v1` | Fiche joueur, onglet H2H : adversaires rencontrés et bilan ; écran Face-à-face : victoires, taux de victoire en carrière, matchs l'un contre l'autre (migration 23) | Branchée |
| `bcr_head_to_head_v2` | Mêmes écrans, sur toutes les saisons depuis 2010 : dix adversaires les plus fréquents, recherche par nom (`p_query`), simple seulement (`p_kind`) | Branchée, en production depuis le 2026-12-31 : sans elle, ou sans `recent:true`, l'app garde v1 |
| `bcr_history_v1` | Fiche joueur → Matchs : une saison à la fois, menu des saisons, recherche par adversaire, partenaire ou tournoi | Branchée, en production depuis le 2026-12-31 : sans elle, ou sans `recent:true`, l'app garde la chronologie |
| `bcr_avatars_v1` | Photo de profil partout où un avatar s'affiche, lue par lots de 100 (migration 24) | Branchée |
| `bcr_elite_players_v1` | Noms en cristal des joueurs Élite dans les classements, la recherche et les matchs, lus par lots de 100 (migration 59, en production) | Branchée |
| `bcr_set_avatar_v1` | Ma fiche : toucher l'avatar, choisir, cadrer ou retirer sa photo de profil (après dépôt direct dans Storage) | Branchée |
| `bcr_player_milestones_v1` | Fiche joueur, onglet Progression : jalons de la discipline choisie (migration 22) | Branchée |
| `bcr_home_announcements_v1` | Accueil : carrousel « à la une », 10 annonces au plus dans la langue de l'app (`p_locale`), épinglées d'abord ; toucher une annonce ouvre son lien (page web dans le navigateur intégré, fiche joueur, tournoi). Liste vide ou sans réseau : les trois cartes BCR (migration 27) | Branchée |
| `bcr_journal_home_v1` | Accueil : carte du Journal BCR sous le carrousel. Compte à rebours rédigé par le serveur avant la parution, grande carte « Nouvelle édition » pendant 48 h (l'édition s'ouvre une fois d'office sur cet iPhone), puis une ligne vers la dernière édition. Rien sans édition. Lue aussi par l'alerte locale « Annonces et journal » (migration 44) | Branchée |
| `bcr_journal_edition_v1` | Édition du Journal : couverture (joueur, moment fort, légende), mentions par type, moments forts, classements figés (élite, puis provinces et âges repliés). Édition absente ou retirée : état vide (migration 44) | Branchée |
| `bcr_journal_archive_v1` | Journal → Toutes les éditions, par pages de 24 (migration 44) | Branchée |
| `bcr_journal_player_v1` | Fiche joueur : badges « Dans le Journal de novembre 2026 » sous l'en-tête, chacun ouvre l'édition ; aussi pour choisir le titre « Tu es dans le Journal » de l'alerte (migration 44) | Branchée |
| `bcr_journal_personal_v1` | Édition → « Ton mois en chiffres » pour la fiche associée : matchs, victoires-défaites, tournois, manches, cotes et variation, meilleur classement, meilleur moment fort (migration 44) | Branchée |
| `bcr_divisions_v1` | Échelle des divisions et nombre de joueurs par palier | Pas encore utilisée : la division arrive déjà avec la fiche, les classements et la position |
| `bcr_rankings_v1` | Classements, Cote BCR : Général hommes et femmes, puis les cinq disciplines. Podium, rangs, variation, province, nombre de matchs, écusson de division, pagination. Aussi « Joueurs de ton niveau » (sept lignes autour du titulaire) | Branchée |
| `bcr_national_rankings_v1` | Classements, Badminton Canada : cinq listes, filtre par province, rang, variation, joueur ou paire (lien vers la fiche si sûr), points, tournois, semaine de la source | Branchée (vide jusqu'à la première collecte) |
| `bcr_ranking_filters_v1` | Classements, Cote BCR : pastilles Canada / provinces et catégories d'âge (seulement les listes non vides) | Branchée |
| `bcr_ranking_position_v1` | Ligne « Toi » des classements et joueurs de même niveau pour le titulaire connecté. Sur la fiche joueur, Classement utilise désormais les divisions de `bcr_profile_v1`. | Branchée |
| `bcr_player_media_v1` | Fiche joueur : section « Photos », vignettes et grande version si BCR_PHOTO_URL est configurée, compteur sinon | Branchée |
| `bcr_me_v1` | Lancement et Ma fiche : invité ou compte, mode, fiche associée | Branchée |
| `bcr_track_event_v1` | Interrupteur « Statistiques d'utilisation » retiré des Réglages le 2026-12-20 : aucun signal envoyé, un accord déjà donné est effacé au lancement | Débranchée |
| `bcr_matches_v1` | Fiche joueur : chronologie | Couverte par `bcr_profile_timeline_v1`, qui donne aussi le nom du tournoi |
| `bcr_event_matches_v1` | Tournoi · Gagnants publics des finales validées, par catégorie | Branchée |
| `bcr_media_public_v1` | Appelée par le service photo pour signer le lien d'une image publiée | Couverte, interne au service photo |

## Fonctions du compte (26)

| Fonction | Écran et élément | État |
| --- | --- | --- |
| `bcr_home_events_v1` | Accueil : rangée « Mes tournois » en haut, un rappel par tournoi jusqu'à sa fin (« Dans 5 jours », « En cours, jour 2 ») ; toucher ouvre la fiche du tournoi. Rien pour un invité ou sans tournoi (migration 46) | Branchée |
| `bcr_event_plan_v1` | Fiche du tournoi à venir ou en cours : état du bouton « J'y participe » (migration 46) | Branchée |
| `bcr_event_plan_set_v1` | Fiche du tournoi : « J'y participe » ajoute ou retire le tournoi de Mes tournois (migration 46) | Branchée |
| `bcr_onboard_v1` | Accueil : après la première connexion, avec l'âge, la province et le rôle du mode | Branchée |
| `bcr_add_role_v1`, `bcr_switch_role_v1` | Accueil : choix du mode d'un compte existant (Réglages › Compte › « Changer de mode ») | Branchée |
| `bcr_roles_v1` | Couverte par `bcr_me_v1`, qui donne les rôles et le rôle actif | Couverte |
| `bcr_account_suspension_v1` | Ma fiche : bandeau de suspension, affiché seulement pour un compte suspendu | Bientôt, sans entrée tant qu'aucun compte n'est connecté |
| `bcr_claim_profile_v1` | Accueil, mode Joueur : « Associe ta fiche ». Ma fiche et fiche joueur : « Associer ma fiche » | Branchée |
| `bcr_request_profile_v1` | Ma fiche : « Demander un examen » | Bientôt |
| `bcr_amateur_create_v1` | Ma fiche : « Créer une fiche amateur » | Bientôt |
| `bcr_update_profile_v1` | Questionnaire « À propos » (migration 41) : après l'association de la fiche, puis dans Réglages ; affiché en lecture seule dans l'onglet Progression de la fiche. Âge (`birth_year`), ville, début (`playing_since`), idole, style de jeu | Branchée |
| `bcr_media_upload_v1`, `bcr_media_confirm_v1` (avatar, couverture) | Bannière seulement ; la photo de profil passe par `bcr_set_avatar_v1` | Bientôt |
| `bcr_player_stats_v1` | Ma fiche, Mes données : « Mes statistiques » | Bientôt |
| `bcr_ratings_v2`, `bcr_ratings_v1` | Ma fiche, Mes données : « Historique de ma cote » | Bientôt |
| `bcr_my_match_reports_v1`, `bcr_match_report_withdraw_v1` | Ma fiche, Mes données : « Mes signalements » | Bientôt |
| `bcr_media_untag_v1` | Ma fiche, Mes données : « Photos où je suis identifié » | Bientôt |
| `bcr_match_report_v1` | Match : « Signaler une erreur » | Bientôt |
| `bcr_contract_v1`, `bcr_accept_contract_v1` | Accueil, mode Photographe : lecture et signature du contrat (« non publié » sur le staging) | Branchée |
| `bcr_photo_session_open_v1`, `bcr_photo_session_reserve_v1`, `bcr_media_confirm_v1` | Studio web, envoi de séries | Préparé localement |
| `bcr_event_matches_v2`, `bcr_media_attribute_many_v1`, `bcr_media_publish_many_v1` | Studio web, recherche, attribution et publication ou retrait | Préparé localement |
| `bcr_photographer_credit_v1`, `bcr_media_delete_v1` | Crédit facultatif et suppression définitive | Non intégrés |
| `bcr_media_access_v1` | Appelée par le service photo avant de signer un lien (avatar, photos privées) | Couverte, interne au service photo |

## Administration (17), hors de l'app publique

| Fonction | Usage prévu dans l'outil d'administration | État |
| --- | --- | --- |
| `bcr_admin_profile_cases_v1`, `bcr_admin_review_profile_v1`, `bcr_admin_claim_alerts_v1` | Dossiers d'association de fiches et alertes | Hors app |
| `bcr_admin_account_suspend_v1`, `bcr_admin_account_suspensions_v1` | Suspensions de comptes | Hors app |
| `bcr_admin_match_reports_v1`, `bcr_admin_review_match_report_v1` | Signalements d'erreurs de match | Hors app |
| `bcr_admin_media_v1` | Modération des photos | Hors app |
| `bcr_admin_disciplines_v1`, `bcr_admin_set_discipline_v1` | Classement des tableaux (simple, double, mixte) | Hors app |
| `bcr_admin_rating_events_v1`, `bcr_admin_set_rating_event_v1` | Tournois reconnus pour la cote | Hors app |
| `bcr_admin_ranking_genders_v1`, `bcr_admin_set_ranking_gender_v1` | Sexe retenu pour les classements | Hors app |
| `bcr_admin_metrics_v1`, `bcr_admin_growth_v1`, `bcr_admin_retention_v1` | Usage, croissance, rétention | Hors app |
| `bcr_admin_announcements_v1`, `bcr_admin_announcement_save_v1`, `bcr_admin_announcement_state_v1` | Annonces de l'accueil : liste, formulaire FR/EN, publier, archiver (migration 27). Retirées de l'app le 2026-12-20, à reprendre dans le site d'administration | Hors app |
| `bcr_admin_announcement_log_v1` | Annonces : historique et relecture après un conflit de révision | Hors app |

## Internes (7), sans écran

`bcr_media_claim_v1`, `bcr_media_ready_v1`, `bcr_media_fail_v1`, `bcr_media_reject_v1`, `bcr_media_cleanup_v1`, `bcr_media_purge_v1` (traitement des photos par le service photo) et `bcr_usage_cleanup_v1` (purge de la mesure d'usage). Réservées au rôle serveur.

## Connexion (Supabase Auth, hors fonctions `bcr_*`)

| Appel | Écran | État |
| --- | --- | --- |
| `POST /auth/v1/signup` | Accueil : « Créer mon compte », après l'âge, la province et « J'ai compris » | Branchée (staging) |
| `POST /auth/v1/token` (mot de passe, renouvellement) | Accueil : « Me connecter » ; renouvellement automatique | Branchée (staging) |
| `POST /auth/v1/logout` | Réglages › Compte › Changer de compte ou Supprimer mes données | Branchée (staging) |
| `POST /auth/v1/recover`, `POST /auth/v1/verify` (`recovery`), `PUT /auth/v1/user` | Connexion : « Mot de passe oublié », code par courriel puis nouveau mot de passe | Branchée. Le modèle de courriel « recovery » doit contenir `{{ .Token }}` |
| `POST /auth/v1/resend` (`signup`) | Inscription : « Renvoyer le courriel » de confirmation, après 60 secondes. Une adresse déjà confirmée ne reçoit rien et répond pareil | Branchée |
| `POST /auth/v1/token` (`password`) | Inscription : au retour du courriel, connexion automatique avec le mot de passe gardé en mémoire (jamais écrit). Une seule tentative par retour, silencieuse si l'adresse n'est pas confirmée | À tester |

## Médias de l’accueil sur BCR-staging · 2026-12-18

| Écran | Contrat | État |
| --- | --- | --- |
| Accueil · Moments forts | `bcr_highlights_v1` et `bcr_highlight_url_v1` | Lecture invitée après attestation par un administrateur via `bcr_admin_highlight_publish_v1`. |
| Administration · Moments forts | `bcr_admin_video_recordings_v1`, `bcr_admin_video_clips_v1`, `bcr_highlight_submit_v1`, `bcr_admin_highlights_v1`, `bcr_admin_highlight_review_v1` | Retirée de l'app le 2026-12-20, à reprendre dans le site d'administration. |
| Annonces · Photo | `photo_jpeg` et `bcr_announcement_photo_v1` | Photo facultative distincte du lien. Enregistrement et relecture vérifiés sur iPhone. |

## Écrans sans fonction backend

| Écran | Ce qui manque | Affichage actuel |
| --- | --- | --- |
| Joueurs et fiche · Étoile de favori | Stockage sur cet iPhone, sans synchronisation | Liste distincte par compte et pour les invités. Réglages permet d’effacer les données locales. |
| Accueil : notification « En direct ». Tournois : section « En direct », étiquette sur la carte, direct dominant en tête de la fiche du tournoi, plein écran spectateur | Aucune fonction ne sert encore de diffusion en direct ; le fournisseur vidéo n'est pas choisi | Rien n'apparaît : jamais « En direct » sans diffusion réelle. Les écrans sont prêts et vérifiés avec un mode démo réservé au développement (`-BCRLiveDemo`) |

## Vérifications (2026-12-15, staging, rôle invité, transaction en lecture seule)

- `bcr_rankings_v1` (MS, Canada) et (WS, QC) : `ok`, `total` 0, `items` vides, règles 15 matchs et 12 mois. Liste `ZZ` : `invalid_input`. Page 2 avec un instantané périmé : `conflict`.
- `bcr_ranking_filters_v1` : `provinces` et `ages` vides.
- `bcr_rankings_v1` (OM, Général messieurs) : `ok`, liste vide. `bcr_national_rankings_v1` (MS ; MD au Québec) : `ok`, `edition` nulle, liste vide ; liste `OM` refusée (`invalid_input`) ; page 2 d'une édition périmée : `conflict`.
- `bcr_ranking_position_v1` et `bcr_player_media_v1` sur une fiche inconnue : `player_unavailable` et `unavailable`.
- `bcr_event_matches_v1` sur un tournoi inconnu : `items` vides.
- `bcr_track_event_v1` sans accord : `{"ok":true,"tracked":false}`, rien d'écrit.
- La base de staging est vide (aucun tournoi, aucune fiche) : les écrans branchés montrent leurs états vides.
