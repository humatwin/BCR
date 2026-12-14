# Backend interfaces

Status: source-reviewed from `admin/console.sql` and `admin/BCR.html` on 2026-12-14. No staging restore or live database contract test has been performed.

## Current integration boundary

There is no verified player-facing v2 API contract. The private schemas `bcr_sync` and `bcr_actif` are backend data structures, not a frontend contract. Keep client roles away from them. Player-facing screens should wait for a versioned backend API with explicit authentication, response shapes, freshness semantics and error handling.

## Existing internal admin RPC

The current local admin console calls:

- Method: `POST`
- Path: `/rest/v1/rpc/bcr_console`
- JSON request: `{ "device_key": "<paired device key>" }`
- Browser behavior: `Cache-Control: no-store`; 16-second request timeout.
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

## Backend data semantics for future API work

- Preserve BCR UUIDs as permanent player identifiers. Membership numbers remain text.
- Keep `bcr_actif.matchs_lies` as the accepted match union and `bcr_actif.matchs_joueurs` as its per-player expansion; these are private internal views pending P0 validation.
- Match sides and player positions are ordered data. Do not sort away side/place order in API responses.
- Exclude unresolved identities and unvalidated results from public statistics.
- Use Montréal civil dates for activity windows and UTC timestamps for operational events.
- Distinguish observed matches, scheduled slots, event registrations, participants, and validated results.

Before publishing a player-facing contract, finish P0 validation and specify endpoints, versioning, authentication, pagination, empty/error cases, latency targets, and exact JSON schemas in a separate reviewed change.
