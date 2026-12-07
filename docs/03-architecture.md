# Architecture

## Repository layout

```text
dry/
├── AGENTS.md
├── CLAUDE.md
├── README.md
├── docs/                  # Product and technical specification
├── adr/                   # Numbered architecture decision records
├── spec/                  # Canonical JSON contracts shared by macos and web
│   ├── taxonomy.json
│   └── bundle.schema.json
├── scripts/               # fetch-amsterdam-geo.mjs, sync-spec.mjs, and verification scripts
├── macos/                 # SwiftUI macOS curator app (Phase 1 & 2 built)
│   ├── Package.swift      # Local Swift 6 package (DryCore, DryAppUI, DryCoreTests, DryAppUITests)
│   ├── project.yml        # XcodeGen source of truth
│   ├── Sources/
│   │   ├── DryCore/       # Models, ExifParser, ClusterEngine, FramingMath, CropRenderer, BundleSchema, PrintPackFormatter, AmsterdamGeoResolver, Resources/
│   │   └── DryAppUI/      # SwiftData models, PhotoKit sync, Web/Print exporters, Keychain AI assist, Triage/Catalog/Export/Settings views
│   ├── Dry/               # App entry point and future app resources
│   └── Tests/
│       ├── DryCoreTests/  # Pure unit tests with zero live Photos dependency
│       └── DryAppUITests/ # In-memory SwiftData and backup round-trip tests
└── web/                   # Next.js shell, live data components, and Cloudflare Worker
    ├── app/               # Static shell pages (/, /map, /about)
    ├── components/        # LiveArchiveProvider, ArchiveGridClient, AmsterdamMapClient, AboutStatsClient
    ├── data/              # Fallback specimens.json, taxonomy.json, amsterdam-buurten.json
    ├── lib/               # Zod schemas, archive loaders, client-safe formatting, SVG map projection
    ├── scripts/           # validate-bundle.mjs, import-bundle.mjs, media-sync.mjs, postbuild.mjs, sync-geo.mjs, check-live.mjs
    ├── worker/            # Cloudflare Worker serving R2 live API/media, SSR /specimen/:slug, and .md twins
    └── wrangler.jsonc
```

## macOS curator (`macos/`)

### Build configuration

- **Project generation**: `macos/project.yml` via XcodeGen (`xcodegen generate`). Never edit `.xcodeproj` by hand.
- **Deployment target**: macOS 15.0, Swift strict concurrency (`SWIFT_STRICT_CONCURRENCY: targeted`).
- **Sandbox**: `ENABLE_APP_SANDBOX: NO` (personal tool matching house macOS apps). Set `NSPhotoLibraryUsageDescription` in generated `Info.plist` for PhotoKit permission prompts.
- **Dependencies**: Zero third-party Swift packages. Use SwiftUI, SwiftData, Photos, ImageIO, CoreLocation, CoreGraphics, CoreImage, MapKit, and Security (Keychain).
- **Build host**: Run heavy `xcodebuild` builds and tests on `mz-mini` via `remote-build`.

### Service layers

- **`Model/`**: SwiftData `@Model` definitions (`Specimen`, `Capture`, `ExportPreset`) and schema migration helpers.
- **`Services/Photos/`**:
  - `PhotoIngestionService`: Observes `PHPhotoLibrary` changes, diffs `PHAsset.localIdentifier` values, dispatches EXIF extraction in a `TaskGroup` capped at 4 concurrent tasks off `@MainActor`, marks missing assets, and triggers backup writes.
  - `ExifExtractor`: Reads image headers via `CGImageSourceCopyPropertiesAtIndex` without decoding full pixels, extracts oriented dimensions and `NSNumber`-bridged EXIF fields, and classifies `CameraProfile`.
  - `ClusterEngine`: Pure Swift actor/struct that groups Captures against Specimen anchors and handles manual split and merge transitions with `clusterLocked = true`.
- **`Services/Geo/`**:
  - `AmsterdamGeoResolver`: Loads the bundled GeoJSON once at launch, indexes feature bounding boxes, and resolves `(latitude, longitude)` to `Buurt`, `Wijk`, and `Stadsdeel` off `@MainActor`.
- **`Services/Imaging/`**:
  - `CropRenderer`: Applies straighten rotation and normalized crop rect via CoreGraphics and CoreImage, renders sRGB or Display P3 outputs, strips EXIF/GPS on web/AI outputs, and computes optical-equivalent resolution metrics.
- **`Services/AI/`**:
  - `SuggestionProvider`: Protocol for optional vision models. Reads API keys from the macOS Keychain, encodes a downscaled EXIF-stripped JPEG preview, and returns structured `Suggestion` proposals without touching saved Specimen fields.
- **`Services/Export/` & `Services/Publish/`**:
  - `LivePublishService`: Tracks incremental plate fingerprints in `live-sync-state.json`, renders changed sRGB JPEGs via `WebPlateBuilder`, and pushes plates and `specimens.json` to `https://dry.michellzappa.com/api/publish/*` using a Keychain bearer token.
  - `WebBundleExporter`: Emits `specimens.json` and `master`, `1600`, and `800` JPEGs conforming to [spec/bundle.schema.json](../spec/bundle.schema.json).
  - `PrintPackExporter`: Expands crop regions to bleed margins, writes full-resolution TIFF or JPEG plates, generates `indesign-merge.csv`, and writes `print-report.txt`.
  - `LibraryBackupService`: Writes and imports `dry-library-backup.json` using atomic file replacement.
- **`UI/`**: Triage mode, Catalog mode (grid + MapKit), export sheet, and settings sheet.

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

## Unit test strategy (`DryTests`)

All core logic runs in unit tests with zero live Apple Photos dependency:

- **Clustering**: Normal 2-to-5 shot burst within 90s and 15m, anti-chaining walk along a street (must split rather than chain across anchors), missing-GPS 15s fallback, split/merge pinning with `clusterLocked = true`.
- **EXIF classification**: Saved property dictionaries from real iPhone 15 Pro (5x), iPhone Air (2x), non-zoom wide shots, and EXIF orientation `5...8` portrait shots.
- **Geo resolution**: Known Amsterdam coordinates in De Pijp, Jordaan, Oud-Zuid, IJ water (`outsideAmsterdam`), and polygons containing interior holes.
- **Framing math**: Rotation scale margin, normalized crop bounds clamping, and optical-equivalent long-edge pixel calculation with `digitalZoomRatio`.
- **Contracts and backup**: Output JSON validation against [spec/bundle.schema.json](../spec/bundle.schema.json), GPS coarsening determinism, InDesign CSV escaping, and `dry-library-backup.json` round-trip serialization.
