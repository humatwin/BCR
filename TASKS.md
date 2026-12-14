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

P0 remains open. The target GitHub branch was verified at `3b29204`, but the attached workspace is not a BCR checkout and no database connection or local PostgreSQL tooling is available. No SQL or snapshot restore was run. Continue with the staging `EXPLAIN` and disposable restore when the intended checkout and database access are available.
