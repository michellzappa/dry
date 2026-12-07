# Requirements

## Must (v0)

1. **Live Album monitoring**: Watch the configured Apple Photos Album (default title `BikeBags`) through `PHPhotoLibraryChangeObserver` (see [0001. PhotoKit reference over library copy](../adr/0001-photokit-reference-over-copy.md)). Ingest only unseen image `PHAsset` identifiers. Mark deleted or removed album assets with `missingFromPhotos = true` without deleting Specimen metadata.
2. **EXIF and orientation extraction**: Read image headers via ImageIO (`CGImageSourceCopyPropertiesAtIndex`) without decoding full pixel buffers. Record `exifStatus` (`pending`, `extracted`, or `failed`) and automatically retry assets that are still downloading from iCloud.
3. **Anchor-based spatiotemporal clustering**: Group incoming Captures into a Specimen when both time delta from the cluster anchor is at most 90 seconds and GPS distance from the cluster anchor is at most 15 meters. Apply a 15-second fallback threshold when GPS coordinates are absent on either Capture. Expose thresholds in Settings.
4. **Manual split and merge**: Let the user split a Capture into a new Specimen or merge two Specimens. Set `clusterLocked = true` on manually adjusted Specimens so future syncs never alter their membership.
5. **Offline Amsterdam boundary resolution**: Bundle Gemeente Amsterdam WGS84 GeoJSON boundaries for Buurt, Wijk, and Stadsdeel polygons. Resolve coordinates offline with bounding-box prefiltering and point-in-polygon checks. Mark coordinates outside city polygons as `outsideAmsterdam` and allow manual override.
6. **Camera Profile classification and uniform Framing**: Classify Captures into `iphone15Pro5x`, `iphoneAir2x`, or `other` using verified EXIF rules. Provide an aspect-locked cropper (default `4:5`), straighten rotation (`-15` to `+15` degrees), toggleable saddle silhouette and rule-of-thirds guides, and an optical-equivalent resolution floor warning (default `1600` pixels on the long edge).
7. **Keyboard-first Triage mode**: Present one Specimen at a time with a central Framing canvas, bottom Capture filmstrip, compact taxonomy inspector, undo/redo history, and conflict-free keyboard shortcuts ([04-triage-and-ui.md](04-triage-and-ui.md)).
8. **Catalog mode**: Browse Specimens in a uniform cropped grid or an Amsterdam MapKit view. Filter by status, administrative boundary, taxonomy tags, Camera Profile, and resolution warning. Jump from any Catalog item into Triage.
9. **Canonical taxonomy with local extension**: Load seed vocabularies from [spec/taxonomy.json](../spec/taxonomy.json). Provide keyboard-friendly autocomplete comboboxes and allow adding custom values locally.
10. **Optional on-demand AI suggestions**: Trigger an AI analysis call on the active Hero Capture only when the user presses `A` (see [0003. Optional AI suggestions boundary](../adr/0003-optional-ai-suggestions-boundary.md)). Strip EXIF and GPS metadata from a downscaled sRGB JPEG preview before upload. Show proposed Framing and taxonomy as ghost overlays and chips that require explicit user confirmation.
11. **Web Archive Bundle export**: Export `specimens.json` conforming to [spec/bundle.schema.json](../spec/bundle.schema.json) alongside `master`, `1600`, and `800` sRGB JPEG crops. Coarsen public GPS coordinates to a 150-meter grid by default (see [0004. Public GPS coarsening](../adr/0004-public-gps-coarsening.md)).
12. **Print Pack export**: Export color-managed full-resolution TIFF or JPEG plates expanded to exact bleed margins from surrounding source pixels, sequential filenames, `indesign-merge.csv`, and `print-report.txt` listing every plate that falls below the resolution floor or clips a bleed edge.
13. **Portable curation backup**: Write `dry-library-backup.json` automatically beside the local store whenever Specimens change so curation metadata survives SwiftData store resets or Mac migrations.
14. **Public static Web Archive**: Serve a static Next.js site on Cloudflare Workers with media on Cloudflare R2 (see [0002. Bundle decoupling and R2 media](../adr/0002-bundle-decoupling-and-r2-media.md)). Render the typological grid (`/`), Amsterdam map (`/map`), plate detail pages (`/specimen/[slug]`), and colophon (`/about`) as static HTML inside `<main>`, validated by Zod at build time, with `sitemap.xml`, `robots.txt`, share cards, and `/llms.txt`.

## Should (v1)

- CLI script (`pnpm media:sync`) that uploads new or changed Bundle images to Cloudflare R2.
- Optional batch AI suggestion pass over `inbox` Specimens with a configurable request cap, still requiring human confirmation.
- Historical weather enrichment on Specimen date and coordinates via the Open-Meteo archive API.
- Apple Photos `PHCloudIdentifier` relinking workflow when moving to a new Mac or Photos library.
- Multi-select merge inside Catalog mode.
- Saved Export Presets for recurring web and print formats.

## Could (later)

- Repeat-sighting links connecting the same bicycle spotted across separate dates.
- Downloadable public CC dataset archive on `web/`.
- Direct contact-sheet PDF export from `macos/`.

## Non-functional

- Zero telemetry, analytics, or crash reporters inside `macos/`.
- PhotoKit ingestion, EXIF extraction, GeoJSON indexing, and image export run off the main actor so Triage remains responsive.
- Default public Bundle export removes exact street-level GPS coordinates to protect residential privacy.
- Git history never stores high-resolution image binaries.
