# 0007. Fixed curation settings and print-only export

- **Status:** Accepted
- **Date:** 2026-12-09
- **Amends:** [0005-live-r2-publish-and-worker-archive.md](0005-live-r2-publish-and-worker-archive.md) (the offline Web Bundle export clause) and [0004-public-gps-coarsening.md](0004-public-gps-coarsening.md) (the selectable public GPS policy)

## Context

Settings exposed clustering thresholds, the print resolution floor, an iCloud download toggle, an auto-publish toggle, the publish endpoint and a public GPS policy picker. mz never changed the thresholds or the floor. The GPS picker was set to `exact`, so the live archive published about 1 m coordinates for every bike, against [0004](0004-public-gps-coarsening.md) and `SECURITY.md`. Live R2 publishing ([0005](0005-live-r2-publish-and-worker-archive.md)) replaced the offline Web Bundle export and the `import:bundle` and `media:sync` scripts.

## Decision

- Clustering (90 s, 15 m, 15 s without GPS), the resolution floor (1600 px), iCloud download (on), the publish endpoint and the public GPS policy (`coarsen150m`) are constants in `PhotoIngestionService`, not settings.
- The Worker refuses a manifest with `gpsPolicy: "exact"` (422). `pnpm check:live` fails if the live manifest is exact.
- Settings holds only the watched album, the publish token, and Sync, Publish, Test and Open actions.
- The Export sheet exports only the Print Pack. `WebBundleExporter`, `import-bundle.mjs` and `media-sync.mjs` are removed.

## Consequences

- A change to a threshold is a code change with a test, not a hidden preference.
- No client can publish exact coordinates again, by mistake or otherwise.
- There is no offline copy of the web Bundle. R2 and `dry-library-backup.json` are the copies.
