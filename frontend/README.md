# BCR frontend

Responsive React + TypeScript application scaffold powered by Vite. Current screens use local preview metadata; no live player, ranking, match, or tournament records are shown.

## Requirements

- Node.js 20.19+ or 22.12+ (Node 24 is used for this repository)
- npm

## Development

From this directory:

    npm install
    npm run dev

Vite serves the application at http://localhost:5173 and reloads changes as files are edited.

## Checks

    npm run lint
    npm run build

## API boundary

The read-only API client and TypeScript contracts live under src/shared/api. Set VITE_BCR_API_BASE_URL when integration is ready. No environment file or credentials are required for the mock preview.
