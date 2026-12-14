# Backend work queue • 2026-12-14

- [x] P0 schema rehearsal, private grants, trigger and ID checks, source reconciliation, default query plan and profile performance in staging. See STATE.md.
- [x] Validated player statistics and exclusion tests in staging.
- [x] Glicko-2 v1 weekly replay, uncertainty and doubles tests.
- [x] Staging RPCs, ordered score snapshots, 15/21 scoring compatibility, access and contract tests.
- [ ] Run an authenticated HTTP smoke check with a staging user, then measure gateway latency. No user JWT available during SQL tests.
- [ ] Review supporting historical roster evidence before publication.
- [ ] Production rollout requires separate authorization. Retain the original archive.

## P1 • Data reliability

- [ ] Audit identity holds and local aliases. Keep the 172 historical cases and 31–30 exception quarantined until evidence resolves them. Retain manual decisions. Check candidates older than 14 days, missing IDs and source corrections.
- [ ] Check stale and failed tournament days, unsupported formats, missing courts and repeated versions. Add monitoring only when authorized. Measure actual freshness before changing polling or expanding permissions.
- [ ] Verify current national edition, rankings history and competition coverage. Identify stable event and bracket edges. Map discipline, phase, scoring format and time zone before comparing performances.

## P2 • After validation

- [ ] Calibrate weekly periods and doubles predictions on reviewed event holdouts before public rankings.
- [ ] Player-facing web/mobile, accounts, social and private features, tournament tools and live operations per PROJECT.md.

## Done

- [x] Data inventory, isolated pilot, two baseline feeds and local read-only console.
- [x] Rolling identity registry, historical participation seed, match polling and reconciliation.
- [x] Historical scores uploaded and linked in private views. See P0 for remaining verification.

