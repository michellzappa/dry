# Roadmap and open decisions

Current implementation covers Phases 0 through 3 (`Dry.app` curation, EXIF/GeoJSON pipeline, on-device Vision ML, Print Pack exporter, Cloudflare Worker `dry-archive`, R2 bucket `dry-media`, and live archive at `https://dry.michellzappa.com`).

## Phases

| Phase | In scope | Exit criterion |
|---|---|---|
| **Phase 0: Calibration and geo data** | Extract real EXIF dictionaries from sample iPhone 15 Pro (5x) and iPhone Air (2x) photos in mz's library; implement `scripts/fetch-amsterdam-geo.mjs` to fetch, transform (`EPSG:28992` to WGS84), and validate Gemeente Amsterdam Buurt/Wijk/Stadsdeel polygons; validate [spec/taxonomy.json](../spec/taxonomy.json) labels against 20 to 30 real sightings | Verified EXIF test fixtures committed; `amsterdam-buurten.geojson` built and passing point-in-polygon checks on known locations |
| **Phase 1: macOS curator v0** | Generate XcodeGen project (`macos/project.yml`); build SwiftData store plus automatic `dry-library-backup.json` sync; implement PhotoKit watcher, ImageIO EXIF extractor with iCloud retry, anchor-based `ClusterEngine`, `AmsterdamGeoResolver`, Triage UI (cropper, straighten, saddle silhouette guide, keyboard shortcuts, split/merge, taxonomy inspector), Catalog UI (grid + MapKit + filters), and `DryTests` | Unit tests pass on `mz-mini`; mz triages a batch of real Album photos end-to-end without blocking or losing edits |
| **Phase 2: Exporters and optional AI assist** | Implement `WebBundleExporter` matching [spec/bundle.schema.json](../spec/bundle.schema.json) with GPS coarsening; implement `PrintPackExporter` (bleed expansion, TIFF/JPEG, `indesign-merge.csv`, `print-report.txt`); implement Keychain-backed on-demand `SuggestionProvider` (`A` shortcut + ghost UI) | Exported Bundle passes JSON Schema validation; Print Pack imports cleanly into InDesign Data Merge; AI suggestion proposes crop and tags without altering existing human edits |
| **Phase 3: Public web archive** | Scaffold `web/` (Next.js static export, Tailwind, Zod, Cloudflare Worker); implement `pnpm media:sync` to R2; build `/`, `/map`, `/specimen/[slug]`, and `/about`; add build checks (`sitemap.xml`, `robots.txt`, share cards, `/llms.txt`, humanizer copy pass); deploy to Cloudflare on custom domain | Live site serves static HTML, loads R2 images, passes Zod and copy checks, and shows zero console or 404 errors |
| **Phase 4: v1 refinements** | Historical weather enrichment via Open-Meteo archive API; optional batch AI pre-pass with spend cap; repeat-sighting links across dates; `PHCloudIdentifier` cross-Mac relinking tool; saved custom Export Presets | Enriched Specimen metadata renders in Triage and exports cleanly when enabled |

## Explicitly out

- App Store Connect packaging, notarized public installer, Sparkle updater, or macOS telemetry.
- Dedicated iOS capture app.
- Unattended AI classification that overwrites Specimen fields without human confirmation.
- Server-rendered web backend, user accounts, or comments on `web/`.

## Open decisions

Resolve each item with mz before or during the phase that needs it:

- [x] **Photos Album title**: Confirmed as `BikeBags`.
- [x] **Web Archive domain**: Live at `https://dry.michellzappa.com` on Cloudflare Worker `dry-archive` and R2 bucket `dry-media`.
- [ ] **AI vision model**: Choose the preferred vision API provider and model for the optional `A` shortcut (needed at Phase 2).
- [ ] **First zine trim spec**: Confirm trim size, bleed millimeters, and RGB output format (TIFF or JPEG) before printing (needed at Phase 2).
- [ ] **EXIF strings**:
  - `iPhone Air` 2x confirmed: `Model = "iPhone Air"`, `Lens = "iPhone Air back camera 5.96mm f/1.6"`, `FocalLenIn35mmFilm = 52`, `DigitalZoomRatio` absent, `Orientation = 6`, `PHAsset` dimensions already oriented (`3024x4032`).
  - `iPhone 15 Pro` 5x pending verification across full `BikeBags` spike export.
