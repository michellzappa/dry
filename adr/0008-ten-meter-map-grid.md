# 0008. Ten-meter public map grid

- **Status:** Accepted
- **Date:** 2026-12-13
- **Amends:** [0004-public-gps-coarsening.md](0004-public-gps-coarsening.md) and [0007-fixed-settings-and-print-only-export.md](0007-fixed-settings-and-print-only-export.md)

## Context

The 150-meter public grid (`coarsen150m`) collapsed entire canal blocks into single grid intersections, making the central Amsterdam map too coarse to read street-level patterns. Exact 1-meter coordinates remain disallowed on the public archive.

## Decision

- Add `coarsen10m` to `GPSPolicy`, `spec/bundle.schema.json`, `web/lib/schema.ts`, and `web/worker/index.js`: deterministic snapping to a ~10-meter grid cell in Amsterdam (`0.00009` degrees latitude, `0.000147` degrees longitude).
- Set `PhotoIngestionService.livePublishGPSPolicy` to `.coarsen10m`. Keep `coarsen150m` valid in schemas and SwiftData models for backwards compatibility.
- Keep the Worker refusal of `gpsPolicy: "exact"` (HTTP 422) and `pnpm check:live` assertion intact.
- Group coincident grid-cell sightings on `/map` into proportional bubbles sized by sighting count, so repeated spots are visible and clickable.

## Consequences

- Public `/map` views show street- and block-level patterns while still snapping coordinates to a deterministic 10-meter grid and never publishing exact camera GPS or EXIF headers.
- Existing `Dry.app` libraries automatically republish only `specimens.json` (not images) on the next sync because `manifestHash` includes `gpsPolicy` and specimen coordinates.
