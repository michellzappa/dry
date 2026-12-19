# Architecture

## Repository layout

```text
dry/
├── AGENTS.md              # Agent rules, commands, invariants, traps
├── README.md
├── docs/                  # Product and technical specification
├── adr/                   # Numbered architecture decision records
├── spec/                  # Canonical JSON contracts shared by macos and web
│   ├── taxonomy.json
│   └── bundle.schema.json
├── scripts/               # verify, sync-spec.mjs, fetch-amsterdam-geo.mjs, review-plates.mjs
├── changelog/, features.json, FEATURES.md   # Factory changelog and surface parity
├── vendor/factory/        # Vendored factory tools (never edit here)
├── macos/                 # SwiftUI curator (Dry.app)
│   ├── Package.swift      # Swift package: DryCore, DryAppUI, DryCoreTests, DryAppUITests
│   ├── project.yml        # XcodeGen source of truth for Dry.app
│   ├── Dry/               # App entry point (DryApp.swift) and app icon
│   ├── Sources/
│   │   ├── DryCore/       # Pure logic, no PhotoKit, SwiftData or UI
│   │   └── DryAppUI/      # SwiftData models, Services/, Views/
│   └── Tests/
│       ├── DryCoreTests/  # Pure unit tests with zero live Photos dependency
│       └── DryAppUITests/ # In-memory SwiftData, Centaur correction, Bag ML and live publish tests
└── web/                   # Next.js shell, live data components, and Cloudflare Worker
    ├── app/               # Static shell pages (/, /map, /about), Studio (/studio/*) and fallback /specimen/[slug]
    ├── components/        # LiveArchiveProvider, ArchiveGridClient, AmsterdamMapClient, AboutStatsClient, AboutMLShowcase, SiteHeader, SiteFooter
    ├── data/              # Fallback specimens.json, taxonomy.json, amsterdam-buurten.json
    ├── lib/               # Zod schemas, archive loaders, formatting, site-copy.json
    ├── scripts/           # validate-bundle, postbuild, og-cards, sync-geo, check-live
    ├── worker/index.js    # Cloudflare Worker: R2 live API and media, publish API, SSR specimen and grid pages, grid issue API, Markdown twins, analytics proxy
    └── wrangler.jsonc
```

## macOS curator (`macos/`)

### Build configuration

- **Project generation**: `macos/project.yml` via XcodeGen (`xcodegen generate`, after `node ../vendor/factory/version.mjs --xcconfig macos/Version.xcconfig` writes the version and build number). Never edit `.xcodeproj` by hand.
- **Deployment target**: macOS 15.0, Swift strict concurrency (`SWIFT_STRICT_CONCURRENCY: targeted`).
- **Sandbox**: `ENABLE_APP_SANDBOX: NO` (personal tool matching house macOS apps). `NSPhotoLibraryUsageDescription` is set in the generated `Info.plist`.
- **Dependencies**: Zero third-party Swift packages. SwiftUI, SwiftData, Photos, ImageIO, Vision, CoreLocation, CoreGraphics, CoreImage, MapKit, and Security (Keychain).
- **Build host**: Run heavy `xcodebuild` builds and tests on `mz-mini` via `remote-build`. `swift test` on the package is the cheap local check.

### `DryCore` (pure logic)

| File | Role |
|---|---|
| `Types.swift` | Enums and value types: `SpecimenStatus`, `CameraProfile`, `BagIntegrity`, `BikeState`, `SaddleFacing`, `TimeOfDayBucket`, `ExtractedExif` |
| `Taxonomy.swift` | Loads `taxonomy.json` (bundled copy of [spec/taxonomy.json](../spec/taxonomy.json)) and merges custom local values |
| `ExifParser.swift` | Bridges ImageIO numbers through `NSNumber` and classifies `CameraProfile` |
| `ClusterEngine.swift` | The one clustering rule: a Capture joins the newest unlocked Specimen whose anchor is within 90 s and 15 m, or within 20 s and the two fixes' combined GPS accuracy (at most 100 m), or 15 s without GPS, and that also looks like one of its members: a shot whose whole-frame Vision feature print is more than 0.8 from every member tries the next older anchor, then starts its own Specimen. Duplicate review treats shots within 20 s and 100 m as one bike. `PhotoIngestionService` calls it during sync |
| `AmsterdamGeoResolver.swift` | Offline point-in-polygon lookup for Buurt, Wijk and Stadsdeel |
| `FramingMath.swift`, `CropRenderer.swift` | `AspectRatio`, `NormalizedRect`, `FramingState`, crop and rotation math, sRGB and Display P3 rendering, metadata stripping, optical-equivalent resolution |
| `BagFraming.swift` | Bag scale in a crop, and the once-only crop move that centres the bag ([adr/0017](../adr/0017-bag-box-from-review.md)) |
| `BagMLClassifier.swift` | On-device model: k-NN and prototype similarity, OCR lexicon fusion, color and bike brand prediction, leave-one-out evaluation, auto-accept planning, duplicate detection (a pair must be close in time and place; look alone never qualifies), 2D PCA map for `/about` |
| `LiveSyncEngine.swift` | Plate fingerprints and the incremental publish plan |
| `BundleSchema.swift`, `SlugAndGPS.swift` | Bundle manifest types, slug allocation, public GPS policies |
| `BackupSchema.swift` | `dry-library-backup.json` format and codec |
| `PrintPackFormatter.swift` | Print filenames, InDesign CSV escaping, preflight report |

### `DryAppUI` (app layer)

- **`Models/SwiftDataModels.swift`**: `Specimen`, `Capture`, `ExportPreset`, and `DryModelContainer` (store and Application Support paths).
- **`Services/PhotoIngestionService*.swift`**: The `@MainActor` coordinator for the whole app, one class split by job:
  - `PhotoIngestionService.swift`: state, settings, start-up, PhotoKit observation, album sync, EXIF extraction in a `TaskGroup` capped at 4 off the main actor, clustering (`ClusterEngine`) and geo lookup.
  - `+Curation.swift`: every curation edit (status, tags, Framing, Hero, split, merge, confirm) and the undo stack.
  - `+LivePublish.swift`: live publish scheduling (1.2 s debounce) and status.
  - `+BagML.swift`: feature scans, prediction recompute, auto-accept, duplicate groups, Create ML export.
  - `+Backup.swift`: SwiftData saves, `dry-library-backup.json`, and `app-status.json`.
- **`Services/PhotoImageLoader.swift`**: PhotoKit thumbnails and canvas images with a RAM and disk thumbnail cache.
- **`Services/OnDeviceBagMLService.swift`**: Vision feature print, saddle HSV histogram and OCR extraction, `bag-ml-cache.plist`, saliency crop, and Create ML export.
- **`Services/WebPlateBuilder.swift`**: Used by live publish and the Print Pack. Builds plate jobs, resolves effective tags (human or model), builds the ML summary, and renders the three JPEG variants.
- **`Services/LivePublishService.swift`**: Applies the `LiveSyncEngine` plan. Uploads changed plates in batches of 4 with checkpoints every 20, then `specimens.json`, to `/api/publish/*` with the Keychain bearer token.
- **`Services/PrintPackExporter.swift`**: The Print Pack export from the Print Pack sheet.
- **`Services/LibraryBackupService.swift`**: Writes and imports `dry-library-backup.json` with atomic replacement.
- **`Services/KeychainStore.swift`**: Live publish token.
- **`Services/ExifExtractor.swift`**: Reads image headers through PhotoKit and ImageIO, with iCloud retry state.
- **`Views/`**: `CuratorRootView` (window, toolbar, footer), `CatalogView` (state and snapshot in the main file; `+Filtering`, `+Toolbar`, `+Content` for grid, map and duplicates, `+Selection` for keys and bulk edits), `CatalogTileView`, `RightClickObserver`, `SpecimenDetailSheet` (Inspector; `+Canvas`, `+Tags`, `+Actions`), `FramingCanvasView`, `BagMLSheet` (Model sheet), `ExportSheet`, `SettingsView`, `TaxonomyFieldView`. See [04-triage-and-ui.md](04-triage-and-ui.md).

### Local state outside SwiftData

All files live in `~/Library/Application Support/Dry/`.

| File or key | Owner | Content |
|---|---|---|
| SwiftData store | `DryModelContainer` | `Specimen`, `Capture`, `ExportPreset` |
| `dry-library-backup.json` | `LibraryBackupService` | Full curation mirror for recovery |
| `bag-ml-cache.plist` | `OnDeviceBagMLService` | Feature records per Specimen, keyed by plate fingerprint |
| `live-sync-state.json` | `LivePublishService` | Fingerprint and dimensions of each published plate, manifest hash |
| `app-status.json` | `PhotoIngestionService` | Status snapshot for agents and scripts |
| `UserDefaults` `dry.*` | `PhotoIngestionService` | Album title, auto-accept level and IDs, dismissed duplicate pairs. Every other rule is a constant ([0007](../adr/0007-fixed-settings-and-print-only-export.md)) |
| Keychain `com.centaurlabs.dry.publish` | `KeychainStore` | Live publish bearer token |

Tests must never write to these paths. `PhotoIngestionService` detects XCTest and tests inject their own backup and status paths.

### On-device tagging pipeline

See [0006. On-device Vision model](../adr/0006-on-device-vision-model.md).

1. A new or changed Specimen gets a feature record (`OnDeviceBagMLService.extractFeatures`), cached by plate fingerprint.
2. `recomputeBagMLPredictions` runs `BagMLClassifier` off the main actor over every record, with hand-verified labels as training data.
3. `resolveEffectiveTags` picks the human label when one exists. Otherwise it picks a confident model guess: a bag origin needs OCR support or confidence `>= 0.65` with a lead of `>= 0.15` (`WebPlateBuilder.originPublishConfidence`, set from a leave-one-out check). A bike brand needs at least two examples, confidence `>= 0.72` and the same lead.
4. A tag change schedules a recompute and a live publish (1.2 s debounce).

## Amsterdam GeoJSON pipeline

Apple `CLGeocoder` returns `"Amsterdam"` for most city coordinates and does not return consistent neighborhood names. Dry bundles official Gemeente Amsterdam administrative polygons instead.

### Fetch and coordinate transformation (`scripts/fetch-amsterdam-geo.mjs`)

1. Download official Gemeente Amsterdam WGS84 layers (`INDELING_BUURT`, `INDELING_WIJK`, `INDELING_STADSDEEL`) from `maps.amsterdam.nl/open_geodata/geojson_lnglat.php`.
2. Verify all ring coordinates are WGS84 within Amsterdam bounding longitudes (`4.70...5.15`) and latitudes (`52.25...52.46`). Note that other Amsterdam API endpoints return `EPSG:28992` (Rijksdriehoekstelsel New) by default.
3. Join each `Buurt` polygon to its parent `Wijk` and `Stadsdeel` code and name.
4. Validate ring closure and non-empty vertex arrays, then write the normalized GeoJSON to `macos/Sources/DryCore/Resources/amsterdam-buurten.geojson`.

### Runtime point-in-polygon lookup

1. On startup, `AmsterdamGeoResolver` decodes each `Polygon` or `MultiPolygon` feature and stores its `[minLon, minLat, maxLon, maxLat]` bounding box.
2. For each query `(lat, lon)`, filter candidate features by bounding box containment.
3. Run ray-casting point-in-polygon against each exterior ring and verify the point lies outside every interior hole ring.
4. Return `resolved` with `buurtCode`, `buurtName`, `wijkCode`, `wijkName`, `stadsdeelCode`, and `stadsdeelName`, or `outsideAmsterdam` when no polygon matches (for example water on the IJ or locations outside municipal limits).

## Unit test strategy

All core logic runs in unit tests with zero live Apple Photos dependency:

- **Clustering**: Normal burst within 90s and 15m, anti-chaining walk along a street (must split rather than chain across anchors), missing-GPS 15s fallback, the time limit at the same place, locked Specimens never matching, the look check, and custom thresholds.
- **EXIF classification**: Saved property dictionaries from real iPhone 15 Pro (5x), iPhone Air (2x), non-zoom wide shots, and EXIF orientation `5...8` portrait shots.
- **Geo resolution**: Known Amsterdam coordinates in De Pijp, Jordaan, Oud-Zuid, IJ water (`outsideAmsterdam`), and polygons containing interior holes.
- **Framing math**: Rotation scale margin, normalized crop bounds clamping, and optical-equivalent long-edge pixel calculation with `digitalZoomRatio`.
- **Bag ML and live sync**: Classifier ranking, OCR lexicon, leave-one-out calibration, auto-accept planning, duplicate grouping, and incremental publish plans.
- **Contracts and backup**: Output JSON validation against [spec/bundle.schema.json](../spec/bundle.schema.json), GPS coarsening determinism, InDesign CSV escaping, and `dry-library-backup.json` round-trip serialization.
