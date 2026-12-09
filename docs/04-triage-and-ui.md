# Curation UI, shortcuts, and camera calibration

`Dry.app` has one window: the Catalog. Every edit happens there, in the Inspector sheet opened from it, or in the Model sheet. There is no separate Triage mode.

## Window structure

- **Toolbar**: `Bikes: N` (live count, `status != .archived`), the live sync status menu, Bag ML scan progress, `Model` (`⌘L`), Undo (`⌘Z`), Redo (`⇧⌘Z`), Save & Backup (`⌘S`), Sync (`⇧⌘R`), Settings (`⌘,`), and Export (`⌘E`).
- **Catalog**: the grid or map of sightings with the filter bar ([Catalog](#catalog)).
- **Footer**: shows only while something needs attention: Photos access denied, sync progress, the last sync summary, or an error.

On launch the app syncs the watched Album, then scans new or unscanned bikes with the on-device model, then publishes changes to the live site. mz does not need to start any of these steps.

## Catalog

- **Display**: `Grid` (uniform cropped 4:5 tiles from a RAM and disk thumbnail cache) or `Map` (Amsterdam MapKit). Both use the same filters.
- **Focus filter**: `All Live` (default), `Needs Brand`, `Model Guesses`, `Hand-Verified`, `Excluded`.
- **Filters**: bag origin and bag color (each with an `Unassigned` choice), neighborhood, bike brand, time of day, bike state (parked or mounted), facing (left or right, for book spreads), integrity, camera profile, and the toggles `Low Resolution`, `Missing from Photos` and `Has OCR Text`. A text search covers tags, OCR tokens and places.
- **Counts**: every option shows the number of bikes it would leave, given the other active filters (faceted counts). The web archive uses the same rule.
- **Sort**: `Newest`, `Oldest`, `Low Confidence`, `Neighborhood`.
- **Effective tags**: tiles, filters and counts use `WebPlateBuilder.resolveEffectiveTags`, so the Mac shows the same tags as `dry.michellzappa.com`. Model guesses show as blue pills with a confidence percentage. Hand-verified tags show a check mark.
- **Selection and bulk edits**: click, `⌘`-click, `⇧`-click and `⌘A` select tiles. The bottom bar and the right-click menu set Origin, Color, Brand, Bike State, Facing and Status, or `Confirm Model Tags` on the selection. One bulk edit is one undo step.
- **Confirm ML**: `Confirm N ML` turns the visible model guesses into hand-verified labels. It shows only when a filter narrows the grid.
- **Duplicates**: the `Duplicates` toggle groups likely repeat shots of the same bike ([Duplicate grouping](#duplicate-grouping)).
- **Review 1-by-1**: opens the Inspector on the selection, or on the first visible bike, and steps through the filtered queue.

Any correction or confirmation of `bagOrigin`, `bagColor` or `bikeBrand` retrains the on-device model at once (see [0006. On-device Vision model](../adr/0006-on-device-vision-model.md)). Similar untagged bikes update their guesses without a rescan.

## Inspector (Review 1-by-1)

The Inspector is a sheet that shows one Specimen at a time from the active Catalog queue.

- **Canvas mode**: `Inspect` (zoom and pan the saddle crop or the full photo, `1x`, `2x`, `4x`) or `Crop` (the Framing canvas).
- **Framing canvas**: aspect-locked crop frame (default `4:5`), corner drag, pan, straighten (`-15` to `+15` degrees), and guides (saddle silhouette, rule of thirds, off). The saddle guide keeps wide 2x shots and tight 5x shots on the same visual horizon.
- **Capture strip**: every Capture in the Specimen, ordered by `creationDate`. Click to pick the Hero Capture. `Split into New Specimen` detaches a Capture and sets `clusterLocked = true`.
- **Tag panel**: per-variable confidence bars for bag origin (top three candidates), bag color and bike brand, each with a `Confirm` button. Below: bike state and facing, integrity, notes, and neighborhood override.
- **Status**: `Restore` or `Exclude`.

## Keyboard shortcuts

Single-key shortcuts do nothing while a text field has focus.

| Where | Shortcut | Action |
|---|---|---|
| Window | `⌘L` | Open the Model sheet |
| Window | `⇧⌘R` | Sync the Album now |
| Window | `⇧⌘P` | Publish to the live site now |
| Window | `⌘Z` / `⇧⌘Z` | Undo / Redo (Framing, Hero pick, status, tags, bulk edits) |
| Window | `⌘S` | Save and write `dry-library-backup.json` |
| Window | `⌘E` | Open the Export sheet |
| Window | `⌘,` | Open Settings |
| Grid | `Space` or `↩` | Open the Inspector on the selection |
| Grid | `⌫` | Exclude the selected bikes |
| Grid | `⌘A` / `Esc` | Select all visible bikes / clear the selection |
| Inspector | `↩` | Confirm the visible tags and go to the next bike |
| Inspector | `⌫` | Exclude and go to the next bike |
| Inspector | `→` or `J` / `←` or `K` | Next / previous bike |
| Inspector | `1` `2` `3` | Set bag origin to model candidate 1, 2 or 3 |
| Inspector | `U` | Set bag origin to `Unbranded` |
| Inspector | `P` / `M` | Toggle bike state `Parked` / `Mounted` |
| Inspector | `L` / `R` | Toggle facing `Left` / `Right` (`R` in Inspect mode only) |
| Inspector, Inspect mode | `-` / `=` / `0` | Zoom out / zoom in / reset zoom |
| Inspector, Crop mode | `C` | Toggle crop editing |
| Inspector, Crop mode | `G` | Cycle the framing guide |
| Inspector, Crop mode | `R` | Reset Framing |
| Inspector | `Esc` | Close |

## Model sheet (`⌘L`)

- **Status**: model state, leave-one-out accuracy, `Scan Unscanned`, `Stop`, and `Export CreateML...` (writes a Create ML image dataset from hand-verified labels).
- **Training distribution**: hand-verified examples per brand. Tag three to five examples per common brand before bulk confirming, so that one brand does not dominate the guesses.
- **Auto-accept**: see [Bag ML auto-accept](#bag-ml-auto-accept).
- **Duplicates**: the same groups as the Catalog `Duplicates` toggle, with `Keep All` and `Keep & Merge Others`.

## Bag ML auto-accept

The Model sheet can set Bag Origin on many untagged bikes at once, so mz only reviews the uncertain ones.

- Pick a level (80, 85, 90 or 95%). A guess qualifies when its confidence reaches the level and it leads the next brand by at least 15 points.
- Next to the level, the sheet shows how often guesses at that level were right on bikes mz tagged by hand (leave-one-out). Trust the level only when that number is high.
- Accept sets the top guess on every qualifying bike in one step. Undo restores all of them.
- Auto-accepted labels stay out of training until mz confirms or changes them, so the model never learns from its own guesses. The auto-accepted IDs live in `UserDefaults` (`dry.bagMLAutoAcceptedIDs`). A confirmation or a change in the Inspector marks a label as checked.
- Auto-accepted labels publish to the live archive, marked as `model`.

## Duplicate grouping

`BagMLClassifier.findDuplicatePairs` flags two sightings as likely duplicates when they look alike in both the saddle crop and the full frame. A short time gap and a short distance raise the score, and matching tags raise it too. A conflict in bag origin or bag color rejects a pair unless the images are almost identical. Overlapping pairs join into connected groups.

- `Keep This One` (Catalog) or `Keep & Merge Others` (Model sheet) merges the other Specimens' Captures into the kept one and sets `clusterLocked = true`.
- `Keep All` dismisses the group. Dismissed pairs live in `UserDefaults` (`dry.dismissedDuplicatePairs`) and do not show again.

## Two-camera calibration and resolution floor

Dry handles shots from two distinct optical setups:

- **iPhone 15 Pro (`iphone15Pro5x`)**: Native 5x optical tetraprism lens (`~120mm` 35mm equivalent), high telephoto compression, cleaner edge detail.
- **iPhone Air (`iphoneAir2x`)**: Single main sensor cropped in-camera via 2x digital zoom (`~48` to `52mm` equivalent, `DigitalZoomRatio ~ 2.0`), wider perspective and lower effective spatial detail.

### EXIF calibration rule

`ExifParser` classifies the Camera Profile from these ImageIO keys. Check them against real photos from both phones before changing the rules:

- `kCGImagePropertyTIFFModel`
- `kCGImagePropertyExifLensModel`
- `kCGImagePropertyExifFocalLenIn35mmFilm`
- `kCGImagePropertyExifDigitalZoomRatio`

### Effective optical resolution math

Check the print resolution floor (`1600px` long edge by default, set in Settings) against effective optical pixels rather than upscaled file pixels:

1. Compute rendered crop pixel width and height in oriented Hero Capture space, reduced by the inward scale margin required to keep straighten rotation corners inside the frame.
2. When `digitalZoomRatio > 1.0`, compute optical-equivalent dimension as `croppedLongEdgePx / digitalZoomRatio`.
3. Flag plates below the floor with the `Low Resolution` filter and in `print-report.txt`. Never block web publishing.
