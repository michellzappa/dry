# 0005. Live R2 publish and Worker archive

- **Status:** Accepted
- **Date:** 2026-12-07
- **Supersedes:** [0002-bundle-decoupling-and-r2-media.md](0002-bundle-decoupling-and-r2-media.md)

## Context

Under [0002-bundle-decoupling-and-r2-media.md](0002-bundle-decoupling-and-r2-media.md), publishing newly curated Specimens to the web required a manual folder export (`⌘E`), copying `specimens.json` into git, running `pnpm media:sync`, and redeploying `web/`. Because Apple Photos has no public server API, the macOS app must remain the bridge that reads `BikeBags`, crops plates, strips EXIF, and coarsens coordinates. Requiring a full git commit and static site rebuild for every curated bike creates unnecessary delay.

## Decision

Keep [spec/bundle.schema.json](../spec/bundle.schema.json) as the strict wire contract and make live Cloudflare R2 (`dry-media`) plus the `dry-archive` Worker (`https://dry.michellzappa.com`) the live store for curated data:

- `macos/` remains zero-dependency Swift and ImageIO-only. On every curation or curated Specimen edit (1.2s debounce), `Dry.app` renders EXIF-stripped sRGB JPEGs (`master.jpg`, `1600.jpg`, `800.jpg`) for changed plates and uploads only changed media plus `specimens.json` to authenticated Worker endpoints (`PUT /api/publish/media/:slug/:variant`, `PUT /api/publish/manifest`, `DELETE /api/publish/media/:slug`).
- `Dry.app` tracks incremental upload state locally in `~/Library/Application Support/Dry/live-sync-state.json`, keeping the SwiftData store schema unchanged.
- Publish requests authenticate with a bearer token stored in the macOS Keychain (`com.centaurlabs.dry.publish`) and verified in the Worker with constant-time SHA-256 comparison against the `DRY_PUBLISH_TOKEN` secret. The Worker fails closed (`503`) when the secret is missing.
- The `dry-archive` Worker serves live `/api/specimens.json` and `/media/images/:slug/:variant` directly from R2 (`MEDIA` binding), renders live HTML and Markdown twins for `/specimen/:slug`, and generates dynamic `/sitemap.xml`, `/robots.txt`, `/index.md`, `/map.md`, `/about.md`, `/llms.txt`, and `/llms-full.txt`.
- Offline `WebBundleExporter` and `PrintPackExporter` (`⌘E`) remain available in `Dry.app`.

## Consequences

- Curating or updating a Specimen in `Dry.app` updates `https://dry.michellzappa.com` immediately without git commits or Next.js rebuilds.
- `web/` deploys the application shell (`/` grid, `/map`, `/about`) once as static assets, while live Specimen rows, images, and `/specimen/:slug` pages load live data from R2.
- The `dry-media` R2 bucket and `DRY_PUBLISH_TOKEN` secret must exist before live publishing works.
