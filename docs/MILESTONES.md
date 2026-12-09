# Milestones

## Active: Streamline Dry.app

Goal: remove code and settings that no longer serve the single-screen workflow, and make the large files readable.

- Split `PhotoIngestionService` (about 2,600 lines) into smaller services by job: sync, curation edits and undo, Bag ML, publish scheduling.
- Split `CatalogView` and `SpecimenDetailSheet` into smaller views.
- Keep sub-second feedback in `Dry.app` past 600 sightings.

## Done: Remove dead code (2026-12-09)

- Removed the Phase 0 spike code, the cloud AI path (client, parser, Settings section, ghost crop, `Specimen.pendingSuggestionJSON`) and unused service methods. Old backups with a `pendingSuggestion` key still load.
- Sync now uses `ClusterEngine` for clustering. Before, the app had its own copy of the rule and the tested engine was not called.

## Done: Factory and archive polish (2026-12-08)

- Factory verification gates, share cards (`og:image`), structured data, live site checks, Plausible proxy, dark mode.

## Later

- Historical weather enrichment on sighting dates via Open-Meteo.
- Custom Print Pack trim presets for physical zine production.
- Repeat-sighting links across dates at the same Amsterdam bike rack.
