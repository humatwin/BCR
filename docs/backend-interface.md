# BCR player API v1

Installed on staging only (2026-12-14). SQL contract tests run as authenticated and anon. HTTP routing and JWT login still need an end-to-end check with a staging user. The staging database has no permanent test records. The frontend can develop against the types below.

## Transport and access

Use the signed-in Supabase client for staging project `tfhofsevbgrdeypryuqk`. Send POST requests to `/rest/v1/rpc/<function>` as JSON with the staging publishable key in `apikey` and the user's access token in `Authorization: Bearer …`. Access requires the authenticated role. Each caller can read eligible sporting results by BCR ID. No account ownership claim is implied. No names, member numbers, local keys, review evidence or admin secrets are included. Keep service credentials out of the client.

```ts
const { data, error } = await supabase.rpc("bcr_player_stats_v1", {
  p_player: playerId,
  p_opponent: opponentId
})
```

Every request needs `p_player`, a canonical BCR- prefix plus lowercase UUID. Pass IDs from the registry, never derive them from names. Omit optional fields to accept defaults. Responses are single JSON objects. The snapshot is a UTC timestamp from the last committed analytics rebuild. Null means no snapshot has been published. Unknown and unrated IDs have the same empty response. No live polling is implied.

## bcr_player_stats_v1

Optional arguments are `p_discipline` (exact source label, up to 200 characters), `p_partner` and `p_opponent` (other BCR IDs), and `p_from`, `p_to` (inclusive Montréal dates YYYY-MM-DD). Filters intersect. Either opposing seat qualifies for a head-to-head result. A match counts once. Scores and points are from the requested player's perspective.

```ts
type StatsResponse = {
  player: string
  snapshot: string | null
  stats: {
    matches: number
    wins: number
    losses: number
    win_rate: number | null
    tournaments: number
    points_for: number
    points_against: number
    point_difference: number
    games_won: number
    games_lost: number
    deciders: number
    deciders_won: number
    first_day: string | null
    last_day: string | null
    winning_days: number
    best_winning_days: number
    recent_days: {jour: string, matches: number, wins: number}[]
    disciplines: {discipline: string, matches: number, wins: number}[]
    partners: {partner: string, matches: number, wins: number}[]
  }
}
```

Win rate is a fraction rounded to four decimal places. Show the sample count. Empty samples have zero counts, null dates and win rate, and empty lists. Recent form covers the last ten playing dates, newest first. Winning days counts consecutive undefeated playing dates in the filtered sample. Partners lists at most 20 by matches descending, then ID. Deciders are matches that reached game three.

## Paged reads

Both reads accept `p_limit` (default 25, range 1–100), `p_offset` (default 0, range 0–1000000), and `p_snapshot` (timestamp). Preserve the exact response timestamp including microseconds. Pass it with the returned next_offset on every subsequent request and retain the same filters. Null next_offset ends the list. A stale timestamp requires restarting from page one.

```ts
type Page<T> = {
  player: string
  snapshot: string | null
  next_offset: number | null
  items: T[]
}
```

### bcr_matches_v1

Optional `p_discipline` has the same meaning as above. The key is tournament UUID, day and match_key. Order is descending by this date, then tournament and match_key. Within-day order is for pagination only. The roster contains all A positions followed by all B positions. Each game is always [A, B]. Use side and one-based position_in_side to locate the player.

```ts
type Matches = Page<{
  day: string
  tournament: string
  match_key: string
  discipline: string
  source: "historique" | "collecte"
  side: "A" | "B"
  position_in_side: 1 | 2
  roster: string[]
  games: [number, number][]
  won: boolean
  partner: string | null
  opponents: string[]
}>
```

### bcr_ratings_v1

Required `p_pool` is singles or doubles, including mixed in doubles. Each row shows a Monday-based period with play, newest first. The open week may change. RD is the uncertainty at that period's update. Inactive weeks increase uncertainty before the next update and have no history row. Use an unrated state for an empty list. The 1500 prior is internal. Keep the BCR estimate separate from official rankings.

```ts
type Ratings = Page<{
  period_start: string
  rating: number
  rd: number
  volatility: number
  played: number
  total: number
}> & {pool: "singles" | "doubles", version: "bcr-glicko2-v1"}
```

Rating and RD have two decimal places of precision, volatility eight. Played is the number of matches for this period, total is cumulative.

## Errors and freshness

Handle invalid parameters (SQLSTATE 22023) as input errors, stale pages (PT409) by restarting, and authorization errors by checking the staging session. Empty lists are successful responses. Never substitute sample scores for absent results. These RPCs read the last successful owner rebuild. The owner must refresh after changes, including holds and historical corrections. No delivery SLA has been measured over HTTP.

## Eligibility

Statistics and ratings use the same accepted matches with matching numbered identities, verified rosters and scores consistent with one best-of-three format per match. Supported game targets are 15 (cap 21) and 21 (cap 30). An activity record alone never qualifies. See [decisions](../DECISIONS.md) and [database](../DATABASE.md).



## Separate legacy admin RPC

The legacy local admin console uses the following production interface. It is excluded from the staging restore.

- Method: `POST`
- Path: `/rest/v1/rpc/bcr_console`
- JSON request: `{ "device_key": "<paired device key>" }`
- Browser behavior: `fetch` with `cache: no-store` and a 16-second timeout.
- Authorization: the RPC hashes the supplied key with SHA-256 and checks it against an unexpired entry in `bcr_sync.console_devices`. Unknown or expired devices are rejected. The function is `SECURITY DEFINER`, has a restricted search path, and execution is granted to `anon`; pairing remains mandatory.

The returned JSON object currently contains:

| Key | Meaning |
| --- | --- |
| `time` | Server timestamp at response generation. |
| `today` | Current date in `America/Toronto`. |
| `abc` | Current ABC feed rows, with internal `search_key` omitted. |
| `ca` | Current Canadian tournament calendar rows, with `search_key` omitted. |
| `runs` | Up to 80 most recent feed runs, ordered newest first; includes `id`, `src`, `at_utc`, `state`, `n`, `version_id`, `reason`. |
| `versions` | Current feed version records. |
| `jobs` | Schedule and active flag for the Canada calendar and Québec ABC jobs. |
| `cron` | Up to 30 latest execution records for those two jobs. |

This is an operational admin interface. It exposes feed diagnostics, is keyed by a paired device secret, and is not suitable as a public player API. Do not put a device key in frontend application code or use this RPC for player-facing features.


## Connexion et rôles

Voir [le contrat Auth v1](etape-02-auth.md) pour l'invité, le compte confirmé, les rôles et la liaison vérifiée. Un identifiant reçu pour lire les statistiques sportives n'accorde aucun droit de modification de la fiche.

## Stockage des photos

[Les quatre routes média](etape-03-stockage.md) passent par le service Node. Transférer les octets directement à Storage avec la session utilisateur et la réservation. Demander le lien signé et la suppression au serveur. Aucune clé secrète dans le client. Ne pas activer le téléchargement avant disponibilité du rendu filigrané et des contrôles de publication.

## Analytique d'utilisation

Voir [mesures, consentement et contrats](etape-04-analytique.md). Ne pas envoyer de signal d'usage avant accord. Distinguer l'ouverture d'une interaction. Le suivi doit rester facultatif et ne jamais bloquer la navigation. Aucun secret de mesure technique dans l'application.

## Profils et revendication

Les [neuf RPC de l'étape 5](etape-05-profils.md) donnent un accès public limité au répertoire, à la fiche et à sa chronologie. Les trois RPC sportives détaillées de 04 conservent leurs permissions. Vérifier la révision avant toute modification. Le statut linked signale un lien déclaré et approved une revue manuelle. Ajouter la variante cover au service média.

## Photos et attribution

Les [huit RPC de l'étape 6](etape-06-photos.md) permettent au photographe de trouver un tournoi et une rencontre validée, d'attribuer une photo à un à quatre joueurs, de la publier et de suivre ses dépôts. La galerie d'une fiche est publique. Le titulaire retire son nom, l'administrateur suspend. Le service média exige désormais `p_sha256` pour les photos de photographe.

L'[étape 7](etape-07-traitement.md) ajoute le traitement des originaux avec le logo BCR, la vignette (`p_size:"thumb"` au service média), l'état `rejected` dans `bcr_my_media_v1` et le nom de crédit facultatif (`bcr_photographer_credit_v1`, plus exigé depuis 13). Les invités obtiennent un lien d'image publiée en appelant `POST /bcr_media_url_v1` sans en-tête `Authorization` (pas de téléchargement), ou la RPC `bcr_media_public_v1`.

L'[étape 16](etape-16-photographes.md) ajoute les séances de dépôt par tournoi (`bcr_photo_session_open_v1`, `bcr_photo_sessions_v1`, `bcr_photo_session_v1`), la réservation de 20 photos d'un appel par le service média (`POST /bcr_photo_session_reserve_v1`, un résultat et des paramètres TUS par photo), l'attribution et la publication en lot (`bcr_media_attribute_many_v1`, `bcr_media_publish_many_v1`) et la recherche de rencontre par nom de joueur (`bcr_event_matches_v2`). Le titulaire d'une fiche demande le retrait d'une photo entière avec `bcr_media_takedown_v1`, suit ou annule ses demandes (`bcr_my_takedowns_v1`, `bcr_media_takedown_withdraw_v1`) ; la console traite la file (`bcr_admin_takedowns_v1`, `bcr_admin_takedown_decide_v1`). `bcr_media_publish_v1` renvoie aussi `held` (vrai tant qu'une demande masque la photo).

## Matchs officiels

L'[étape 8](etape-08-matchs.md) ajoute la fiche d'un match (`bcr_match_v1`), classe chaque match en simple, double ou mixte (`kind`, `gender`, `age` ajoutés à `bcr_matches_v1`, `bcr_event_matches_v1` et à la chronologie) et ouvre ces lectures ainsi que `bcr_find_events_v1` aux invités. `bcr_player_stats_v1` et `bcr_ratings_v1` exigent toujours une session. Le titulaire d'une fiche signale une erreur avec `bcr_match_report_v1`. Aucun score n'est saisi par un joueur.

L'[étape 9](etape-09-fiabilite.md) ajoute l'état des matchs et de la collecte d'un tournoi (`bcr_event_status_v1`, `bcr_event_day_v1`, ouverts aux invités), `source_status` dans `bcr_match_v1` et `source` dans les signalements. Une association de fiche peut répondre `claim_locked` avec `retry_after`. Un compte suspendu reçoit `session_required` partout ; `bcr_account_suspension_v1` permet d'afficher la suspension.

L'[étape 10](etape-10-cotes.md) publie la cote v2 : trois disciplines (`singles`, `doubles`, `mixed`), moyenne d'équipe, statut provisoire sous 15 matchs et tournois reconnus seulement. Utiliser `bcr_ratings_v2` (champ `current` et `provisional`) ; `bcr_ratings_v1` reste disponible et inchangé. `bcr_profile_v1` et la chronologie passent à la v2 sans changement de signature.

L'[étape 11](etape-11-classements.md) ajoute les classements, ouverts aux invités : `bcr_rankings_v1` (liste `MS`, `WS`, `MD`, `WD` ou `XD`, portée Canada ou province, catégorie d'âge, `movement` par rapport à la semaine précédente), `bcr_ranking_filters_v1` (provinces et catégories disponibles) et `bcr_ranking_position_v1` (« Ma position » et raison d'une absence : provisoire, inactif, sexe à vérifier). Les listes `OM` et `OW` donnent le Général BCR. `bcr_national_rankings_v1` donne le classement national publié par Badminton Canada (rang, points, tournois, lien vers la fiche BCR quand il est sûr) et `bcr_ranking_position_v1` ajoute `national`. L'app n'affiche pas le classement ABC. Depuis la migration 42, MD, WD et XD classent des paires (`entry: "pair"`, `players` par item, `partner` dans « Ma position ») : voir [classements par paires](classements-paires.md).

## Shorts des lives

L'[étape 12](etape-12-video.md) ajoute la chaîne de montage des extraits verticaux, réservée pour l'instant à l'administrateur et au système. Aucune fonction n'est destinée aux joueurs ni aux invités : les « Moments forts » de l'accueil restent vides jusqu'aux étapes 13 et 17. Pour la console d'administration : `bcr_video_recording_v1`, `bcr_video_clip_v1`, `bcr_video_recording_close_v1`, `bcr_admin_video_recordings_v1`, `bcr_admin_video_clips_v1`, `bcr_admin_video_clip_delete_v1`, et l'aperçu signé par le service média (`POST /bcr_video_url_v1` avec `p_clip` et `p_part` `clip` ou `poster`, lien de 60 s). Toujours `visible: false`.

## Moments forts

L'[étape 13](etape-13-moments-forts.md) ajoute les moments forts. Pour l'app, ouverts aux invités : `bcr_highlights_v1` (accueil sans filtre, `p_player` pour la fiche, `p_event` + `p_day` + `p_match` pour le tournoi et le match, `p_limit` 4 par défaut, curseur `next.before` / `next.before_id` pour glisser vers le suivant), `bcr_highlight_v1` (un moment) et le lien signé du service média `POST /bcr_highlight_url_v1` (`p_clip`, `p_part` `clip` ou `poster`, 60 s). **Ces lectures restent vides jusqu'au consentement à l'image (étape 17)** : l'app garde ses emplacements « Moment fort à venir ». Pour la console : `bcr_highlight_submit_v1`, `bcr_admin_highlights_v1`, `bcr_admin_highlight_review_v1`, `bcr_admin_highlight_edit_v1` ; le titulaire d'une fiche retire son nom avec `bcr_highlight_untag_v1`.

## Notifications

L'[étape 14](etape-14-notifications.md) ajoute les notifications. Pour l'app, avec un compte : `bcr_notification_device_v1` (enregistre ou retire le jeton APNs de l'iPhone, `sandbox` ou `production`), `bcr_notification_settings_v1` et `bcr_notification_settings_set_v1` (push et courriel par catégorie `photo`, `highlight`, `rating`, `account` ; courriel coupé par défaut), `bcr_notifications_v1` (boîte de réception paginée avec `unread`) et `bcr_notifications_read_v1` (une notification ou toutes). La page de désabonnement appelle `bcr_notification_unsubscribe_v1` sans connexion. Le contenu d'un push contient `notification_id` et la cible pour ouvrir le bon écran. Les envois sont faits par le service média (`node server.mjs notify`) ; l'app ne les déclenche jamais.
