# Export contracts and web archive

## Web Archive Bundle (`web` target)

`LivePublishService` (live, to R2) and `WebBundleExporter` (offline folder) both build the Bundle through `WebPlateBuilder`, so both match [spec/bundle.schema.json](../spec/bundle.schema.json). `macos/` and `web/` share no code and communicate only through this Bundle.

### Inclusion and slug stability

- Publish every non-excluded Specimen (`status != .archived`, covering both `Auto` and `Refined` states) by default.
- Allocate an immutable internal `slug` (`dry-0001`, `dry-0002`, ...) on first publish as the stable R2 media storage key and backup key. The public website does not show catalog numbering; it identifies plates by neighborhood and capture date and routes public pages by opaque 8-character specimen IDs with `301` redirects from legacy slugs.
- Publish effective tags. The per-Specimen `ml` object records the source (`human` or `model`) of `bagOrigin`, `bagColor` and `bikeBrand`, and the confidence of a model `bagOrigin`.
- Include optional `mlSummary` at the manifest root and optional `ml` metadata per Specimen (`bagOriginSource`, `bagOriginConfidence`, `bagColorSource`, `bikeBrandSource`, `dominantColorHex`, 2D PCA coordinates, and OCR tokens) to power `/about` without separate endpoints.

### Media variants

For each curated Specimen, `CropRenderer` renders the straightened, cropped Hero Capture into sRGB JPEG files with EXIF and GPS metadata stripped:

| Variant | Long edge | Purpose |
|---|---|---|
| `master.jpg` | Full cropped pixels | Stored on R2 as source for Cloudflare Images or print archive |
| `1600.jpg` | `1600px` max (2x retina) | High-density web plate and detail view |
| `800.jpg` | `800px` max (1x web) | Typological grid thumbnail |

**ImageIO WebP note**: macOS `ImageIO` (`CGImageDestination`) writes JPEG, PNG, HEIC, and TIFF natively without third-party dependencies, and does not encode WebP directly. `macos/` exports clean sRGB JPEGs to preserve zero Swift dependencies (see [0005. Live R2 publish and Worker archive](../adr/0005-live-r2-publish-and-worker-archive.md)). Cloudflare Images serves WebP or AVIF automatically to supported browsers on the edge.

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

The public site runs on `https://dry.michellzappa.com`:

- **Framework**: Next.js App Router with `output: "export"`, React 19, TypeScript, Tailwind CSS, Zod, and `pnpm`.
- **Hosting**: Cloudflare Worker (`dry-archive`) with static shell assets (`assets.directory` pointing to `web/out`), custom domain route `dry.michellzappa.com`, and `workers_dev: false`.
- **Live R2 sync**: Cloudflare R2 bucket (`dry-media`, bound as `MEDIA`) holds live `data/specimens.json` and `images/<slug>/{master,1600,800}.jpg`. `Dry.app` (`LivePublishService`) debounces changes (1.2s), uploads changed plates concurrently in batches of 4 with checkpoints every 20 plates, skips isolated missing assets cleanly in multi-plate batches, and writes `specimens.json` to authenticated `/api/publish/*` routes using the Keychain/Worker `DRY_PUBLISH_TOKEN` secret (fail-closed if unset).
- **Analytics**: cookieless Plausible through first-party Worker routes `/api/script.js` and `/api/event` (see [analytics.md](analytics.md)).
- **Appearance**: light and dark themes follow `prefers-color-scheme`, including the Leaflet map.
- **Live client & Worker routes**: `LiveArchiveProvider` fetches `/api/specimens.json` on load and window focus, updating `/`, `/map`, and `/about` without site rebuilds. The Worker serves `/specimen/[id]` (with `301` redirects from legacy `/specimen/dry-0001` links), Markdown twins (`<route>.md`), `/sitemap.xml`, `/robots.txt`, `/llms.txt`, and `/llms-full.txt` directly from R2. Offline export (`pnpm import:bundle`, `pnpm media:sync`) remains supported.

### Routes

| Route | Purpose |
|---|---|
| `/` | Typological grid reading live `/api/specimens.json`, with faceted filter counts (bag origin, color, bike brand, neighborhood, time of day, bike state, facing, integrity, camera profile) and sort |
| `/map` | Interactive central Amsterdam street-and-canal map with live sighting markers, district filters, and optional neighborhood outlines |
| `/specimen/[id]` | Plate view with high-res image, taxonomy table with tag provenance, camera specs, and previous/next navigation. The Worker renders it from live R2 data; the static build only prerenders the fallback Bundle |
| `/about` | Project colophon, methodology note, and live aggregate counts computed from `/api/specimens.json` |

### Static build and live checks

- Shell routes (`/`, `/map`, `/about`) render full HTML inside `<main>` without requiring client JavaScript for initial layout and methodology text, while `postbuild.mjs` verifies `<main>` and zero em/en dashes, renders share cards through `og-cards.mjs` (satori and resvg), and exports `_shell-assets.json` + `_taxonomy.json` for Worker SSR.
- `pnpm exec wrangler deploy` deploys the Worker and custom domain route; `pnpm check:live` verifies live HTTP responses, headers, twins, and unauthenticated `401` on `/api/publish/*`.
- Run all human-facing prose in `web/` through `~/.claude/skills/humanizer` and ensure zero em dashes appear in rendered text.
