# Étape 13/20 • Moments forts

La migration [20](../db/backend/20_highlights.sql) transforme un extrait vertical de l'[étape 12](etape-12-video.md) en « moment fort » : un type, une légende facultative, le tournoi, la rencontre et les joueurs concernés. Les moments forts s'affichent à l'accueil (quatre emplacements, le suivant en glissant vers le haut), sur la fiche joueur, la fiche de match et la fiche du tournoi. Installée sur le staging `tfhofsevbgrdeypryuqk` le 2026-12-16 (`bcr_highlights_v1`). Aucun changement en production, aucun cron, webhook, fournisseur ni coût.

## Décisions du propriétaire • 2026-12-16

Plan validé avec les cinq recommandations :

- **A. Attribution automatique** à partir du match tournamentsoftware lié à l'enregistrement : 1 à 4 joueurs, côtés A et B et ordre de la source conservés. L'administrateur corrige. Le titulaire d'une fiche peut retirer son nom ; une fois retiré, le nom ne peut plus être remis sur ce moment, même par l'administrateur. Aucune reconnaissance des visages.
- **B. Origine** : la future IA (clé de service, origine `system`) dépose des **candidats**, avec un score de confiance facultatif, que l'administrateur approuve ou écarte. Un moment créé par l'administrateur est approuvé directement. L'IA elle-même n'est pas construite.
- **C. Visibilité** : tout est prêt, mais les lectures publiques restent **vides** tant que le consentement à l'image (étape 17) n'existe pas. Seul l'administrateur voit la file et les aperçus (étape 12).
- **D. Types fixes et bilingues**, titre généré automatiquement, légende facultative.
- **E. Pas d'Instagram** dans cette étape : la publication automatique est gardée pour après l'étape 17, avec l'accord du propriétaire.

## Parcours

```
Extrait de l'étape 12 (queued ou ready)
   1. bcr_highlight_submit_v1        administrateur → approved   |  système (IA) → candidate
                                     joueurs repris de la rencontre de l'enregistrement
   2. bcr_admin_highlights_v1        file de l'administrateur (candidats, approuvés, écartés, suspendus)
   3. bcr_admin_highlight_review_v1  approve | discard | suspend | restore
      bcr_admin_highlight_edit_v1    type, légende, rencontre, joueurs (ou attribution automatique)
   4. bcr_highlights_v1 / bcr_highlight_v1 / lien bcr_highlight_url_v1
                                     diffusé si approuvé, non suspendu, extrait prêt ET consentement réuni
```

Un moment est **diffusable** quand il est approuvé, non suspendu, que son extrait est prêt (`ready`) et que `bcr_app.highlight_consented` l'accepte. Cette fonction renvoie toujours `false` aujourd'hui ; l'étape 17 la remplacera, à signature identique, par la vérification du consentement de chaque joueur attribué et de l'autorisation parentale d'un mineur. Rien d'autre n'aura à changer.

Un extrait dont la suppression est demandée (étape 12) disparaît aussitôt des lectures et de la file ; à la purge, son moment fort, ses joueurs, ses retraits et sa trace sont effacés avec lui.

## Attribution

- À la création, la rencontre est celle déclarée avec l'enregistrement (`p_day`, `p_match` de `bcr_video_recording_v1`), qui correspond à la clé `match` des fiches de match. Si le résultat est validé, ses places (`bcr_stats.seats_v1`) donnent les joueurs, dans l'ordre de la source. S'il n'est pas encore publié, le moment n'a aucun joueur ; l'administrateur relance l'attribution automatique plus tard (`p_players` absent).
- Correction par l'administrateur, en état complet : `p_kind`, `p_caption`, `p_day` + `p_match` (ou aucun), `p_players`.
  - `p_players` absent : attribution automatique depuis la rencontre.
  - `p_players` fourni : 0 à 4 identifiants BCR. Avec une rencontre, chacun doit avoir une place validée dans ce match (`match_mismatch`), son côté est repris. Sans rencontre, joueurs libres, sans côté.
  - La rencontre doit être validée dans le même tournoi (`match_unavailable`), sauf celle déclarée avec l'enregistrement.
  - Un homonyme n'est jamais choisi par le nom : seul l'identifiant BCR compte.
- Les fiches masquées (`player_settings.is_public = false`) ne sont jamais attribuées ni affichées.
- Chaque dépôt, correction effective, décision et retrait est tracé dans `bcr_app.highlight_log`. Une correction sans effet n'est pas tracée.

## Types

| Code | Français | English |
| --- | --- | --- |
| `winner` | Point gagnant | Winning shot |
| `rally` | Échange long | Long rally |
| `smash` | Smash | Smash |
| `save` | Sauvetage | Great save |
| `match_point` | Balle de match | Match point |
| `other` | Moment fort | Highlight |

Le titre est calculé à la lecture : `<type> · <côté A> – <côté B>` (partenaires séparés par « / »), ou les noms sans côté, ou le titre du tournoi s'il n'y a aucun joueur. Un changement de nom dans le registre se reflète donc partout. Légende : une ligne de 280 caractères au plus, espaces réduits, sans balise `<>` ni caractère de contrôle.

## Contrats

Transport : `POST /rest/v1/rpc/<nom>` avec la clé publiable ; `Authorization: Bearer <JWT>` pour l'administration et le retrait. Toutes les réponses sont des objets `{ ok, ... }` ; les erreurs portent `code` et `message.fr` / `message.en`.

### Lectures publiques (anon et authenticated)

#### `bcr_highlights_v1` — fil, fiche joueur, tournoi ou match

| Paramètre | Rôle |
| --- | --- |
| aucun filtre | fil de l'accueil |
| `p_player` | moments où figure la fiche (exclusif avec `p_event`) |
| `p_event`, puis `p_day`, puis `p_match` | tournoi, journée, match |
| `p_limit` | 1 à 20, 4 par défaut (les quatre emplacements de l'accueil) |
| `p_before`, `p_before_id` | curseur : recopier `next.before` et `next.before_id` de la page précédente |

Ordre : du plus récemment approuvé au plus ancien. Le curseur évite doublons et trous quand de nouveaux moments arrivent pendant le défilement.

```json
// bcr_highlights_v1({ "p_limit": 1 })   (une fois le consentement en place, étape 17)
{ "ok": true,
  "items": [ {
    "clip_id": "6f1c…",
    "kind": { "code": "smash", "fr": "Smash", "en": "Smash" },
    "title": { "fr": "Smash · Léa Roy / Zoé Gagnon – Ana Lima / Eva Côté",
               "en": "Smash · Léa Roy / Zoé Gagnon – Ana Lima / Eva Côté" },
    "caption": "Smash décisif",
    "duration_ms": 12000,
    "event": { "id": "…", "title": "ABC 3 - Laval 2026", "starts_on": "2026-12-12", "ends_on": "2026-12-13" },
    "day": "2026-12-12", "match": "off-ts-41",
    "players": [ { "id_bcr": "BCR-…", "name": "Léa Roy", "side": "A" }, … ],
    "published_at": "2026-12-16T15:02:11Z" } ],
  "next": { "before": "2026-12-16T15:02:11.123456+00:00", "before_id": "6f1c…" } }
```

Aujourd'hui, toujours `{ "ok": true, "items": [], "next": null }`. Refus : `invalid_input` (filtres incompatibles, curseur incomplet, limite hors bornes), `player_unavailable` (fiche inconnue ou masquée).

#### `bcr_highlight_v1` — un moment

`{ "p_clip": "<uuid>" }` → `{ ok: true, ...même carte que ci-dessus }`. Refus : `highlight_unavailable` (inconnu, candidat, écarté, suspendu, extrait pas prêt ou en suppression, consentement absent).

#### Lien vidéo — service média `POST /bcr_highlight_url_v1`

Corps `{ "p_clip": "<uuid>", "p_part": "clip" | "poster" }`, avec ou sans session. Le service appelle `bcr_highlight_access_v1`, vérifie que le chemin renvoyé est bien `<clip>/clip.mp4` ou `<clip>/poster.webp` dans `bcr-clips`, puis signe un lien de 60 s : `{ ok: true, url, expires_in: 60 }`. Statuts : 404 `highlight_unavailable`, 400 `invalid_input`, 429 `rate_limited` (plafond global invité `BCR_GUEST_URLS_PER_MINUTE`, partagé avec les photos), 503 `media_unavailable`. L'aperçu administrateur de l'étape 12 (`/bcr_video_url_v1`) reste fermé aux invités.

### Système (clé de service) et administrateur

| Fonction | Qui | Entrée | Réponse |
| --- | --- | --- | --- |
| `bcr_highlight_submit_v1` | administrateur, service | `p_clip`, `p_kind`, `p_caption` (facultatif), `p_confidence` (0 à 1, service seulement) | `clip_id`, `state` (`approved` ou `candidate`), `duplicate`, `players` (nombre attribué) |
| `bcr_admin_highlights_v1` | administrateur | `p_state` (`candidate` par défaut, `approved`, `discarded`, `suspended`, `all`), `p_limit` (1–50), `p_offset` | `items[]` : carte + `state`, `suspended`, `origin`, `confidence`, `clip_state`, `visible`, `waiting` (`clip`, `consent` ou `null`), `removed_players` |
| `bcr_admin_highlight_review_v1` | administrateur | `p_clip`, `p_action` (`approve`, `discard`, `suspend`, `restore`), `p_note` (facultative, 500 car.) | `state`, `suspended`, `visible` |
| `bcr_admin_highlight_edit_v1` | administrateur | `p_clip`, `p_kind`, `p_caption`, `p_day` + `p_match`, `p_players` | carte complète + `state`, `visible` |
| `bcr_highlight_untag_v1` | titulaire de la fiche (athlète) ou administrateur | `p_clip`, `p_player` | `removed: true` (répétable) |

Un second dépôt sur le même extrait renvoie le moment existant (`duplicate: true`) sans le modifier. Un écarté peut être approuvé plus tard ; écarter un approuvé lève aussi sa suspension. Suspendre et rétablir ne concernent qu'un approuvé.

Codes propres : `clip_unavailable`, `highlight_unavailable`, `player_unavailable`, `match_unavailable`, `match_mismatch`. Les autres (`role_denied`, `session_required`, `invalid_input`, `rate_limited`) sont ceux des étapes précédentes.

## Sécurité

- Quatre tables privées sous RLS, aucun droit client : `highlights`, `highlight_players`, `highlight_tag_blocks`, `highlight_log` (43 tables `bcr_app` sous RLS au total).
- L'administrateur est reconnu par son rôle en base (`usage_admin`), le système par la clé de service, comme à l'étape 12. Plafond de requêtes de l'administrateur partagé avec le service média (`media_rate`).
- Les lectures publiques ne renvoient ni l'origine, ni la confiance, ni l'état, ni l'auteur. La file et les journaux restent à l'administrateur.
- Le conteneur `bcr-clips` reste sans politique client : seul le service média signe, après la vérification de la base.
- Limite par adresse IP à prévoir à la passerelle avant ouverture, comme pour les autres lectures invitées.

## Tests

- **SQL** [20_highlights.sql](../db/tests/20_highlights.sql), en une transaction annulée sur le staging, d'abord dans la même transaction que la migration (avant installation), puis une version abrégée sur l'état installé. Fiches, tournois et rencontres fictifs propres au test (double et simple, homonymes) ; le compte réel et les données sportives du staging ne sont ni lus ni modifiés. Couvre : droits (invité, athlète, administrateur, service), entrées invalides, attribution automatique et ordre des côtés, rencontre pas encore publiée, extrait encore en file, candidats et confiance, approbation, écart, nouvelle approbation, suspension et rétablissement, corrections (match d'un autre tournoi, joueur hors du match, fiche inconnue, homonyme par identifiant, sans rencontre, retour automatique), trace sans doublon, retrait par le titulaire, refus d'un tiers et d'un invité, réattribution interdite, retrait par l'administrateur, lectures vides sans consentement, puis consentement simulé dans la transaction : fil, curseur sans doublon, fiche, tournoi, match, champs internes absents, liens, suppression et purge de l'extrait avec effacement en cascade, fonctions et tables protégées.
- **Retrait** [20_highlights.down.sql](../db/rollback/20_highlights.down.sql) exécuté puis annulé sur le staging installé : tout disparaît, l'étape 12 reste intacte. Refusé dès qu'un moment fort ou une trace existe.
- **Node** [media.test.mjs](../backend/media/media.test.mjs) : route `bcr_highlight_url_v1` pour un invité et une session, chemins incohérents refusés, aucun lien sans accord de la base, plafond invité partagé, aperçu administrateur toujours fermé aux invités. 37 tests Node réussis.

## Non vérifié

- Aucun vrai extrait ni vrai joueur : le rendu du titre avec de vrais noms et la qualité des extraits restent à voir sur un premier live.
- Aucun test HTTP réel : service média non hébergé.
- Le consentement (étape 17) est simulé dans les tests ; la vraie règle reste à écrire.
- La suite 19 complète n'a pas été rejouée : 20 n'ajoute qu'une clé étrangère en cascade vers `video_clips`, et le parcours de suppression et de purge de 19 est rejoué dans la suite 20.
