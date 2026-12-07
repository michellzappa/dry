# AGENTS.md

Operational guide for every coding agent in this repository. `CLAUDE.md` imports this file. Edit rules here.

## What this repository holds

Dry is a personal macOS curation app and a public static web archive for Amsterdam bicycle saddles covered in plastic bags.

Current status: Phase 1 Curator, Phase 2 Exporters, and Phase 3 public web archive (`web/`) are built. See [docs/06-roadmap.md](docs/06-roadmap.md).

## Running checks

- Sync check: `node scripts/sync-spec.mjs --check`
- macOS core tests and XcodeGen: `cd macos && swift test && xcodegen generate`
- Web typecheck and static build: `cd web && pnpm typecheck && pnpm build`
- Web bundle import and media sync: `cd web && pnpm import:bundle && pnpm media:sync`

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
- Never commit exported image binaries to git. Commit `specimens.json` metadata only, and sync images to Cloudflare R2.
- AI triage suggestions run on demand only. Strip EXIF and GPS metadata from downscaled JPEG previews before upload. Never overwrite user-entered fields without confirmation.
- Public web copy passes through `~/.claude/skills/humanizer`, uses no em dashes, and computes all counts from `specimens.json` at build time.
- `macos/project.yml` is the source of truth for XcodeGen. Never edit `.xcodeproj` by hand.
- Run heavy `xcodebuild` commands on `mz-mini` through `remote-build`. Do not run heavy Xcode builds on the laptop.
- `web/` uses `pnpm`, Next.js App Router (`output: "export"`), React 19, TypeScript, Tailwind CSS, and Zod. Build and check scripts use Node built-ins only.
- `macos/` uses zero third-party Swift dependencies.
