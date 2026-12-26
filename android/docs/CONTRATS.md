# Contrats relevés dans le client iPhone

[Tableau des écrans](AUDIT.md) · [Demandes à l’équipe serveur](BESOINS-SERVEUR.md) · 26 décembre 2026

Le [client Swift](../../ios/BCR/Data/BCRClient.swift#L152) envoie des requêtes POST JSON à `/rest/v1/rpc/<fonction>`. Le catalogue PostgreSQL du seul projet **BCR-staging** a été consulté en lecture seule. Les 45 noms distincts trouvés dans les appels Swift ont chacun une entrée sur staging. Le rôle connecté a le droit SQL d’exécution sur les 45, le rôle invité sur 31. Un droit d’exécution ne garantit ni une réponse positive ni l’accès au contenu demandé. Ces contrôles portent sur les métadonnées, sans lecture de ligne métier par la requête d’inventaire. Aucun test d’écriture.

Les paramètres sont les noms déclarés dans le catalogue, y compris ceux que le client peut omettre. « Les deux » indique les rôles `anon` et `authenticated`. Les contrôles métier, les types des réponses, les performances et la fraîcheur des données n’ont pas été validés appel par appel. Pour les droits, voir aussi la [documentation Supabase](https://supabase.com/docs/guides/api/securing-your-api).

| Fonction | Paramètres déclarés | Droit d’exécution | Appels Swift au commit de référence |
|---|---|---|---|
| `bcr_accept_contract_v1` | `p_version`, `p_checked` | Compte | [Account.swift L281](../../ios/BCR/Data/Account.swift#L281) |
| `bcr_account_delete_v1` | — | Compte | [Account.swift L316](../../ios/BCR/Data/Account.swift#L316) |
| `bcr_add_role_v1` | `p_role` | Compte | [Account.swift L250](../../ios/BCR/Data/Account.swift#L250) |
| `bcr_analyst_access_v1` | `p_expected_user`, `p_report` | Compte | [AnalystAccess.swift L99](../../ios/BCR/Analyst/AnalystAccess.swift#L99) |
| `bcr_announcement_photo_v1` | `p_photo` | Les deux | [AnnouncementPhoto.swift L45](../../ios/BCR/Screens/AnnouncementPhoto.swift#L45) |
| `bcr_avatars_v1` | `p_players` | Les deux | [ProfileShare.swift L140](../../ios/BCR/Screens/ProfileShare.swift#L140), [Avatars.swift L50](../../ios/BCR/Data/Avatars.swift#L50) |
| `bcr_claim_profile_v1` | `p_name`, `p_member` | Compte | [Account.swift L270](../../ios/BCR/Data/Account.swift#L270) |
| `bcr_contract_v1` | — | Compte | [Account.swift L277](../../ios/BCR/Data/Account.swift#L277) |
| `bcr_elite_players_v1` | `p_players` | Les deux | [EliteDirectory.swift L42](../../ios/BCR/Data/EliteDirectory.swift#L42) |
| `bcr_event_day_v1` | `p_event`, `p_day`, `p_status`, `p_limit`, `p_offset` | Les deux | [EventDraws.swift L10](../../ios/BCR/Data/EventDraws.swift#L10) |
| `bcr_event_matches_v1` | `p_event`, `p_day`, `p_limit`, `p_offset` | Les deux | [EventDraws.swift L87](../../ios/BCR/Data/EventDraws.swift#L87) |
| `bcr_event_plan_set_v1` | `p_event`, `p_going` | Compte | [EventPlans.swift L68](../../ios/BCR/Data/EventPlans.swift#L68) |
| `bcr_event_plan_v1` | `p_event` | Compte | [EventPlans.swift L64](../../ios/BCR/Data/EventPlans.swift#L64) |
| `bcr_event_status_v1` | `p_event` | Les deux | [Stores.swift L412](../../ios/BCR/Data/Stores.swift#L412), [AnnouncementViews.swift L60](../../ios/BCR/Screens/AnnouncementViews.swift#L60) |
| `bcr_event_titles_v1` | `p_events` | Les deux | [Stores.swift L318](../../ios/BCR/Data/Stores.swift#L318) |
| `bcr_find_events_v3` | `p_query`, `p_scope`, `p_limit`, `p_offset` | Les deux | [Stores.swift L84](../../ios/BCR/Data/Stores.swift#L84) |
| `bcr_find_profiles_v1` | `p_query`, `p_limit`, `p_offset` | Les deux | [Stores.swift L146](../../ios/BCR/Data/Stores.swift#L146) |
| `bcr_head_to_head_v1` | `p_player`, `p_opponent`, `p_limit`, `p_offset` | Les deux | [HeadToHead.swift L125](../../ios/BCR/Data/HeadToHead.swift#L125), [HeadToHead.swift L154](../../ios/BCR/Data/HeadToHead.swift#L154) |
| `bcr_highlights_v1` | `p_player`, `p_event`, `p_day`, `p_match`, `p_limit`, `p_before`, `p_before_id` | Les deux | [HomeView.swift L173](../../ios/BCR/Screens/HomeView.swift#L173), [PlayerAlerts.swift L223](../../ios/BCR/Data/PlayerAlerts.swift#L223) |
| `bcr_home_announcements_v1` | `p_locale` | Les deux | [AnnouncementStores.swift L40](../../ios/BCR/Data/AnnouncementStores.swift#L40) |
| `bcr_home_events_v1` | — | Compte | [EventPlans.swift L101](../../ios/BCR/Data/EventPlans.swift#L101) |
| `bcr_journal_archive_v1` | `p_limit`, `p_offset` | Les deux | [JournalStore.swift L69](../../ios/BCR/Data/JournalStore.swift#L69) |
| `bcr_journal_edition_v1` | `p_month` | Les deux | [JournalStore.swift L63](../../ios/BCR/Data/JournalStore.swift#L63) |
| `bcr_journal_home_v1` | — | Les deux | [JournalStore.swift L31](../../ios/BCR/Data/JournalStore.swift#L31) |
| `bcr_journal_personal_v1` | `p_month`, `p_player` | Les deux | [JournalStore.swift L80](../../ios/BCR/Data/JournalStore.swift#L80) |
| `bcr_journal_player_v1` | `p_player` | Les deux | [JournalStore.swift L75](../../ios/BCR/Data/JournalStore.swift#L75) |
| `bcr_live_v1` | — | Les deux | [Live.swift L35](../../ios/BCR/Data/Live.swift#L35) |
| `bcr_match_v1` | `p_event`, `p_day`, `p_match` | Les deux | [Stores.swift L478](../../ios/BCR/Data/Stores.swift#L478) |
| `bcr_me_v1` | — | Les deux | [Account.swift L141](../../ios/BCR/Data/Account.swift#L141), [Account.swift L193](../../ios/BCR/Data/Account.swift#L193), [Account.swift L207](../../ios/BCR/Data/Account.swift#L207) |
| `bcr_national_rankings_v1` | `p_board`, `p_province`, `p_limit`, `p_offset`, `p_edition` | Les deux | [Stores.swift L639](../../ios/BCR/Data/Stores.swift#L639) |
| `bcr_onboard_v1` | `p_roles`, `p_locale`, `p_age`, `p_province`, `p_understood` | Compte | [Account.swift L226](../../ios/BCR/Data/Account.swift#L226) |
| `bcr_photo_offer_v1` | `p_media` | Les deux | [PhotoGallery.swift L220](../../ios/BCR/Screens/PhotoGallery.swift#L220) |
| `bcr_player_media_v1` | `p_player`, `p_limit`, `p_offset` | Les deux | [Stores.swift L331](../../ios/BCR/Data/Stores.swift#L331) |
| `bcr_player_milestones_v1` | `p_player`, `p_pool`, `p_limit`, `p_offset` | Les deux | [Stores.swift L264](../../ios/BCR/Data/Stores.swift#L264) |
| `bcr_profile_card_v1` | `p_player` | Les deux | [ProfileShare.swift L118](../../ios/BCR/Screens/ProfileShare.swift#L118) |
| `bcr_profile_timeline_v1` | `p_player`, `p_limit`, `p_offset`, `p_snapshot` | Les deux | [Stores.swift L365](../../ios/BCR/Data/Stores.swift#L365) |
| `bcr_profile_v1` | `p_player` | Les deux | [Stores.swift L207](../../ios/BCR/Data/Stores.swift#L207), [HeadToHead.swift L157](../../ios/BCR/Data/HeadToHead.swift#L157), [HeadToHead.swift L158](../../ios/BCR/Data/HeadToHead.swift#L158), [MyRating.swift L44](../../ios/BCR/Data/MyRating.swift#L44), [AboutMe.swift L122](../../ios/BCR/Data/AboutMe.swift#L122) |
| `bcr_ranking_filters_v1` | `p_board` | Les deux | [Stores.swift L523](../../ios/BCR/Data/Stores.swift#L523) |
| `bcr_ranking_position_v1` | `p_player` | Les deux | [MyRating.swift L45](../../ios/BCR/Data/MyRating.swift#L45) |
| `bcr_rankings_v1` | `p_board`, `p_scope`, `p_area`, `p_age`, `p_limit`, `p_offset`, `p_snapshot` | Les deux | [Stores.swift L565](../../ios/BCR/Data/Stores.swift#L565), [PlayerAlerts.swift L209](../../ios/BCR/Data/PlayerAlerts.swift#L209), [MyRating.swift L86](../../ios/BCR/Data/MyRating.swift#L86) |
| `bcr_set_avatar_v1` | `p_player`, `p_remove` | Compte | [Avatars.swift L120](../../ios/BCR/Data/Avatars.swift#L120), [Avatars.swift L127](../../ios/BCR/Data/Avatars.swift#L127) |
| `bcr_switch_role_v1` | `p_role` | Compte | [Account.swift L254](../../ios/BCR/Data/Account.swift#L254) |
| `bcr_track_event_v1` | `p_event`, `p_consent`, `p_guest`, `p_player`, `p_province`, `p_feature`, `p_ms`, `p_failed` | Les deux | [Usage.swift L50](../../ios/BCR/Data/Usage.swift#L50) |
| `bcr_update_profile_v1` | `p_player`, `p_patch`, `p_revision` | Compte | [AboutMe.swift L149](../../ios/BCR/Data/AboutMe.swift#L149) |
| `bcr_web_handoff_v1` | — | Compte | [PhotoGallery.swift L81](../../ios/BCR/Screens/PhotoGallery.swift#L81) |

Trois cas changent la lecture de ce total. `bcr_track_event_v1` est derrière un consentement que l’application réinitialise et dont l’interrupteur est retiré. `bcr_photo_offer_v1` est réservé au Debug. `bcr_analyst_access_v1` est un repli du module Analyste lorsque son service HTTPS n’est pas configuré. Aucun de ces trois noms ne démontre un besoin de la première version Android.

## Autres échanges

| Service | Chemin et effet observés dans les sources | Limite |
|---|---|---|
| [Auth](../../ios/BCR/Data/Auth.swift#L135) | POST sous `/auth/v1/` vers `signup`, `resend` de type signup, `token` avec mot de passe ou renouvellement, `recover`, `verify` de type recovery et `logout?scope=local`. PUT `user` avec session provisoire pour le nouveau mot de passe. | Aucun compte créé, aucune adresse utilisée pour tester un envoi. |
| [Avatar](../../ios/BCR/Data/Avatars.swift#L76) | POST avec remplacement ou DELETE vers `/storage/v1/object/bcr-avatars/<id_bcr>/avatar.jpg`. Lecture de l’image publique après obtention du chemin. | Publication et fichier sont deux opérations. Le retrait côté stockage peut échouer après retrait du lien. |
| [Aperçu](../../ios/BCR/Screens/PhotoGallery.swift#L23) | POST `bcr_media_url_v1` au service média ou à `/functions/v1/bcr-web/`, puis fichier signé dans `bcr-previews` du projet. | Signature unitaire, miniature et grande image distinctes. |
| [Vidéo](../../ios/BCR/Data/Highlights.swift#L18) | POST `bcr_highlight_url_v1` au service média ou à `/functions/v1/bcr-media/` en staging. Demande par extrait et par partie, affiche ou vidéo, puis téléchargement. | Validité annoncée de 60 s. Les signatures photo et vidéo sont des routes HTTPS, hors des 45 RPC. |
| [Studio](../../ios/BCR/Screens/PhotoGallery.swift#L64) | Ouverture de la page photographe avec code à usage unique dans le fragment, ou connexion web sans code. L’échange par `bcr-handoff` appartient au site. | Site non ouvert. L’origine Web configurée en staging ne prouve pas l’isolation de la destination. |
| [Liens sortants](../../ios/BCR/Design/ReportLink.swift) | Navigateur pour annonce HTTPS, tableaux et palmarès officiels par UUID, confidentialité, catalogue et support. Courriel proposé pour signalements. Le lecteur du direct intègre YouTube si on l’ouvre. | Aucun de ces parcours externes n’a été déclenché pendant les contrôles. |
| [Analyste](../../ios/BCR/Analyst/AnalystAccess.swift#L83) | POST `v1/access`, `v1/consume`, `v1/transaction` sous l’origine Analyste configurée. Achats iPhone par StoreKit. | Version 2, aucun achat réel, aucune transposition des reçus Apple. |

Le catalogue Edge de staging indique notamment `bcr-media`, `bcr-web` et `bcr-handoff` actifs. Ce constat ne teste aucune de leurs routes. Identifiants d’accès, adresses de comptes et URL signées sont exclus du document.

## Écarts entre serveur et interface

- Les [tableaux documentés sur dev/backend](https://github.com/humatwin/BCR/blob/dev/backend/docs/tournois-tableaux.md) utilisent `bcr_event_v1` et `bcr_event_draw_v1`. Les deux noms existent sur staging. Le client iPhone de cette révision utilise les journées et effectifs. La propriété `champions` du premier contrat mérite une vérification avant de demander une nouvelle lecture groupée.
- Les fonctions de favoris, de dispositifs de notification, de statistiques privées, d’examen de fiche ou de signalement de match existent dans le catalogue. La présence du contrat ne rend pas l’action disponible dans l’application. Les favoris iPhone sont locaux et les alertes observées sont locales.
- [ios/FONCTIONS.md](../../ios/FONCTIONS.md) reste utile pour l’historique. Ses décomptes, l’onglet « Autres » et la description du direct ne reflètent pas toutes les sources actuelles. Les chiffres de cet inventaire proviennent du Swift, recoupé avec staging.
