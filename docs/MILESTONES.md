# Milestones

## Next: Improve Dry.app

The cleanup is done. mz picks the improvements. Standing rule: keep sub-second feedback past 600 sightings.

## Done: Fewer controls (2026-12-09)

- Settings now holds only the album and the publish token. Thresholds, the resolution floor, the endpoint and the GPS policy are constants ([0007](../adr/0007-fixed-settings-and-print-only-export.md)).
- Fixed a privacy leak: the GPS picker was set to `exact`, so the live archive showed about 1 m coordinates. Live data is now coarsened, and the Worker refuses exact coordinates.
- One Model button with scan progress, no Save button, Sync on `⇧⌘R` and in Settings, duplicates only in the Catalog, Print Pack as the only export.

## Done: Remove dead code and split large files (2026-12-09)

- Removed the Phase 0 spike code, the cloud AI path (client, parser, Settings section, ghost crop, `Specimen.pendingSuggestionJSON`) and unused service methods. Old backups with a `pendingSuggestion` key still load.
- Sync now uses `ClusterEngine` for clustering. Before, the app had its own copy of the rule and the tested engine was not called.
- Split `PhotoIngestionService`, `CatalogView` and `SpecimenDetailSheet` into files by job. No file in `DryAppUI` is longer than about 760 lines.

## Done: Factory and archive polish (2026-12-08)

- Factory verification gates, share cards (`og:image`), structured data, live site checks, Plausible proxy, dark mode.

## Later

- Historical weather enrichment on sighting dates via Open-Meteo.
- Custom Print Pack trim presets for physical zine production.
- Repeat-sighting links across dates at the same Amsterdam bike rack.
