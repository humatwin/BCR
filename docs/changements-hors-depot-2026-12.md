# Changements faits hors dépôt (17 au 19 décembre 2026)

Le propriétaire a fait évoluer BCR-staging avec un autre assistant entre le 17 et le 19 décembre 2026, sans commit GitHub. Le 2026-12-20, il a demandé de les rendre officiels tels quels. Ce document les rattache au dépôt. Aucun comportement n'a été modifié pendant le rapatriement.

## Provenance et contrôle

Chaque fichier `db/backend/31` à `36` contient, sous la ligne `-- ---- SQL appliqué ----`, le SQL enregistré dans `supabase_migrations.schema_migrations` sur staging, identique à l'octet près. `node --test db/tests/31_36_integrity.test.mjs` vérifie les empreintes md5 (9 tests). [31_36_staging_check.sql](../db/tests/31_36_staging_check.sql) contrôle staging en lecture seule (15 contrôles : empreintes des fonctions, droits, RLS, schéma privé fermé, tâche cron). Le 2026-12-20, les deux sont réussis.

| N° | Fichier | Nom sur staging | Appliquée (UTC) |
| --- | --- | --- | --- |
| 31 | [31_claim_abc_order.sql](../db/backend/31_claim_abc_order.sql) | `bcr_claim_abc_order_v1` | 2026-12-17 03:35 |
| 32 | [32_analyst_access.sql](../db/backend/32_analyst_access.sql) | `bcr_analyst_access_v1` | 2026-12-17 03:37 |
| 33 | [33_announcement_photos.sql](../db/backend/33_announcement_photos.sql) | `bcr_announcement_photos` | 2026-12-18 16:40 |
| 34 | [34_highlight_publish.sql](../db/backend/34_highlight_publish.sql) | `bcr_highlight_publish` | 2026-12-18 16:55 |
| 35 | [35_highlight_update.sql](../db/backend/35_highlight_update.sql) | `bcr_highlight_update` | 2026-12-18 17:00 |
| 36 | [36_staging_cron_upcoming.sql](../db/backend/36_staging_cron_upcoming.sql) | `enable_cron_for_staging_upcoming_events` | 2026-12-19 02:31 |
| — | [supabase/functions/bcr-media](../supabase/functions/bcr-media/index.ts) | fonction Edge `bcr-media`, version 2 (version 3 le 2026-12-20 : CORS du site admin ; version 4 le 2026-12-20 : origine du site Cloudflare permise, voir [site admin](site-admin.md)) | 2026-12-18 16:46 |

Ordre d'installation : 31 exige la fonction de liaison telle qu'après 30 (PR 23, plusieurs administrateurs). 33 suit 27. 34 et 35 suivent 19 et 20. La tâche de 36 appelle `bcr_sync.upcoming_refresh` de 26 (PR 16). Les migrations 22, 24 à 26, 28 et 30 sont installées sur staging mais restent dans des PR ouvertes.

## 31 • Liaison d'une fiche, ordre ABC

ABC publie « Nom, Prénom » alors que le registre attend « Prénom Nom ». Avant 31, un athlète au nom exact recevait `name_conflict`. Désormais, un nom ABC avec une seule virgule et deux parties non vides est remis dans l'ordre « Prénom Nom » avant la comparaison. Aucun tri approximatif des mots. Plusieurs virgules restent un conflit. Signature, droits, verrous et blocage après échecs inchangés.

## 32 • Offre analyste

L'offre analyste est un service payant d'analyse d'une partie par IA (décision du propriétaire, 2026-12-20). 32 n'en installe que le contrôle d'accès : un compte a droit à un rapport d'essai gratuit, et peut relancer ce même rapport sans frais. Un administrateur dont le courriel haché figure dans `exempt_email_hash` est illimité. Le paramètre `p_expected_user` empêche de consommer l'essai d'un autre compte après une reconnexion. Table privée `bcr_app.analyst_accounts` (compte, rapport d'essai, empreinte du courriel exempté) sous RLS, sans droit client. RPC `bcr_analyst_access_v1(p_expected_user, p_report)` pour les sessions, qui renvoie `unlimited`, `free` et `allowed`.

Pas encore fait : aucun appel à un modèle d'IA, aucun paiement, aucun rapport stocké. Brancher un fournisseur d'IA ou de paiement entraîne un coût et demande l'accord du propriétaire.

## 33 • Photo des annonces

L'administrateur peut joindre un JPEG de couverture de 64 octets à 300 Ko (`photo_jpeg` en base64 dans `bcr_admin_announcement_save_v1`, `null` pour l'enlever). L'image est stockée dans la ligne de l'annonce, avec la même révision que le texte. Les listes et l'historique ne portent que `photo_id`, une référence opaque qui change à chaque nouvelle photo. `bcr_announcement_photo_v1(p_photo)` (invités et sessions) renvoie `{ok, jpeg}` seulement si l'annonce est en ligne, ou à un administrateur. Aucun lien public permanent.

## 34 et 35 • Publication des moments forts

Décision du propriétaire (2026-12-20) : un administrateur peut publier un moment fort. `bcr_admin_highlight_publish_v1(p_clip, p_rights_confirmed)` exige `p_rights_confirmed = true`, un moment approuvé, non suspendu et un extrait prêt. L'appel enregistre qui a attesté les droits et quand, puis journalise l'approbation. `bcr_app.highlight_consented`, qui renvoyait toujours faux depuis 20, est vrai quand une attestation postérieure à la dernière approbation existe. Une nouvelle approbation demande donc une nouvelle attestation. Le consentement par joueur et l'autorisation parentale de l'étape 17 viendront compléter cette règle.

`bcr_admin_highlight_update_v1` ne change que le type et la légende. Il refuse avec `highlight_changed` si la version lue a changé entre-temps. Rencontre, joueurs et droits restent intacts.

## 36 • Tâche quotidienne sur staging

`pg_cron` est activé sur staging. La tâche `bcr-staging-upcoming-14d` lance `bcr_sync.upcoming_refresh(14)` chaque jour à 10 h 40 UTC (5 h 40 à Montréal en hiver) : lecture du calendrier public tournamentsoftware des 14 prochains jours, au plus 40 requêtes espacées d'une seconde. La planification avait été faite à part ; le fichier 36 la reproduit sans doublon. Exception validée par le propriétaire le 2026-12-20 à la règle « aucun cron sur staging ». Rien en production.

## Fonction Edge bcr-media

Service vidéo de staging. Il refuse de démarrer hors du projet staging. Routes : `bcr_admin_video_import_v1` (import par un administrateur d'un extrait MP4 de 5 à 60 s, 32 Mo au plus, précédé d'une affiche JPEG convertie en WebP), `bcr_video_url_v1`, `bcr_highlight_url_v1` (invités) et `bcr_admin_video_remove_v1`. Les liens signés expirent après 60 s. La vérification JWT de la plateforme est désactivée : la fonction exige elle-même un jeton `Bearer`, sauf pour la route invitée, et les droits viennent des RPC appelées avec ce jeton. La clé serveur ne sert qu'à écrire, signer et finaliser un extrait déjà autorisé. Le service Node de `backend/media` reste la référence pour les photos.

## Retraits

[31](../db/rollback/31_claim_abc_order.down.sql) rétablit la liaison de 15. [32](../db/rollback/32_analyst_access.down.sql), [33](../db/rollback/33_announcement_photos.down.sql) et [34](../db/rollback/34_highlight_publish.down.sql) refusent le retrait dès qu'il existe des données (compte analyste, photo, attestation). [35](../db/rollback/35_highlight_update.down.sql) retire la fonction. [36](../db/rollback/36_staging_cron_upcoming.down.sql) retire la tâche, puis `pg_cron` s'il ne reste aucune tâche. Ces retraits n'ont pas été rejoués.

## État de staging au 2026-12-20

2 comptes, tous deux administrateurs, 1 compte analyste, 1 annonce publiée sans photo, 0 moment fort, 0 extrait vidéo, 1 objet dans `bcr-avatars`. La tâche cron a réussi une fois, le 2026-12-19 à 10 h 40 UTC. Production inchangée.

## Non vérifié

Aucune suite comportementale en transaction annulée pour 31 à 35. Aucun appel HTTP réel à `bcr-media` ni import vidéo réel. Retraits non rejoués. Côté app : affichage de la photo d'annonce, écran de publication et d'édition des moments forts, offre analyste.
