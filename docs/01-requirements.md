# Requirements

## Must (v0)

1. **Live Album monitoring**: Watch the configured Apple Photos Album (default title `BikeBags`) through `PHPhotoLibraryChangeObserver` (see [0001. PhotoKit reference over library copy](../adr/0001-photokit-reference-over-copy.md)). Ingest only unseen image `PHAsset` identifiers. Mark deleted or removed album assets with `missingFromPhotos = true` without deleting Specimen metadata.
2. **EXIF and orientation extraction**: Read image headers via ImageIO (`CGImageSourceCopyPropertiesAtIndex`) without decoding full pixel buffers. Record `exifStatus` (`pending`, `extracted`, or `failed`) and automatically retry assets that are still downloading from iCloud.
3. **Anchor-based spatiotemporal clustering**: Group incoming Captures into a Specimen when both time delta from the cluster anchor is at most 90 seconds and GPS distance from the cluster anchor is at most 15 meters. A follow-up shot within 20 seconds of the anchor also joins when the distance is within the two fixes' combined reported GPS accuracy (capped at 100 meters), because city GPS drifts 15 to 70 meters between shots seconds apart. Apply a 15-second fallback threshold when GPS coordinates are absent on either Capture. A Capture that passes on time and place but looks different from every member of the Specimen (whole-frame Vision feature-print distance above 0.8) starts its own Specimen, so two bikes parked side by side and shot from each side stay apart. When the photo is not local yet, time and place decide alone.
4. **Manual split and merge**: Let the user split a Capture into a new Specimen or merge two Specimens. Set `clusterLocked = true` on manually adjusted Specimens so future syncs never alter their membership.
5. **Offline Amsterdam boundary resolution**: Bundle Gemeente Amsterdam WGS84 GeoJSON boundaries for Buurt, Wijk, and Stadsdeel polygons. Resolve coordinates offline with bounding-box prefiltering and point-in-polygon checks. Mark coordinates outside city polygons as `outsideAmsterdam` and allow manual override.
6. **Camera Profile classification and uniform Framing**: Classify Captures into `iphone15Pro5x`, `iphoneAir2x`, or `other` using verified EXIF rules. Provide an aspect-locked cropper (default `4:5`), straighten rotation (`-15` to `+15` degrees), toggleable saddle silhouette and rule-of-thirds guides, and an optical-equivalent resolution floor warning (`1600` pixels on the long edge).
7. **Single-screen Catalog**: Browse Specimens in a uniform cropped grid or an Amsterdam MapKit view. Filter by focus (live, needs brand, model guesses, hand-verified, excluded), taxonomy tags, neighborhood, time of day, bike state, facing, Camera Profile, low resolution, missing from Photos, and OCR text, with faceted counts. Edit many Specimens at once with one undo step ([04-triage-and-ui.md](04-triage-and-ui.md)).
8. **Keyboard-first Inspector**: Review the filtered queue one Specimen at a time with per-variable confidence bars, one-key confirm or correct, Framing, Hero Capture pick, split, and exclude.
9. **Canonical taxonomy with local extension**: Load seed vocabularies from [spec/taxonomy.json](../spec/taxonomy.json). Allow custom values locally.
10. **On-device tagging model**: Predict `bagOrigin`, `bagColor` and `bikeBrand` on the Mac with Apple Vision and OCR, and retrain at once from every correction (see [0006. On-device Vision model](../adr/0006-on-device-vision-model.md)). Show the confidence of every guess. Measure accuracy with leave-one-out before any bulk accept. Flag likely duplicate sightings for one-click merge.
11. **Live publishing**: Publish every non-excluded Specimen to R2 automatically when it changes (see [0005](../adr/0005-live-r2-publish-and-worker-archive.md)): `specimens.json` conforming to [spec/bundle.schema.json](../spec/bundle.schema.json) and `master`, `1600` and `800` sRGB JPEG crops. Always coarsen public GPS coordinates to a 10-meter grid (see [0004](../adr/0004-public-gps-coarsening.md), [0007](../adr/0007-fixed-settings-and-print-only-export.md), and [0008](../adr/0008-ten-meter-map-grid.md)).
12. **Print Pack export**: Export color-managed full-resolution TIFF or JPEG plates expanded to exact bleed margins from surrounding source pixels, sequential filenames, `indesign-merge.csv`, and `print-report.txt` listing every plate that falls below the resolution floor or clips a bleed edge.
13. **Portable curation backup**: Write `dry-library-backup.json` automatically beside the local store whenever Specimens change so curation metadata survives SwiftData store resets or Mac migrations.
14. **Public static Web Archive**: Serve a static Next.js site on Cloudflare Workers with media on Cloudflare R2 (see [0005. Live R2 publish and Worker archive](../adr/0005-live-r2-publish-and-worker-archive.md)). Render the typological grid (`/`), Amsterdam map (`/map`) and colophon (`/about`) as static HTML shells that load live data, and plate pages (`/specimen/[id]`) from the Worker. Validate with Zod, and serve `sitemap.xml`, `robots.txt`, share cards, Markdown twins and `/llms.txt`.

## Should (v1)

- Historical weather enrichment on Specimen date and coordinates via the Open-Meteo archive API.
- Apple Photos `PHCloudIdentifier` relinking workflow when moving to a new Mac or Photos library.
- Saved custom Print Pack trim presets for the first zine.

## Could (later)

- Repeat-sighting links connecting the same bicycle spotted across separate dates.
- Downloadable public CC dataset archive on `web/`.
- Direct contact-sheet PDF export from `macos/`.

## Non-functional

- Zero telemetry, analytics, or crash reporters inside `macos/`.
- PhotoKit ingestion, EXIF extraction, GeoJSON indexing, model recompute, and image export run off the main actor so the Catalog stays responsive at 600+ Specimens.
- Public data never carries exact street-level GPS coordinates. The Worker refuses them.
- Git history never stores high-resolution image binaries.
