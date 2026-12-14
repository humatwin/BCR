# Frozen batch tools

Node 24 with node:sqlite. Work in an isolated copy of this directory. These preserved scripts are historical operations, not an automated restore. LISEZ-MOI.md and actifs/README.md describe the original snapshots only. sources.csv lists URLs without player data.

1. parse.cjs reads private raw/*.json page extracts and writes match and reading CSVs in work/. build.cjs expects only the original input CSVs in work/ including abc, canada, circuit, competitions, contributions, lectures, matchs, sources and tableaux. Exclude generated participants and couverture. Use an empty destination. Acquisition of the offline snapshots was ad hoc and requires the archived source files.
2. The original private BCR-collecte.zip includes BCR.sqlite. The private BCR-joueurs-actifs.zip includes BCR-actifs.sqlite (place under actifs/), the ID registry and original CSV exports. Prefer that existing registry. Never run the active script on a fresh database to reproduce production UUIDs.
3. node actifs/actualiser.cjs 2026-12-13 recalculates on a disposable copy. It writes SQLite and two CSVs. node migration/export.cjs actifs/BCR-actifs.sqlite actifs/actifs.csv verifies the CSV and writes migration/lot.csv. node historique/prepare.cjs checks names and sides and writes historique/scores.csv. All generated outputs are private.
4. See DATABASE.md at repository root for the import ledger. Never run an import against the deployed batch. The old fix.cjs was a one-use edit already incorporated in actualiser.cjs.
