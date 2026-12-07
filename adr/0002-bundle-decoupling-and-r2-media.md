# 0002. Bundle decoupling and R2 media

- **Status:** Superseded by [0005-live-r2-publish-and-worker-archive.md](0005-live-r2-publish-and-worker-archive.md)
- **Date:** 2026-12-07

## Context

The repository holds both a personal native macOS curator app (`macos/`) and a public static web archive (`web/`). Linking Swift models directly to Next.js build logic creates tight coupling, and committing hundreds of high-resolution cropped images to git bloats repository history. Additionally, macOS `ImageIO` (`CGImageDestination`) writes JPEG and TIFF natively without external dependencies, whereas native WebP encoding requires bundling third-party C libraries such as `libwebp`.

## Decision

Decouple `macos/` and `web/` strictly at [spec/bundle.schema.json](../spec/bundle.schema.json).

- `macos/` exports a standalone Bundle containing `specimens.json` plus EXIF-stripped sRGB JPEGs (`master.jpg`, `1600.jpg`, `800.jpg`).
- `macos/` uses `ImageIO` only and keeps zero third-party Swift dependencies.
- `web/` commits `web/data/specimens.json` to git and validates it with Zod at build time.
- Exported image files are excluded from git and uploaded to Cloudflare R2 (`dry-media`), where Cloudflare Images serves WebP or AVIF variants at the edge.

## Consequences

- `macos/` builds with Apple system frameworks only.
- `web/` deploys from `main` as a lightweight Cloudflare Worker with static HTML assets and zero git binary bloat.
- An explicit upload command (`pnpm media:sync`) is needed after exporting new Specimens so R2 holds matching image files before deploying `web/`.
