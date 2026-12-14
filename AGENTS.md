# BCR frontend • Codex entry point

Work on humatwin/BCR, branch dev/frontend. The frontend lives in frontend/. Keep this session isolated from backend work. Do not switch to the backend branch or main. Do not modify backend code, production databases, or merge into main without the user's approval.

## Workflow

1. Read STATE.md and TASKS.md before each milestone. Follow the current user request; backlog items alone do not authorize deployment or external changes.
2. Keep frontend API integration behind typed, read-only clients. Treat api/ as a legacy contract reference; do not edit it during frontend work.
3. Use local mock data until a feature is explicitly integrated with the backend. Clearly label mock data and never imply live tournament status or invent official scores.
4. After each completed and verified milestone, update STATE.md, TASKS.md and relevant decisions/docs; commit and push to dev/frontend. Never commit secrets or private data.

## Invariants

- Preserve BCR UUIDs, membership numbers as text with leading zeros, raw scores and source provenance. Never auto-merge on name alone. Keep unresolved matches out of published stats.
- Treat Supabase production as read-only and out of scope for frontend work. Do not run migrations or change synchronization jobs from this branch.
- Do not commit credentials, tokens, device keys, player exports, raw pages, private data or database dumps.
- Respect source permissions and pacing. Use Montréal civil dates and UTC cron times. No fabricated scores, implied live status or injury inference.
