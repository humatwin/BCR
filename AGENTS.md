# BCR frontend • Codex entry point

Work on humatwin/BCR, branch dev/frontend. The iPhone app lives in `ios/`. Keep `frontend/` as the separate web prototype. Keep this session isolated from backend work. Do not switch to the backend branch or main. Do not modify backend code, production databases, or merge into main without the user's approval.

## Single working folder on the owner's Mac

Since 2026-12-20, ChatGPT/Codex, Claude and Xcode all use one folder: `/Users/jeen.nico/BCR-frontend` (branch dev/frontend, outside iCloud). Open `ios/BCR-Staging.xcodeproj` (iPhone tests) or `ios/BCR.xcodeproj` (App Store) from there. The old copy `~/Documents/ChatGPT/BCR (archive)/BCR` is an archive: never work in it, and never put a git repository under `~/Documents` (iCloud sync). Before starting, run `git pull --ff-only origin dev/frontend`; when done, commit and push so the other assistant sees the work.

## Workflow

1. Read STATE.md and TASKS.md before each milestone. Follow the current user request; backlog items alone do not authorize deployment or external changes.
2. Read `ios/README.md` and check the documented contracts on `dev/backend` before integration. Never infer routes from the legacy `api/` or web client. Use only approved services.
3. Work on one of the 18 frontend steps at a time. Describe the screen, its states and API needs first. Ask about unresolved details before coding and wait for owner validation before the next step. Explain any proposed changes to validated work first.
4. Use SwiftUI with centralized tokens, Dynamic Type, accessible controls and FR/EN resource keys. Keep code comments in French.
5. Use local mock data until a feature is explicitly integrated with the backend. Clearly label mock data and never imply live tournament status or invent official scores.
6. After each completed and verified milestone, update STATE.md, TASKS.md and relevant decisions/docs; commit and push to dev/frontend. Never commit secrets or private data.

## Invariants

- Preserve BCR UUIDs, membership numbers as text with leading zeros, raw scores and source provenance. Never auto-merge on name alone. Keep unresolved matches out of published stats.
- Treat Supabase production as read-only and out of scope for frontend work. Do not run migrations or change synchronization jobs from this branch.
- Do not commit credentials, tokens, device keys, player exports, raw pages, private data or database dumps.
- Respect source permissions and pacing. Use Montréal civil dates and UTC cron times. No fabricated scores, implied live status or injury inference.
