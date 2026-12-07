# 0004. Public GPS coarsening

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

iPhone photos embed GPS coordinates accurate to a few meters. Many Amsterdam bicycles sit parked outside private residential doors, and the same bicycle often reappears at the same address across multiple rainy occasions. Publishing exact WGS84 coordinates alongside bicycle brand and photos on a public web archive leaks street-level location data for private residences.

## Decision

Keep exact WGS84 coordinates inside the local macOS SwiftData store (for spatiotemporal clustering and offline `Buurt` lookup), and coarsen coordinates by default on every public `web` Bundle export.

- `WebBundleExporter` defaults to `gpsPolicy = coarsen150m`, snapping exported latitude and longitude deterministically to a ~150-meter grid cell.
- Export presets also support `buurtCentroid` (neighborhood center only) and `omit` (administrative names only, zero coordinates).
- Public `web` image exports (`master.jpg`, `1600.jpg`, `800.jpg`) always strip embedded EXIF and GPS tags.

## Consequences

- Public `/map` views show accurate city-wide and neighborhood density patterns without pinpointing front doors.
- Local Catalog MapKit views and neighborhood assignments in `macos/` keep full GPS accuracy.
- Exported web bundles never leak original camera coordinates through image headers.
