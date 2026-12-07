# AGENTS.md

Operational guide for every coding agent in this repository. `CLAUDE.md` imports this file. Edit rules here.

## What this repository holds

Dry is a personal macOS curation app and a live public web archive (`https://dry.michellzappa.com`) for Amsterdam bicycle saddles covered in plastic bags.

Current status: Phase 1 Curator, Phase 2 Exporters, Phase 3 Web Archive, and Live R2 Auto-Sync are built. See [docs/06-roadmap.md](docs/06-roadmap.md).

## Running checks

- Sync check: `node scripts/sync-spec.mjs --check`
- macOS core tests and XcodeGen: `cd macos && swift test && xcodegen generate`
- Web typecheck and static build: `cd web && pnpm typecheck && pnpm build`
- Web Worker deploy and live check: `cd web && pnpm exec wrangler deploy && pnpm check:live`
- Offline bundle import and R2 sync (optional): `cd web && pnpm import:bundle && pnpm media:sync`

## Where things live

- [docs/](docs/00-overview.md) holds the product and technical specification.
- [adr/](adr/template.md) holds one numbered file per architecture decision. Never rewrite an accepted ADR. Copy [adr/template.md](adr/template.md) to the next number and supersede it.
- [spec/taxonomy.json](spec/taxonomy.json) and [spec/bundle.schema.json](spec/bundle.schema.json) are the single source of truth shared by `macos/` and `web/`.
- `macos/` holds the SwiftUI app generated from `macos/project.yml`.
- `web/` holds the Next.js static archive and Cloudflare Worker.
- `scripts/` holds Amsterdam GeoJSON fetch scripts and verification scripts.

## Invariants

- `macos/` is a personal tool for mz only. Do not add App Store scaffolding, Sparkle updater, or telemetry.
- Dry never modifies, writes to, or deletes assets in Apple Photos.
- `macos/` and `web/` communicate only through [spec/taxonomy.json](spec/taxonomy.json) and exported bundles that pass [spec/bundle.schema.json](spec/bundle.schema.json).
- Never commit exported image binaries or publish tokens to git. Curated metadata (`data/specimens.json`) and plates live in Cloudflare R2 (`dry-media`), uploaded directly by `Dry.app` using the Keychain/Worker `DRY_PUBLISH_TOKEN` secret boundary (fail-closed on the Worker if unset).
- AI triage suggestions run on demand only. Strip EXIF and GPS metadata from downscaled JPEG previews before upload. Never overwrite user-entered fields without confirmation.
- Public web copy passes through `~/.claude/skills/humanizer`, uses no em dashes, and computes all counts dynamically from `/api/specimens.json`.
- `macos/project.yml` is the source of truth for XcodeGen. Never edit `.xcodeproj` by hand.
- Run heavy `xcodebuild` commands on `mz-mini` through `remote-build`. Do not run heavy Xcode builds on the laptop.
- `web/` uses `pnpm`, Next.js App Router (`output: "export"`), React 19, TypeScript, Tailwind CSS, and Zod. Build and check scripts use Node built-ins only.
- `macos/` uses zero third-party Swift dependencies.
