# BCR handoff • 2026-12-14

**Resume with TASKS.md P0.** No product development during this handoff. The historical linking migration committed in Supabase. The default combined player query timed out. Do not repeat the import.

## Production check at 17:46 UTC

Supabase BCR, project `lzqcugneykyvfzttbjdm`. Read-only counts change with ingestion.

| Object | Observed |
| --- | ---: |
| Current calendar / ABC rows | 182 / 886 |
| Registered / rolling active profiles | 3,626 / 3,626 |
| Participations including both sources | 29,650 |
| Observation versions / accepted incoming results | 3,653 / 1,629 |

All five cron jobs enabled and last executions reported succeeded. This does not imply all pages parsed. Check journees.etat, runs.state, observations and reception. Profiles can include unresolved duplicates across tournaments.

## Verified milestones

- Feed replays returned unchanged. Truncated ABC test preserved last valid data. Initial search with accents and inverted terms worked. Local Safari console tested for read-only browsing, filters, pagination, refresh and profile details. Its initial 757 ABC numbers and 181 tournaments are older counts.
- Offline collection had 8,367 ABC rows across 11 discontinuous editions, 2,005 national entries in five disciplines for week 50 of 2026, 3,375 contributions, 514 draws and 9,884 match/schedule records across 35 tournaments. This full dataset is not in Supabase.
- Activity seed covered 8,549 matches across 34 tournaments, including 15 scored retirements and 81 single-game records for activity only. 25,148 slots, 178 unresolved, 24,970 imported, 2,740 IDs. ID/name/count digest matched. Repeated run preserved IDs. Expiry test passed. One corrupted UTF-8 label corrected during seed import.
- September 12 Sherbrooke replay stayed at 445 observations. December 13 junior test found 154 records, 11 immediately accepted. First reconciliation added 105 profiles and 91 matches across events. Replay added zero. Missing numbers and conflicting identities remain possible.
- Private scores_lot1 holds 8,453 rows. Ordered player arrays agreed with participations for 8,280 eligible matches. 172 unresolved and one 31–30 game held aside. First slow transaction cancelled. Revised views committed after a transaction-local check with enable_nestloop off and a 12-second limit asserted 8,280 historical matches. Default-plan read-only aggregation with an 8-second limit returned an upstream timeout on Dec 14. Final combined totals and latency unverified.

## Not shipped

No complete historical coverage, national weekly refresh, real-time scoring, bracket graph, reliable delay estimates, notifications, accounts, private injury log, v2 statistics or Elo. Scheduled results are shared polling. The admin console does not expose the full active-player registry.

## Resume check • 2026-12-14

- Verified the target GitHub branch at `3b29204`. The attached chat workspace is empty; the sibling `bcr-console` directory is an empty Git scaffold on `main` with no remote. The Git CLI is blocked by the host's Xcode license prompt.
- Production Supabase MCP project `lzqcugneykyvfzttbjdm` was verified read-only: `transaction_read_only=on`, role `supabase_read_only_user`. No production writes were made.
- User reports staging MCP project `tfhofsevbgrdeypryuqk` configured, but no staging MCP tools are available in this session, so its project scope and write permissions could not be verified. No staging SQL, job changes or schema restore were run. Resume after staging tools become available; first disable cron jobs and external synchronization there.


## Backend session • 2026-12-14

- Created remote branch `dev/backend` from project branch commit `882d149`; the attached workspace has no local BCR worktree, and the Git CLI is blocked by the host Xcode license prompt.
- Production remains verified read-only from the Supabase MCP. Staging MCP tools are not present in this session although staging project `tfhofsevbgrdeypryuqk` was reported configured. No staging job/sync changes, SQL, or restore were performed. P0 remains pending staging access.
- Source-reviewed the current admin RPC and recorded its contract and the absence of a validated player-facing v2 API in `docs/backend-interface.md`. No database integrity, identity, ranking, sync, or performance validation was claimed.


## Staging check • 2026-12-14

- Staging MCP for project `tfhofsevbgrdeypryuqk` is now available. PostgreSQL 17.12 reports `transaction_read_only=off` and role `postgres`; this verifies write capability.
- The staging database currently has no BCR schemas/tables, no `cron` schema/job table, no `supabase_functions` webhook schema, and no database triggers referencing HTTP/webhook calls. `pg_cron`, `pg_net`, and `http` are available but not installed. No DB jobs or sync needed disabling before restore; the jobs file will be omitted from any rehearsal.
- Supabase platform-level Edge Function schedules could not be checked through the available database-only MCP tools. Therefore no schema restore was run. Production was not modified.


## Staging safety review • 2026-12-14

- The staging database MCP is write-enabled for project `tfhofsevbgrdeypryuqk`, PostgreSQL 17.12, role `postgres`. The database is a fresh Supabase baseline with no BCR schema/tables.
- Database checks found no `cron` schema/job table, `supabase_functions` webhook schema, HTTP/webhook database triggers, or BCR synchronization functions. `pg_cron`, `pg_net`, and `http` are available but not installed.
- Dashboard-level Edge Functions, non-database scheduled invocations and external webhook configuration could not be inspected: Safari accessibility access failed and only database MCP tools are exposed. No schema restore or staging write was performed. Production was not modified.


## Staging schema rehearsal and P0 checks • 2026-12-14

- Supabase Dashboard safety requirements were manually confirmed by the owner: no deployed Edge Functions, active Cron Jobs, Database Webhooks, or external GitHub Actions targeting staging. Database inspection also found no existing cron/webhook schema, jobs, or external triggers. Staging remains write-enabled; production remains read-only.
- Restored existing baseline dependencies with the `pg_cron` extension statement removed, then `db/snapshot-20261214/01_tables.sql` and `02_routines.sql`. Omitted `03_jobs.sql`. No data was imported. Staging structural check: 14 tables, 9 views, 14 routines, 1 expected trigger; no cron table or scheduler/network extensions installed.
- Staging `EXPLAIN` without ANALYZE succeeded. Since staging has no data, it is only structural evidence, not a representative performance measurement.
- Production read-only bounded aggregate succeeded only with transaction-local `enable_nestloop=off` and a 12-second limit. Historical: 8,280 matches / 24,284 player rows / 2,736 profiles / 12,142 wins and losses each. Live collection: 1,629 matches / 4,680 player rows / 1,075 profiles / 2,340 wins and losses each.
- Match integrity: zero invalid participant groups (all had 2 or 4 unique players, balanced sides) and zero exact overlaps by tournament/date/discipline/ordered-player signature. Historical staging states: 8,280 `ok`, 172 `identity`, one `score` exception; 5 pending live candidates older than 14 days.
- Live intake exclusions remain visible: observations include 983 identity holds, 548 generic review, 77 no-winner, 2 score-inconsistent, 116 special-status, 434 historical-overlap, and 33 duplicates; only 1,629 were integrated. Queue days: 24 ok, 28 empty/partial. These are counts, not adjudications.
- Default-plan production aggregate still timed out at 8 seconds. A one-profile `EXPLAIN ANALYZE` completed in 272.520 ms but materialized/scanned all 9,909 accepted matches (26,455 shared-buffer hits; external sort). Filter pushdown/performance remains unresolved; no global planner settings changed.
