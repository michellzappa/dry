# Milestones

## Active: Streamline Dry.app

Goal: remove code and settings that no longer serve the single-screen workflow, and make the large files readable.

- Remove the Phase 0 spike code (`PhotosSpikeService.swift`, `SpikeRootView.swift`). Nothing references it.
- Remove the cloud AI path: `VisionSuggestionService`, `SuggestionParser`, the AI Assist section in Settings, the AI ghost crop in `FramingCanvasView`, and `Specimen.pendingSuggestionJSON` with a backup-compatible migration ([0006](../adr/0006-on-device-vision-model.md)).
- Split `PhotoIngestionService` (about 2,600 lines) into smaller services by job: sync, curation edits and undo, Bag ML, publish scheduling.
- Split `CatalogView` and `SpecimenDetailSheet` into smaller views.
- Keep sub-second feedback in `Dry.app` past 600 sightings.

## Done: Factory and archive polish (2026-12-08)

- Factory verification gates, share cards (`og:image`), structured data, live site checks, Plausible proxy, dark mode.

## Later

- Historical weather enrichment on sighting dates via Open-Meteo.
- Custom Print Pack trim presets for physical zine production.
- Repeat-sighting links across dates at the same Amsterdam bike rack.
