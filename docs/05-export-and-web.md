# Export contracts and web archive

## Web Archive Bundle (`web` target)

`WebBundleExporter` writes a self-contained Bundle folder matching [spec/bundle.schema.json](../spec/bundle.schema.json). `macos/` and `web/` share no code and communicate only through this Bundle.

### Inclusion and slug stability

- Export only Specimens with `status == .curated` by default.
- Assign a stable `slug` (`dry-0001`, `dry-0002`, ...) on first curation and keep it immutable across future exports so public URLs never break.

### Media variants

For each curated Specimen, `CropRenderer` renders the straightened, cropped Hero Capture into sRGB JPEG files with EXIF and GPS metadata stripped:

| Variant | Long edge | Purpose |
|---|---|---|
| `master.jpg` | Full cropped pixels | Stored on R2 as source for Cloudflare Images or print archive |
| `1600.jpg` | `1600px` max (2x retina) | High-density web plate and detail view |
| `800.jpg` | `800px` max (1x web) | Typological grid thumbnail |

**ImageIO WebP note**: macOS `ImageIO` (`CGImageDestination`) writes JPEG, PNG, HEIC, and TIFF natively without third-party dependencies, and does not encode WebP directly. `macos/` exports clean sRGB JPEGs to preserve zero Swift dependencies (see [0002. Bundle decoupling and R2 media](../adr/0002-bundle-decoupling-and-r2-media.md)). Cloudflare Images serves WebP or AVIF automatically to supported browsers on the edge.

### Public GPS policy

Public Bundle exports default to `coarsen150m` so exact street addresses near private residences are not published (see [0004. Public GPS coarsening](../adr/0004-public-gps-coarsening.md)). Supported `gpsPolicy` settings in `ExportPreset`:

- `coarsen150m` (default): Deterministic snap to a ~150-meter grid cell in Amsterdam (~`0.00135` degrees latitude, `~0.0022` degrees longitude).
- `buurtCentroid`: Emit the center coordinate of the resolved `Buurt` polygon.
- `omit`: Strip `latitude` and `longitude`, keeping administrative names (`buurt`, `wijk`, `stadsdeel`) only.
- `exact`: Emit raw WGS84 coordinates (disabled by default; intended only for private archive backups).

## Print / Zine Pack (`print` target)

`PrintPackExporter` outputs files ready for InDesign Data Merge:

- **Plates**: Full-resolution color-managed TIFF (LZW compression) or quality-100 JPEG in Display P3 or sRGB (InDesign converts RGB plates to the press CMYK ICC profile on PDF export).
- **Bleed expansion**: Expand the normalized crop box outward by the configured bleed ratio (default `3mm` at `300` DPI on the target trim size) using surrounding source pixels from the original Capture before applying straighten rotation.
- **Sequential filenames**: Zero-padded sequence index plus sanitized taxonomy tokens, for example `001_vanmoof_albert-heijn_de-pijp.tif`.
- **Data merge CSV (`indesign-merge.csv`)**: UTF-8 CSV with `@image` relative file path column plus `slug`, `sequence`, `capturedDate`, `buurt`, `wijk`, `stadsdeel`, `bikeBrand`, `bagOrigin`, `bagType`, `bagColor`, `integrity`, and `cameraProfile`.
- **Preflight report (`print-report.txt`)**: Lists total plate count, bleed configuration, every plate whose source image lacks pixels for full bleed margins, and every plate whose optical-equivalent long edge falls below the configured resolution floor.

## Public web archive (`web/`)

The public site follows house web standards:

- **Framework**: Next.js App Router with `output: "export"`, React 19, TypeScript, Tailwind CSS, Zod, and `pnpm`.
- **Hosting**: Cloudflare Workers with static assets (`assets.directory` pointing to `web/out`), custom domain routes in `wrangler.jsonc`, and `workers_dev: false`.
- **Media storage**: Cloudflare R2 bucket (`dry-media`) stores exported `master.jpg`, `1600.jpg`, and `800.jpg` files keyed by Specimen `slug`. `web/data/specimens.json` is committed to git and validated at build time against a Zod schema matching [spec/bundle.schema.json](../spec/bundle.schema.json). A sync script (`pnpm media:sync`) uploads new or changed files from a local Bundle folder to R2.

### Routes

| Route | Purpose |
|---|---|
| `/` | Typological grid with client-side filter controls (by neighborhood, bike brand, bag origin, color, integrity, camera profile) and sort |
| `/map` | Interactive Amsterdam neighborhood map showing Specimen distribution per Buurt/Wijk and coarsened points synced with filters |
| `/specimen/[slug]` | Dedicated plate view with high-res zoomable image, full taxonomy metadata table, camera specs, and next/previous navigation |
| `/about` | Project colophon, methodology note, and live aggregate counts derived from `specimens.json` |

### Static build and quality gates

- Every route renders full HTML content inside `<main>` without requiring client JavaScript for initial text.
- Build scripts use Node built-ins only to generate and verify:
  - `sitemap.xml` and `robots.txt`
  - `1200x630` JPEG share cards (`og:image`)
  - Markdown twins (`<route>.md`) and `/llms.txt`
  - Zod schema validation on `web/data/specimens.json`
- Run all human-facing prose in `web/` through `~/.claude/skills/humanizer`, verify zero em dashes appear in rendered text, and ensure every aggregate count is read from `specimens.json` rather than typed by hand.
