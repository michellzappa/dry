# Domain model

## Entities

Dry models two primary entities (`Specimen` and `Capture`) and one configuration entity (`ExportPreset`) in SwiftData. Model predictions are not stored in SwiftData: see [Derived data](#derived-data).

### Specimen

A Specimen represents one sighted electric bike and its saddle cover.

| Field | Type | Purpose |
|---|---|---|
| `id` | `UUID` (unique) | Primary local and exported identifier. |
| `slug` | `String?` (unique when set) | Internal stable key assigned on first publish (for example `dry-0001`). Immutable once assigned. It names the R2 media folder and the backup row. The public site never shows it and routes by an opaque 8-character ID instead. |
| `statusRaw` | `String` | Persistence backing for `status`: `inbox` (UI label `Auto`), `curated` (`Refined`), `archived` (`Excluded`). Every non-excluded Specimen publishes. |
| `capturedAt` | `Date` | Earliest `creationDate` among member Captures. |
| `curatedAt` | `Date?` | Timestamp when status first changed to `curated`. |
| `heroCaptureId` | `String?` | `localIdentifier` of the selected Hero Capture. |
| `clusterLocked` | `Bool` | Locks cluster membership after manual split or merge. |
| `buurtCode` | `String?` | Resolved Gemeente Amsterdam Buurt code. |
| `buurtName` | `String?` | Resolved Gemeente Amsterdam Buurt name. |
| `wijkCode` | `String?` | Resolved Gemeente Amsterdam Wijk code. |
| `wijkName` | `String?` | Resolved Gemeente Amsterdam Wijk name. |
| `stadsdeelCode` | `String?` | Resolved Gemeente Amsterdam Stadsdeel code. |
| `stadsdeelName` | `String?` | Resolved Gemeente Amsterdam Stadsdeel name. |
| `neighborhoodOverride` | `String?` | User-supplied neighborhood label that overrides automatic lookup. |
| `geoStatusRaw` | `String` | One of `resolved`, `outsideAmsterdam`, `missingCoordinates`, `manualOverride`. |
| `bikeBrand` | `String?` | Canonical ID from [spec/taxonomy.json](../spec/taxonomy.json) or custom local string. |
| `bagOrigin` | `String?` | Canonical ID from `taxonomy.json` or custom local string. |
| `bagType` | `String?` | Canonical ID from `taxonomy.json` or custom local string. |
| `bagColor` | `String?` | Canonical ID from `taxonomy.json` or custom local string. |
| `integrityRaw` | `String?` | Canonical integrity value (`intact`, `torn`, `waterlogged`, `textile`). |
| `bikeStateRaw` | `String?` | `parked` or `mounted`. Used to plan book spreads. |
| `saddleFacingRaw` | `String?` | `left` or `right`. Used to pair plates on book spreads. |
| `notes` | `String?` | Optional field notes. |
| `cropX` | `Double` | Normalized left edge (`0.0...1.0`) in oriented Hero Capture space. |
| `cropY` | `Double` | Normalized top edge (`0.0...1.0`) in oriented Hero Capture space. |
| `cropWidth` | `Double` | Normalized width (`0.0...1.0`) in oriented Hero Capture space. |
| `cropHeight` | `Double` | Normalized height (`0.0...1.0`) in oriented Hero Capture space. |
| `rotationDegrees` | `Double` | Straighten angle (`-15.0...15.0`, default `0.0`). |
| `aspectRatioRaw` | `String` | Framing ratio lock (`4:5`, `1:1`, `3:4`). |
| `pendingSuggestionJSON` | `Data?` | Legacy slot for the cloud AI suggestion from [0003](../adr/0003-optional-ai-suggestions-boundary.md). Nothing writes it from the UI. Removal planned ([0006](../adr/0006-on-device-vision-model.md)). |
| `captures` | `[Capture]` | Child Captures (`deleteRule: .nullify` when reassigned; manual cleanup deletes empty Specimens). |

### Capture

A Capture corresponds 1:1 to a `PHAsset` in the watched Album.

| Field | Type | Purpose |
|---|---|---|
| `localIdentifier` | `String` (unique) | `PHAsset.localIdentifier` on the current macOS Photos library. |
| `cloudIdentifier` | `String?` | `PHCloudIdentifier.stringValue` for recovery across libraries or Macs. |
| `originalFilename` | `String?` | Original filename from `PHAssetResource`. |
| `creationDate` | `Date` | Capture timestamp from `PHAsset` or EXIF `DateTimeOriginal`. |
| `latitude` | `Double?` | WGS84 latitude in decimal degrees. |
| `longitude` | `Double?` | WGS84 longitude in decimal degrees. |
| `horizontalAccuracy` | `Double?` | CoreLocation horizontal accuracy in meters when present. |
| `orientedPixelWidth` | `Int` | Pixel width after applying EXIF orientation (`1...8`). |
| `orientedPixelHeight` | `Int` | Pixel height after applying EXIF orientation (`1...8`). |
| `exifStatusRaw` | `String` | One of `pending`, `extracted`, `failed`. |
| `missingFromPhotos` | `Bool` | True when the asset is no longer found in the watched Album. |
| `cameraModel` | `String?` | Value of `kCGImagePropertyTIFFModel`. |
| `lensModel` | `String?` | Value of `kCGImagePropertyExifLensModel`. |
| `focalLengthMm` | `Double?` | Physical focal length in millimeters. |
| `focalLength35mm` | `Int?` | 35mm equivalent focal length from `kCGImagePropertyExifFocalLenIn35mmFilm`. |
| `digitalZoomRatio` | `Double?` | Value of `kCGImagePropertyExifDigitalZoomRatio`. |
| `exposureTime` | `Double?` | Shutter duration in seconds. |
| `fNumber` | `Double?` | Aperture f-stop. |
| `iso` | `Int?` | ISO sensitivity rating. |
| `colorProfileName` | `String?` | Embedded ICC profile name (for example Display P3 or sRGB). |
| `cameraProfileRaw` | `String` | Classified Camera Profile (`iphone15Pro5x`, `iphoneAir2x`, `other`). |
| `specimen` | `Specimen?` | Parent Specimen reference. |

### ExportPreset

ExportPreset stores reusable export settings for Bundle and Print Pack targets.

| Field | Type | Purpose |
|---|---|---|
| `id` | `UUID` (unique) | Preset identifier. |
| `name` | `String` | Display name (for example `Web Archive Default` or `A5 Zine 3mm Bleed`). |
| `targetRaw` | `String` | Export target (`web` or `print`). |
| `aspectRatioRaw` | `String` | Output ratio (`4:5`, `1:1`, `3:4`). |
| `longEdgePx` | `Int` | Target long-edge pixel count for raster outputs (`1600` for 2x web, full-res `0` for print). |
| `bleedMm` | `Double` | Bleed margin in millimeters for `print` presets (default `3.0`). |
| `dpi` | `Int` | Target print density (default `300`). |
| `colorSpaceRaw` | `String` | Target ICC profile (`srgb` or `displayP3`). |
| `formatRaw` | `String` | Output file format (`jpeg` or `tiff`). |
| `gpsPolicyRaw` | `String` | Coordinate export rule (`coarsen150m`, `buurtCentroid`, `exact`, `omit`). |

## Data invariants

Preserve these seven rules. Each one fixed a defect in the first prototype:

1. **Oriented pixel coordinates**: `PHAsset.pixelWidth` and `PHAsset.pixelHeight` report raw sensor dimensions before EXIF orientation (`1...8`). Portrait shots stored rotated (`5...8`) transpose width and height. Always compute `orientedPixelWidth` and `orientedPixelHeight` from ImageIO orientation so Framing coordinates and resolution warnings match the displayed image.
2. **ImageIO `NSNumber` bridging**: ImageIO returns CFNumber values for `FocalLenIn35mmFilm`, `DigitalZoomRatio`, `FNumber`, and `ISOSpeedRatings`. Bridge numeric fields through `NSNumber` (`doubleValue` or `intValue`) rather than direct Swift `as? Int` or `as? Double` casts, which drop fractional or typed values silently.
3. **iCloud offload retry state**: When `requestImageDataAndOrientation` fails or returns `nil` because a photo is still downloading from iCloud, mark `exifStatus = .pending` or `.failed` and schedule a retry pass. Never freeze an offline asset as `.other`.
4. **Anchor-based clustering**: Compare incoming Captures against each Specimen's cluster anchor (first Capture timestamp and centroid or first GPS coordinate), not against every existing Capture in the Specimen. Single-linkage chaining across all Captures merges a whole row of parked bicycles along a canal railing into one Specimen.
5. **Album removal and cluster locking**: Never delete local Captures or Specimens when an asset leaves the Album in Photos; set `missingFromPhotos = true` and surface a missing badge. Set `clusterLocked = true` whenever a user splits or merges a Specimen so later sync passes never regroup those Captures.
6. **Cascade delete safety**: The prototype placed `@Relationship(deleteRule: .cascade)` on `Specimen.captures`. Deleting an empty Specimen after moving its Captures to another Specimen during a merge risks cascading across pending SwiftData saves. Use `.nullify` on `Specimen.captures`, reassign `capture.specimen` first, and delete empty Specimens only after reassignment commits.
7. **Automatic JSON library backup**: PhotoKit `localIdentifier` values are scoped to one local Photos database. Write a complete `dry-library-backup.json` mirror alongside SwiftData after saves so curation work recovers if the Photos library or SwiftData store is rebuilt.

## Derived data

These values are computed, not curated. They never overwrite a Specimen field by themselves.

- **Feature record** (`BagMLFeatureRecord`): Vision feature print, saddle HSV histogram and OCR tokens for one Specimen, cached in `bag-ml-cache.plist`.
- **Prediction** (`BagMLPrediction`): ranked bag origin candidates with confidence and source (`visual`, `ocr`, `combined`), plus a color and a bike brand prediction.
- **Effective tags** (`EffectiveSpecimenTags`): the value shown and published for each tag. The human value wins. Otherwise a confident model guess fills in, marked as `model` in the Bundle.
- **Time of day**: a bucket derived from `capturedAt` in Amsterdam time, used as a filter on Mac and web.
- **Auto-accepted origins**: IDs of Specimens whose `bagOrigin` was set by a bulk auto-accept and is not yet confirmed (`UserDefaults` `dry.bagMLAutoAcceptedIDs`). They publish marked as `model` and stay out of training.
