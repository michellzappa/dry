# AGENTS.md

Operational guide for every coding agent in this repository. `CLAUDE.md` imports this file. Edit rules here.

## House factory

- Standards and shared playbooks live in `michellzappa/factory` (`~/Dev/factory`).
- Target playbook: `targets/dry.md` in `michellzappa/factory`.
- Vendored tools live in `vendor/factory/`, updated with `node ~/Dev/factory/tools/sync.mjs .`. Never edit `vendor/factory/` directly.

## What this repository holds

Dry is a personal macOS curator app and live open-source web archive (`https://dry.michellzappa.com`) for electric bikes in Amsterdam wearing plastic bags over their saddles.

Current status: Phase 1 Curator, Phase 2 Exporters, Phase 3 Web Archive, and Live R2 Auto-Sync are built. See [docs/06-roadmap.md](docs/06-roadmap.md) and [docs/MILESTONES.md](docs/MILESTONES.md).

## Running checks

- Full gate: `./scripts/verify --all` (or `./scripts/verify --changed`)
- Spec sync check: `node scripts/sync-spec.mjs --check`
- Factory changelog & feature checks: `node vendor/factory/changelog.mjs --check && node vendor/factory/features.mjs --check`
- macOS core tests and XcodeGen: `cd macos && swift test && xcodegen generate`
- Web typecheck and static build: `cd web && pnpm typecheck && pnpm build`
- Web Worker deploy and live checks: `cd web && pnpm exec wrangler deploy && pnpm check:live && node ../vendor/factory/site-check.mjs https://dry.michellzappa.com --core /,/map,/about`

## Where things live

- [docs/](docs/00-overview.md) holds the product and technical specification, plus [docs/MILESTONES.md](docs/MILESTONES.md).
- [adr/](adr/template.md) holds one numbered file per architecture decision. Never rewrite an accepted ADR. Copy [adr/template.md](adr/template.md) to the next number and supersede it.
- [spec/taxonomy.json](spec/taxonomy.json) and [spec/bundle.schema.json](spec/bundle.schema.json) are the single source of truth shared by `macos/` and `web/`.
- `macos/` holds the SwiftUI app generated from `macos/project.yml`.
- `web/` holds the Next.js static archive, build-time share cards, and Cloudflare Worker.
- `scripts/` holds Amsterdam GeoJSON fetch scripts and verification scripts.
- `changelog/` and `features.json` track user-visible updates and surface parity per the factory standards.

## Invariants

- `macos/` is a personal tool for mz only. Do not add App Store scaffolding, Sparkle updater, or external analytics.
- Dry never modifies, writes to, or deletes assets in Apple Photos.
- `macos/` and `web/` communicate only through [spec/taxonomy.json](spec/taxonomy.json) and exported bundles that pass [spec/bundle.schema.json](spec/bundle.schema.json).
- Never commit exported image binaries, private library backups, or publish tokens to git. Curated metadata (`data/specimens.json`) and plates live in Cloudflare R2 (`dry-media`), uploaded by `Dry.app` using the Keychain and Worker `DRY_PUBLISH_TOKEN` secret boundary (fail-closed on the Worker if unset).
- AI suggestions stay separated from human-verified labels until confirmed. Strip EXIF and GPS metadata from downscaled JPEG previews before upload.
- Public web copy passes through `~/.claude/skills/humanizer`, uses no em dashes, and computes all counts dynamically from `/api/specimens.json`.
- `macos/project.yml` is the source of truth for XcodeGen. Never edit `.xcodeproj` by hand.
- Run heavy `xcodebuild` commands on `mz-mini` through `remote-build`. Do not run heavy Xcode builds on the laptop.
- `web/` uses `pnpm`, Next.js App Router (`output: "export"`), React 19, TypeScript, Tailwind CSS, and Zod. Runtime scripts use Node built-ins; build-time share cards use `satori`, `@resvg/resvg-js`, `jpeg-js`, and `@fontsource/inter`.
- `macos/` uses zero third-party Swift dependencies.
