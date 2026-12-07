# Triage UI, shortcuts, and camera calibration

## Window structure

The macOS app has two primary workspace modes controlled by segmented picker or keyboard shortcuts, plus a compact window toolbar.

- **Triage (`⌘1`)**: Single-Specimen editing workspace defaulting to `Live` (all non-excluded bikes) with tabs for `Auto`, `Refined`, `Excluded`, and `All`.
- **Catalog (`⌘2`)**: Uniform cropped grid and Amsterdam MapKit view for browsing and filtering all Specimens.
- **Toolbar**: Live sync badge, `Bikes` counter (`status != .archived`), `Bag ML` trainer (`⌘L`, with `Duplicates` review tab), Manual Sync button (`⇧⌘R`), Export button (`⌘E`), and Settings (`⌘,`).

## Triage layout

1. **Top metadata strip**: Specimen index (`14 / 38`), local capture timestamp, `Wijk · Buurt` pill (with missing-GPS or `outsideAmsterdam` indicator), Camera Profile pill (`15 Pro 5x` or `Air 2x`), and live effective cropped pixel dimensions with an amber warning badge when below the resolution floor.
2. **Center Framing canvas**: Displays the oriented Hero Capture inside an aspect-locked crop frame (default `4:5`, switchable to `1:1` or `3:4`). Supports corner drag, pan, straighten rotation (`-15` to `+15` degrees), and toggleable overlay guides:
   - Saddle silhouette ghost guide centered at consistent vertical proportion so wide/digital shots and tight telephoto shots align on the same visual horizon.
   - Rule-of-thirds grid.
   - No guide.
3. **Bottom Capture filmstrip**: Lists all Captures in the active Specimen ordered by `creationDate`. Shows `1` to `9` shortcut badges, Hero Capture ring, Camera Profile badge, missing-from-Photos indicator, and a Split button to detach a Capture into a new Specimen.
4. **Right compact inspector**:
   - `status` pill (`inbox`, `curated`, `archived`).
   - Neighborhood override field (shows resolved `Buurt` by default; editable override sets `geoStatus = manualOverride`).
   - Taxonomy comboboxes with keyboard autocomplete backed by [spec/taxonomy.json](../spec/taxonomy.json): `bikeBrand`, `bagOrigin`, `bagType`, `bagColor`, `integrity`. Users can accept an existing value or type a custom local value.
   - Short `notes` field.
   - Optional AI suggestion strip showing model status and one-click accept/dismiss controls when a `Suggestion` exists.

## Keyboard shortcuts

All triage shortcuts are non-conflicting with standard macOS system shortcuts. Never bind `⌘S` to split or merge; reserve `⌘S` for writing an immediate local save and backup snapshot.

| Shortcut | Action | Notes |
|---|---|---|
| `1` to `9` | Select Hero Capture | Disabled while typing inside text fields |
| `C` | Toggle crop editing mode | Disabled while typing inside text fields |
| `G` | Cycle framing guide | Saddle silhouette, rule-of-thirds, off |
| `R` | Reset Framing | Resets crop rect and straighten rotation |
| `⌥S` | Split selected Capture | Creates a new Specimen and sets `clusterLocked = true` |
| `⌘M` | Merge Specimens | Merges active Specimen with adjacent or selected Specimen and sets `clusterLocked = true` |
| `A` | Request AI Suggestion | Runs on-demand vision proposal on active Hero Capture |
| `⌘⇧A` | Accept all AI Suggestions | Applies ghost crop and empty suggested tags |
| `↩` | Mark `Refined` and advance | Use `⌘↩` when focus is inside a text field |
| `⌫` | Exclude and advance | Moves Specimen out of live archive (`⌘⌫` in text fields) |
| `J` / `→` | Next Specimen | Moves forward in active queue |
| `K` / `←` | Previous Specimen | Moves backward in active queue |
| `⌘Z` / `⇧⌘Z` | Undo / Redo | Covers Framing, Hero Capture pick, and status transitions |
| `⌘S` | Save and refresh backup | Flushes SwiftData and `dry-library-backup.json` |
| `⌘E` | Open Export sheet | Web Bundle or Print Pack |

## Two-camera calibration and resolution floor

Dry handles shots from two distinct optical setups:

- **iPhone 15 Pro (`iphone15Pro5x`)**: Native 5x optical tetraprism lens (`~120mm` 35mm equivalent), high telephoto compression, cleaner edge detail.
- **iPhone Air (`iphoneAir2x`)**: Single main sensor cropped in-camera via 2x digital zoom (`~48` to `52mm` equivalent, `DigitalZoomRatio ~ 2.0`), wider perspective and lower effective spatial detail.

### Phase 0 EXIF calibration rule

Before locking `ExifExtractor.classifyProfile`, extract real ImageIO dictionaries from sample photos taken by both phones in mz's Photos library during Phase 0. Verify exact keys and values for:

- `kCGImagePropertyTIFFModel`
- `kCGImagePropertyExifLensModel`
- `kCGImagePropertyExifFocalLenIn35mmFilm`
- `kCGImagePropertyExifDigitalZoomRatio`

### Effective optical resolution math

Check the print resolution floor (`1600px` long edge by default) against effective optical pixels rather than upscaled file pixels:

1. Compute rendered crop pixel width and height in oriented Hero Capture space, reduced by the inward scale margin required to keep straighten rotation corners inside the frame.
2. When `digitalZoomRatio > 1.0`, compute optical-equivalent dimension as `croppedLongEdgePx / digitalZoomRatio`.
3. Display both the output crop dimensions and the optical-equivalent warning when the effective dimension falls below the configured floor (`1600px`). Never block Web Bundle export; flag affected plates in the UI and in `print-report.txt`.

## Optional AI Suggestion UX

- **Manual trigger**: Pressing `A` sends one downscaled (for example `1024px` long edge) sRGB JPEG with all EXIF and GPS tags stripped to the configured vision provider.
- **Non-destructive preview**: Store proposals in `Specimen.pendingSuggestionJSON`. Render proposed crop as a dashed ghost frame on the canvas and proposed tags as muted chips beside empty inspector fields.
- **Explicit confirmation**: Never overwrite fields the user already populated. `⌘⇧A` (or clicking Accept) commits proposed values into Specimen fields and clears `pendingSuggestionJSON`. Pressing Dismiss or changing a field manually clears that pending suggestion.
- **Visible state**: Show loading progress, provider name, or failure message cleanly in the inspector footer.

## Catalog mode

- **View switch**: Toggle between uniform cropped thumbnail grid and interactive Amsterdam MapKit view using the same active filter set.
- **Filters**: `status`, `stadsdeel` / `wijk` / `buurt`, `bikeBrand`, `bagOrigin`, `bagType`, `bagColor`, `integrity`, `cameraProfile`, `missingFromPhotos`, and `belowResolutionFloor`.
- **Sort**: `capturedAt` newest or oldest first, `slug`, or `neighborhood`.
- **Navigation**: Double-clicking a tile or pressing `↩` on a selected Catalog item opens that Specimen in Triage (`⌘1`).

## Bag ML auto-accept

The Bag ML sheet can set Bag Origin on many untagged bikes at once, so mz only triages the uncertain ones.

- Pick a level (80, 85, 90 or 95%). A guess qualifies when its confidence reaches the level and it leads the next brand by at least 15 points.
- Next to the level, the sheet shows how often guesses at that level were right on bikes mz tagged by hand (leave-one-out). Trust the level only when that number is high.
- Accept sets the top guess on every qualifying bike in one step. Undo restores all of them.
- Auto-accepted labels stay out of training until mz confirms or changes them, so the model never learns from its own guesses. The Auto-Accepted filter lists them, lowest confidence first. Confirm, Teach Brand, or a change in Triage marks a label as checked.
- Auto-accepted labels publish to the live archive like any other label.
