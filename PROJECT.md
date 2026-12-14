# BCR Canada

BCR serves active badminton players in Canada, initially Québec Élite ABC. One observed match per rolling year is enough. Complete national coverage is optional. Long-term goals include an independent brand, tournaments, prizes and broadcasting.

## Product boundary

- Current foundation — private data ingestion, identity registry, historical and recent scores, internal administration. Read STATE.md for evidence and limits.
- Requested product — Canadian and provincial rankings and progression, available match history, upcoming and ongoing tournaments, next match, court, estimated delay, interactive bracket, potential opponents, friends’ results and schedule alerts.
- Staging analytics — win rate, discipline and partner performance, head-to-head, recent form, streaks, point differential, deciding games and BCR Glicko-2. See [player RPCs](docs/backend-interface.md). Voluntary injury history is owner-only and separate from competition data. No medical data collected.
- Legacy reference — api/main.py is FastAPI with HTTPX, BeautifulSoup and partial one-hour caching. Includes national/provincial and ABC rankings, search, profiles, draws, news, media, Elo and predictions. Do not assume these routes use v2. The user selected a narrower product.

## Data flow

1. Badminton Canada calendar and Québec ABC HTML → Supabase PostgreSQL bcr_sync → versioned feeds, internal search and local admin/BCR.html via public.bcr_console.
2. Current calendar → bcr_actif.journees → daily tournament pages → versioned observations → identity checks → reception trigger → resultats and participations → rolling profiles.
3. Original offline collection → Node.js 24 SQLite → private CSV batches → lot, registre, participations and scores_lot1. Historical and incoming results meet in matchs_lies and matchs_joueurs. Staging uses indexed lookups and an owner-refreshed analytics snapshot.
4. docs/data contains the earlier model, inventory and isolated Sherbrooke pilot. db contains deployed baseline SQL and the later schema archive. tools/lot1 preserves offline scripts. No v2 public app deployment verified.

## Sources

- https://www.badminton.ca/tournaments/ — moving window, not an archive. Use tournament UUIDs.
- Badminton Québec season pages and circuit links are in tools/lot1/sources.csv. Individual ABC doubles ratings differ from Canadian pair rankings.
- https://badmintoncanada.tournamentsoftware.com/tournament/{uuid}/matches/{YYYYMMDD} — daily HTML, sometimes empty. Member IDs may appear on H2H links. Court, venue and start time can be missing. National ranking edition 55115 and categories 151–155 were a snapshot. Discover the current edition before future refreshes.

## BCR APP • Backend commercial

Les profils sportifs BCR existent indépendamment des comptes. Le volume à reprendre est le registre constaté lors de la migration, sans cible fixe de 1 000 comptes. Un compte peut cumuler les rôles athlète, parent, entraîneur, photographe et administrateur. Les invités restent sans compte. Un amateur doit s'inscrire et créer un profil pour enregistrer un match. Les droits de club et de tutelle requièrent une vérification distincte. Le rôle photographe repose sur une case d'acceptation du contrat, sans approbation administrative. Les médias, les moments forts, les abonnements et les interactions sociales restent des étapes ultérieures. Voir [étape 1](docs/etape-01-schema-central.md).
