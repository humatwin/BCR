# Work queue

Handoff only. Await direction before new development.

## P0 • Resume here

- [ ] Investigate the default-plan timeout on bcr_actif.matchs_joueurs. Start with EXPLAIN without ANALYZE in staging, check cardinality and join plans against matchs_lies. The previous transaction disabled nested loops locally. Do not change global settings. Run the bounded check in DATABASE.md. Confirm 8,280 historical keys, balanced winner/loser counts, 2 or 4 unique participants per match and no overlap with incoming records. Compare live intake separately and explain exclusions. Verify individual profile latency.
- [ ] Rehearse the schema snapshot in a disposable database with jobs disabled. Confirm dependencies, grants, triggers and restored IDs. Compare with live definitions before any migration. There is no verified clean rebuild yet.

## P1 • Data reliability

- [ ] Audit identity holds and local aliases. Keep the 172 historical cases and 31–30 exception quarantined until evidence resolves them. Retain manual decisions. Check candidates older than 14 days, missing IDs and source corrections.
- [ ] Check stale and failed tournament days, unsupported formats, missing courts and repeated versions. Add monitoring only when authorized. Measure actual freshness before changing polling or expanding permissions.
- [ ] Verify current national edition, rankings history and competition coverage. Identify stable event and bracket edges. Map discipline, phase, scoring format and time zone before comparing performances.

## P2 • After validation

- [ ] Player statistics and H2H, then Elo. Define eligible events, doubles rules, small samples and same-day ordering before implementation.
- [ ] Player-facing web/mobile, accounts, social and private features, tournament tools and live operations per PROJECT.md.

## Done

- [x] Data inventory, isolated pilot, two baseline feeds and local read-only console.
- [x] Rolling identity registry, historical participation seed, match polling and reconciliation.
- [x] Historical scores uploaded and linked in private views. See P0 for remaining verification.

## Resume check • 2026-12-14

P0 remains open. Production project `lzqcugneykyvfzttbjdm` was verified read-only (`transaction_read_only=on`, role `supabase_read_only_user`). The user reports staging project `tfhofsevbgrdeypryuqk` configured, but its MCP tools are not available in this session, so write access cannot be verified. No production writes or staging queries/restores were performed. Once staging tools are available, verify write access, disable all staging cron jobs and external synchronization, then proceed with the P0 staging `EXPLAIN` and isolated snapshot rehearsal.


## Backend session • 2026-12-14

- [x] Create `dev/backend` from the latest project commit (`882d149`).
- [x] Document the existing internal admin RPC and frontend integration boundary in `docs/backend-interface.md`; no player-facing v2 API is verified.
- [ ] P0 remains blocked: staging MCP tools are absent from this session. Do not restore until staging scheduled jobs and external synchronization are disabled and verified.


## Staging check • 2026-12-14

Staging write access verified (PostgreSQL 17.12, role `postgres`, `transaction_read_only=off`). Its database is a fresh Supabase baseline with no BCR tables, cron job schema, webhook schema, or HTTP/webhook triggers; relevant extensions are not installed. No DB jobs/sync needed disabling, and no restore was run. Platform-level Edge Function schedules remain unverified with the current database-only staging tools, so the P0 restore stays blocked until that check is available.


## Staging safety blocker • 2026-12-14

P0 restore remains paused. Database-level staging inventory is clear (no cron schema/jobs, webhook schema/triggers, or BCR sync objects), but dashboard-level Edge Functions and any external scheduler/webhook configuration remain unverified. Manually verify project `tfhofsevbgrdeypryuqk` in Supabase Dashboard: (1) Edge Functions—no deployed function has a schedule or external synchronization; (2) Database → Cron Jobs—no active job; (3) Database → Webhooks—none enabled; (4) any external scheduler targeting staging is paused. Then report the result so the schema restore can proceed with `03_jobs.sql` omitted. No staging restore has run.


## Staging restore and P0 evidence • 2026-12-14

- [x] Restore schema into staging from existing baseline dependencies (with `pg_cron` omitted), `01_tables.sql`, and `02_routines.sql`; omit `03_jobs.sql`. No data imported; no scheduler/network extensions installed.
- [x] Verify P0 integrity counts read-only on production: historical 8,280 matches, balanced wins/losses, 0 invalid 2/4-player groups, 0 exact historical/live overlaps. Live intake is 1,629 accepted; exclusions remain quarantined as reported in STATE.md.
- [ ] P0 performance remains open: default aggregate timed out at 8s; single-player query took 272.520 ms and scanned all 9,909 accepted matches. Optimize on staging with representative non-sensitive fixtures or a safe sanitized dataset before changing production.
- [ ] Identity holds remain open: 172 historical cases, one score exception, and 5 live candidates older than 14 days remain quarantined. No identities were merged.
