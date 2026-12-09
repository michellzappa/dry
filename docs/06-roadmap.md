# Roadmap and open decisions

Phases 0 through 3 are built, plus live R2 publishing and the on-device tagging model. The archive is live at `https://dry.michellzappa.com` (Worker `dry-archive`, R2 bucket `dry-media`). [MILESTONES.md](MILESTONES.md) lists the active work.

## Phases

| Phase | Scope | State |
|---|---|---|
| **0: Calibration and geo data** | Real EXIF fixtures from both phones; `scripts/fetch-amsterdam-geo.mjs`; taxonomy checked against real sightings | Done |
| **1: macOS curator** | XcodeGen project, SwiftData store and JSON backup, PhotoKit watcher, EXIF extraction with iCloud retry, `ClusterEngine`, `AmsterdamGeoResolver`, Catalog and Inspector | Done. The first Triage and Catalog modes merged into one Catalog screen on 2026-12-08 |
| **2: Exporters and tagging** | `WebBundleExporter`, `PrintPackExporter`, on-device tagging model with auto-accept and duplicate grouping | Done. The planned cloud AI assist was replaced by the on-device model ([0006](../adr/0006-on-device-vision-model.md)) |
| **3: Public web archive** | Next.js shell, Worker, R2 live publish, `/`, `/map`, `/specimen/[id]`, `/about`, share cards, Markdown twins, `/llms.txt`, Plausible proxy, dark mode | Done |
| **4: v1 refinements** | Weather enrichment (Open-Meteo), repeat-sighting links, `PHCloudIdentifier` relinking, print trim presets | Not started |

## Explicitly out

- App Store Connect packaging, notarized public installer, Sparkle updater, or macOS telemetry.
- Dedicated iOS capture app.
- Cloud AI calls on photos, and model guesses that overwrite human labels.
- Server-rendered web backend, user accounts, or comments on `web/`.

## Open decisions

- [x] **Photos Album title**: `BikeBags`.
- [x] **Web Archive domain**: `https://dry.michellzappa.com`.
- [x] **Tagging model**: on-device Apple Vision and OCR ([0006](../adr/0006-on-device-vision-model.md)).
- [ ] **First zine trim spec**: trim size, bleed millimeters, and RGB output format (TIFF or JPEG) before printing.
- [ ] **EXIF strings**:
  - `iPhone Air` 2x confirmed: `Model = "iPhone Air"`, `Lens = "iPhone Air back camera 5.96mm f/1.6"`, `FocalLenIn35mmFilm = 52`, `DigitalZoomRatio` absent, `Orientation = 6`, `PHAsset` dimensions already oriented (`3024x4032`).
  - `iPhone 15 Pro` 5x not yet checked across the full `BikeBags` album.
