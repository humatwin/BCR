# BCR • Codex entry point

Work on humatwin/BCR, branch `dev/backend`. Confirm the checkout and local changes first. The default main branch contains the older app. Preserve unrelated changes and never force-push.

## Start small

1. Read STATE.md and the first open item in TASKS.md. Follow the current user request. A backlog entry does not authorize development or deployment.
2. Consult PROJECT.md for scope, DATABASE.md for data work and DECISIONS.md for rationale. Open only needed source sections. Prefer filtered queries and counts over dumps.
3. Record changed behavior, tests, blockers and date in STATE.md and TASKS.md. Update relevant schema docs and decisions. Distinguish a scheduled job, a successful execution and a verified import.

## Invariants

- Preserve BCR UUIDs, membership numbers as text with leading zeros, raw scores and source provenance. Never auto-merge on name alone. Keep unresolved matches out of published stats.
- Use supabase-bcr-staging for backend migrations. Keep production strictly read-only. Use read-only, bounded queries by default. Test changes in isolation with replay and rollback. Never rerun bootstrap SQL or regenerate existing IDs. Keep private schemas inaccessible to client roles. Commit migration SQL with changes.
- Do not commit credentials, tokens, device keys, player exports, raw pages, private data or database dumps. Use the existing authenticated project connection. Never paste environment values into logs.
- Respect source permissions and pacing. No bypass of access controls. Use Montréal civil dates and UTC cron times. No fabricated scores, implied live status or injury inference.
- For data changes test singles, doubles, homonyms, corrections, duplicate replay, empty responses and date boundaries. Preserve side order and distinguish participation from validated results. Report actual checks and anything unverified.
