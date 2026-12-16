# Étape 12/20 • Chaîne de montage des shorts

La migration [19](../db/backend/19_video_clips.sql) et le module [video.mjs](../backend/media/video.mjs) du service média transforment un passage d'un live en court extrait vertical, prêt pour les « Moments forts » de l'app, Instagram et les autres réseaux. Installée sur le staging `tfhofsevbgrdeypryuqk` le 2026-12-16 (`bcr_video_clips_v1`). Aucun changement en production, aucun cron, webhook ni fournisseur vidéo. Le service média n'est toujours pas déployé.

## Décisions du propriétaire • 2026-12-15

- **Diffusion des lives officiels sur YouTube**, lue dans l'app par le lecteur intégré de YouTube (gratuit). Les lives amateurs (abonnés) viendront dans une étape à part.
- **Les shorts ne sont jamais tirés de YouTube** : ses conditions d'utilisation interdisent de télécharger une vidéo pour la réutiliser. OBS enregistre une copie locale pendant le live ; c'est cette copie qui est découpée, puis effacée.
- **Noms des joueurs automatiques** (tirés de tournamentsoftware, sans reconnaissance des visages), **score saisi à la main** pendant le live. Ces deux éléments relèvent de l'habillage du live, pas de cette étape.
- **IA seulement pour choisir les meilleurs moments**, dans une étape dédiée après celle-ci. Elle utilisera la même file que l'administrateur (clé de service, origine `system`).
- Recommandations A à E acceptées : **fond flouté** pour garder tout le terrain, extraits de **5 à 60 secondes**, **logo BCR** comme sur les photos, demandes réservées au **système et à l'administrateur**, **aucun extrait visible** avant le consentement à l'image (étape 17).
- Publication automatique sur Instagram : plus tard (étapes 13–14), après le consentement à l'image.

## Parcours

```
Live YouTube ──(OBS enregistre aussi une copie)──▶ fichier local
   1. bcr_video_recording_v1      déclare l'enregistrement, renvoie son nom de fichier et son échéance (72 h)
   2. copie du fichier sous ce nom dans BCR_RECORDINGS_DIR, sur la machine du service
   3. bcr_video_clip_v1           demande un extrait (début, fin)  ← administrateur aujourd'hui, IA ensuite
   4. node server.mjs clips       découpe, dépose dans bcr-clips, atteste (bcr_video_ready_v1)
   5. bcr_video_recording_close_v1  plus de demande ; la source sera effacée dès que la file est vide
   6. node server.mjs sources     efface les sources terminées ou échues
```

La source n'entre jamais dans Storage ni en base. Seuls son identifiant, sa durée déclarée et son échéance sont connus de la base. Elle est effacée au plus tard **72 heures** après sa déclaration (réglable de 1 heure à 7 jours dans `video_limits`), même si des extraits restent en file : ceux-ci sont alors refusés (`source_expired`).

## Ce que fait le découpage

| Contrôle ou action | Détail |
| --- | --- |
| Lecture | ffprobe lit l'en-tête. Fichier illisible, sans image ou audio seul : refus `source_unreadable`. |
| Bon fichier | La durée réelle doit correspondre à la durée déclarée (écart ≤ 2 s ou 1 %), sinon `source_mismatch`. |
| Taille | Image source d'au moins 640×360 (ou 360×640), sinon `source_too_small`. |
| Plage | L'extrait doit tenir dans l'enregistrement, sinon `clip_out_of_range`. La base vérifie déjà 5 à 60 s. |
| Format | 1080×1920, 30 images/s, H.264 (profil high), son AAC stéréo 48 kHz, lecture progressive (`faststart`). |
| Cadrage | Image entière au centre, sans rognage. Le haut et le bas montrent la même image agrandie, floutée et légèrement assombrie. Une source déjà verticale remplit l'écran. |
| Logo | Le même logo BCR que sur les photos, en bas à droite, superposé à chaque image. Sans logo, aucun extrait (échec `watermark_unavailable`, nouvel essai). |
| Métadonnées | Aucune n'est recopiée : titre, commentaire, position, appareil, chapitres, encodeur. |
| Poids | Débit plafonné à 4 Mbit/s : environ 30 Mio au plus pour 60 s, sous le plafond de 50 Mio du conteneur. Au-delà : `output_too_large`. |
| Aperçu | Image du milieu de l'extrait, 540×960, WebP sous 1 Mio, logo déjà présent. |

Mesure locale sur une mire de synthèse 1280×720 : 6 secondes découpées en 2,9 s, extrait de 1,3 Mio, aperçu de 12 Kio. Un exemple d'aperçu est déposé dans les fichiers du projet (`etape-12/exemple-apercu-short-mire.png`, mire de couleurs, aucune personne filmée).

ffmpeg tourne sans shell, avec deux fils de calcul et un arrêt forcé après 10 minutes. Chaque extrait travaille dans un dossier temporaire effacé à la fin, même en cas d'erreur.

## File de traitement

La file est portée par `bcr_app.video_clips` (état `queued`). Aucun planificateur n'est activé.

1. `bcr_video_claim_v1` prend au plus 10 extraits avec `FOR UPDATE SKIP LOCKED` et un bail de 15 minutes. Deux machines ne découpent jamais le même extrait. Un enregistrement effacé ou échu n'est jamais pris.
2. Fichier pas encore copié : échec passager `source_unavailable`. À la cinquième tentative : refus `source_missing`.
3. Échec passager (`source_unavailable`, `storage_unavailable`, `watermark_unavailable`, `processing_error`) : `bcr_video_fail_v1`, nouvel essai après 2, 4, 8 puis 16 minutes. Après 5 tentatives, l'extrait reste en file avec `processing_failed: true` dans la liste de l'administrateur.
4. Succès : l'extrait et l'aperçu sont déposés dans `bcr-clips` (`<id>/clip.mp4`, `<id>/poster.webp`), puis `bcr_video_ready_v1` vérifie leur présence, leur type et leur poids. Une reprise réécrit les mêmes chemins. Si l'attestation échoue, les fichiers déposés sont retirés aussitôt.
5. Refus définitif : `bcr_video_reject_v1` après retrait des fichiers, vérifié par la base.
6. Une même plage demandée deux fois renvoie l'extrait existant (`duplicate: true`).

## Contrats

Toutes les réponses sont des objets JSON `{ ok, ... }`. Les erreurs ont un `code` et un `message` bilingue.

| Fonction | Qui | Entrée | Réponse |
| --- | --- | --- | --- |
| `bcr_video_recording_v1` | administrateur, service | `p_event` (UUID du tournoi), `p_container` (`mp4`, `mov`, `mkv`), `p_duration_ms`, `p_day` + `p_match` (facultatifs, ensemble), `p_court` (facultatif, 40 car.) | `recording_id`, `file`, `purge_after` |
| `bcr_video_recording_close_v1` | administrateur, service | `p_recording` | `closed_at` |
| `bcr_video_clip_v1` | administrateur, service | `p_recording`, `p_start_ms`, `p_end_ms` | `clip_id`, `state`, `duplicate` |
| `bcr_admin_video_recordings_v1` | administrateur | `p_limit` (1–50), `p_offset` | `items[]` : tournoi, match, terrain, fichier, état `open`/`closed`/`purged`, compteurs d'extraits |
| `bcr_admin_video_clips_v1` | administrateur | `p_recording` (facultatif), `p_limit`, `p_offset` | `items[]` : plage, état, tentatives, `processing_failed`, `rejected`, `bytes`, `visible: false` |
| `bcr_video_clip_access_v1` | administrateur | `p_clip`, `p_part` (`clip` ou `poster`) | chemin et durée du lien ; le service média le signe (route `bcr_video_url_v1`, 60 s) |
| `bcr_admin_video_clip_delete_v1` | administrateur | `p_clip`, `p_confirm` | `confirm_deletion` sans confirmation, puis `state: "deleting"` |
| `bcr_video_claim_v1`, `_fail_v1`, `_reject_v1`, `_ready_v1`, `_sources_due_v1`, `_source_purged_v1`, `_cleanup_v1`, `_clip_purge_v1` | service seul | — | file, effacement des sources, nettoyage |

Codes propres à l'étape : `event_unavailable`, `recording_unavailable`, `clip_length`, `clip_out_of_range`, `clip_quota`, `confirm_deletion`, `cleanup_pending`, et les raisons de refus ci-dessus. Les autres (`role_denied`, `invalid_input`, `rate_limited`) sont ceux des étapes précédentes.

Exemple, extrait de 12 s demandé par l'administrateur :

```json
// bcr_video_clip_v1({ "p_recording": "…", "p_start_ms": 734000, "p_end_ms": 746000 })
{ "ok": true, "clip_id": "6f1c…", "state": "queued", "duplicate": false }
// bcr_admin_video_clips_v1() une minute plus tard
{ "ok": true, "items": [ { "clip_id": "6f1c…", "start_ms": 734000, "end_ms": 746000, "state": "ready",
  "attempts": 1, "processing_failed": false, "bytes": 5840211, "visible": false } ] }
```

Service média (machine des enregistrements) : `BCR_RECORDINGS_DIR` (chemin absolu), `BCR_SUPABASE_URL`, `BCR_STORAGE_SECRET`. Commandes : `node server.mjs clips` (un lot), `node server.mjs sources` (effacement), `node server.mjs clips-cleanup` (suppressions demandées). Aucune n'est planifiée.

## Sécurité

- Trois tables privées sous RLS (39 tables `bcr_app` sous RLS au total), aucun droit client. Conteneur `bcr-clips` privé, sans politique client : seul le service dépose et signe.
- L'administrateur est reconnu par son rôle en base (`usage_admin`), jamais par le mode actif ou les métadonnées du jeton. Le système est reconnu par la clé de service.
- Un nom de fichier est toujours `<recording_id>.<mp4|mov|mkv>` et résolu à l'intérieur de `BCR_RECORDINGS_DIR` : une tâche ne peut lire ni effacer un autre fichier.
- Plafond global de 40 extraits en staging (`video_limits.max_clips`), réglable. Aucun quota commercial.
- Rien n'est publié. Le champ `visible` reste `false` jusqu'à l'étape 17 (consentement à l'image), puis 13 (moments forts dans l'app) et 14 (notifications).

## Tests

- **SQL** [19_video_clips.sql](../db/tests/19_video_clips.sql), en une transaction annulée sur le staging, avant et après l'installation : droits (invité, athlète, administrateur, service), entrées invalides, tournoi inconnu, plage hors durée, durée 5–60 s, doublon, plafond global, bail, reprise et attente croissante, abandon après 5 tentatives, attestation (absence, type, poids), refus avec fichier restant, aperçu, fermeture, sources échues jamais découpées, effacement et extraits expirés, suppression confirmée, nettoyage, fonctions et tables protégées. Aucune donnée conservée, `object_info` réel restauré.
- **Retrait** [19_video_clips.down.sql](../db/rollback/19_video_clips.down.sql) exécuté puis annulé sur le staging installé : tout disparaît, conteneur compris. Refusé dès qu'un enregistrement, un extrait ou un fichier existe.
- **Node** [video.test.mjs](../backend/media/video.test.mjs) sur de vraies vidéos de synthèse fabriquées par ffmpeg : format 1080×1920 H.264, durée à 150 ms près, son conservé, bords du terrain visibles, logo, fond uni, métadonnées absentes, `faststart`, source verticale, sept refus, service complet avec faux Supabase (dépôt, attestation, reprises, refus, fichiers orphelins retirés, chemins hors dossier refusés), effacement des sources et nettoyage. Route d'aperçu dans [media.test.mjs](../backend/media/media.test.mjs). 35 tests Node réussis.

## Non vérifié

- Aucun vrai match filmé : qualité d'image et poids réels à mesurer sur un enregistrement OBS.
- Service média non hébergé, aucune commande planifiée, aucun envoi réel vers Storage depuis le service.
- Copie du fichier OBS vers la machine du service : procédure à définir avec l'hébergement.
- La source d'un match de 2 heures en 1080p pèse plusieurs gigaoctets : l'espace disque de la machine de traitement est à prévoir.
