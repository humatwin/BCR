# BCR Canada

BCR serves active badminton players in Canada, initially Québec Élite ABC. One observed match per rolling year is enough. Complete national coverage is optional. Long-term goals include an independent brand, tournaments, prizes and broadcasting.

## Product boundary

- Current foundation — private data ingestion, identity registry, historical and recent scores, internal administration. Read STATE.md for evidence and limits.
- Requested product — Canadian and provincial rankings and progression, available match history, upcoming and ongoing tournaments, next match, court, estimated delay, interactive bracket, potential opponents, friends’ results and schedule alerts.
- Planned analytics — win rate, discipline and partner performance, head-to-head, recent form, streaks, point differential, deciding games and BCR Elo. Voluntary injury history is owner-only and separate from competition data. No medical data collected.
- Legacy reference — api/main.py is FastAPI with HTTPX, BeautifulSoup and partial one-hour caching. Includes national/provincial and ABC rankings, search, profiles, draws, news, media, Elo and predictions. Do not assume these routes use v2. The user selected a narrower product.

## Data flow

1. Badminton Canada calendar and Québec ABC HTML → Supabase PostgreSQL bcr_sync → versioned feeds, internal search and local admin/BCR.html via public.bcr_console.
2. Current calendar → bcr_actif.journees → daily tournament pages → versioned observations → identity checks → reception trigger → resultats and participations → rolling profiles.
3. Original offline collection → Node.js 24 SQLite → private CSV batches → lot, registre, participations and scores_lot1. Historical and incoming results meet in matchs_lies and matchs_joueurs. These views still require performance work.
4. docs/data contains the earlier model, inventory and isolated Sherbrooke pilot. db contains deployed baseline SQL and the later schema archive. tools/lot1 preserves offline scripts. No v2 public app deployment verified.

## Sources

- https://www.badminton.ca/tournaments/ — moving window, not an archive. Use tournament UUIDs.
- Badminton Québec season pages and circuit links are in tools/lot1/sources.csv. Individual ABC doubles ratings differ from Canadian pair rankings.
- https://badmintoncanada.tournamentsoftware.com/tournament/{uuid}/matches/{YYYYMMDD} — daily HTML, sometimes empty. Member IDs may appear on H2H links. Court, venue and start time can be missing. National ranking edition 55115 and categories 151–155 were a snapshot. Discover the current edition before future refreshes.

## Frontend foundation

The original web prototype was built under frontend/ as a responsive React + TypeScript web application using Vite. The local preview uses mock metadata by default. API contracts and a read-only client are kept separate from UI components; the existing FastAPI implementation is a legacy reference and some routes, including provincial rankings, are unsupported. The iPhone app is now the priority. See [the iOS guide](ios/README.md).

BCR APP connects the Canadian badminton community through claimable player profiles, sports results, ratings, photos and match highlights. The owner will validate one frontend step at a time. Account access, media handling and purchases require confirmed backend contracts.
