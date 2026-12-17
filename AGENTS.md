# AGENTS.md

Operational guide for every coding agent in this repository. `CLAUDE.md` imports this file. Edit rules here.

## House factory

- Standards and shared playbooks live in `michellzappa/factory` (`~/Dev/factory`).
- Target playbook: `targets/dry.md` in `michellzappa/factory`.
- Vendored tools live in `vendor/factory/`, updated with `node ~/Dev/factory/tools/sync.mjs .`. Never edit `vendor/factory/` directly.

## What this repository holds

Dry is a personal macOS curator app and live open-source web archive (`https://dry.amsterdam`, with `dry.michellzappa.com` redirecting 301) for electric bikes in Amsterdam wearing plastic bags over their saddles.

Current status: Phases 0 to 3, live R2 publishing and the on-device tagging model are built, and the 2026-12-09 cleanup is done. See [docs/MILESTONES.md](docs/MILESTONES.md) and [docs/06-roadmap.md](docs/06-roadmap.md).

## Running checks

- Full gate: `./scripts/verify --all` (or `./scripts/verify --changed`)
- Spec sync check: `node scripts/sync-spec.mjs --check`
- Factory changelog & feature checks: `node vendor/factory/changelog.mjs --check && node vendor/factory/features.mjs --check`
- macOS core tests and XcodeGen: `cd macos && swift test && node ../vendor/factory/version.mjs --xcconfig macos/Version.xcconfig && xcodegen generate`
- Install the Mac app (Release, on mz-mini, signed with Developer ID): `./scripts/install-mac`
- Web typecheck and static build: `cd web && pnpm typecheck && pnpm build`
- Web Worker deploy and live checks: `cd web && pnpm exec wrangler deploy && pnpm check:live && node ../vendor/factory/site-check.mjs https://dry.michellzappa.com --core /,/map,/about`

## Where things live

- [docs/](docs/00-overview.md) holds the product and technical specification, plus [docs/MILESTONES.md](docs/MILESTONES.md). Start with [docs/03-architecture.md](docs/03-architecture.md) for the file map. [docs/learnings.md](docs/learnings.md) is blog source material, not a spec.
- [docs/08-editions.md](docs/08-editions.md) holds the print strategy: grids, one-of-one prints, sizes and the uniqueness rule. Financial projections are private and live outside the repo.
- [adr/](adr/template.md) holds one numbered file per architecture decision. Never rewrite an accepted ADR. Copy [adr/template.md](adr/template.md) to the next number and supersede it.
- [spec/taxonomy.json](spec/taxonomy.json) and [spec/bundle.schema.json](spec/bundle.schema.json) are the single source of truth shared by `macos/` and `web/`.
- `macos/` holds the SwiftUI app generated from `macos/project.yml`.
- `web/` holds the Next.js static archive, build-time share cards, and Cloudflare Worker.
- `scripts/` holds Amsterdam GeoJSON fetch scripts, verification scripts and `review-plates.mjs`, the Claude review of new plates ([adr/0017](adr/0017-bag-box-from-review.md)). Run it after each batch of new photos, then reopen Dry.app.
- `changelog/` and `features.json` track user-visible updates and surface parity per the factory standards.

## Invariants

- `macos/` is a personal tool for mz only. Do not add App Store scaffolding, Sparkle updater, or external analytics.
- Dry never modifies, writes to, or deletes assets in Apple Photos.
- `macos/` and `web/` communicate only through [spec/taxonomy.json](spec/taxonomy.json) and exported bundles that pass [spec/bundle.schema.json](spec/bundle.schema.json).
- Never commit exported image binaries, private library backups, or publish tokens to git. Curated metadata (`data/specimens.json`) and plates live in Cloudflare R2 (`dry-media`), uploaded by `Dry.app` using the Keychain and Worker `DRY_PUBLISH_TOKEN` secret boundary (fail-closed on the Worker if unset).
- Tag guesses run on the Mac only ([adr/0006](adr/0006-on-device-vision-model.md)). A human label always wins over a model guess. The model trains only on hand-verified labels, never on its own or auto-accepted guesses. A one-off review lives in `reviewed-tags.json` in Application Support and sits between the hand label and the model guess ([adr/0014](adr/0014-reviewed-tags.md)). Every published plate is EXIF-stripped.
- Web pages follow [docs/07-style-guide.md](docs/07-style-guide.md). Use its tokens and control classes (`IndexSelect`, `.choice`, `.toggle`, `.action`, `.text-action`). Never style a control inline or add a color outside the tokens.
- The public site is named **Dry Amsterdam**. Read the name from `siteCopy.siteName` in `web/lib/site-copy.json`; never hard-code it. The Mac app and the repository stay `Dry`.
- Public web copy passes through `~/.claude/skills/humanizer`, uses no em dashes, and computes all counts dynamically from `/api/specimens.json`.
- `macos/project.yml` is the source of truth for XcodeGen. Never edit `.xcodeproj` by hand.
- The Mac app version is in `VERSION` (house [versioning standard](https://github.com/michellzappa/factory/blob/main/standards/versioning.md)). The build number is the commit count. `vendor/factory/version.mjs --xcconfig` writes the gitignored `macos/Version.xcconfig`. Never write a version or build number in `project.yml`. Change `VERSION` only when mz names a new version.
- Run heavy `xcodebuild` commands on `mz-mini` through `remote-build`. Do not run heavy Xcode builds on the laptop.
- `web/` uses `pnpm`, Next.js App Router (`output: "export"`), React 19, TypeScript, Tailwind CSS, and Zod. Runtime scripts use Node built-ins; build-time share cards use `satori`, `@resvg/resvg-js`, `jpeg-js`, and `@fontsource/inter`. Studio draws grid QR codes with `qrcode-generator`.
- `macos/` uses zero third-party Swift dependencies.

## Traps

- **Tests and live app data.** `Dry.app` keeps its store, backup, `bag-ml-cache.plist`, `live-sync-state.json` and `app-status.json` in `~/Library/Application Support/Dry/`. Tests must inject their own paths and `UserDefaults`. `PhotoIngestionService` detects XCTest and skips the default status path. Never let a test write next to the real library.
- **Toy fixtures hide lag.** The real album has 600+ Specimens. Do not do per-tile SwiftData fetches, main-actor image decodes, or synchronous backup encodes in view bodies. Check performance claims against the real library size, not a two-record fixture.
- **Subtract, do not add.** mz wants one screen. Do not add a new mode, sheet, review queue or approval step to fix an edge case. Fix it inside the Catalog or the Inspector, or remove the path that causes it.
- **Never exact coordinates in public.** The public GPS policy is the constant `coarsen10m`. Do not add a setting for it. The Worker refuses `gpsPolicy: "exact"`.
- **Publish by default.** Every non-excluded Specimen is live. Do not add a manual approval gate before publishing.
- **Public IDs.** The site never shows `dry-0001` slugs or numbering. Public routes use the opaque 8-character ID; old slug URLs redirect with `301`.
- **The web build reads the live site.** The home share card is made at build time from the plates in `web/lib/share-wall.json`. The build fails if `dry.amsterdam` is unreachable or fewer than 14 of those plates are published. Ids after the first 14 are spares.
- **Faceted counts.** Filter option counts on Mac and web apply every other active filter. Keep both surfaces on the same rule when filters change.
- **Issued grids are frozen.** A grid's number, ID and plates never change after issue ([adr/0009](adr/0009-issued-grids.md)), and a rule added later never applies to it. Which photos join grids and what they share lives once, in `web/lib/print-rules.ts`: Studio builds with it and the Worker checks with it.
- **A release is permanent.** Releasing or exporting a print spends its photos and fixes its price ([adr/0010](adr/0010-released-prints.md)). Never issue a grid with `print: true` against the live Worker to try something. Until launch, mz treats released grids as test data and may ask for them to be cleared (2026-12-17); clear them only on that ask. Prices live in `web/lib/print-prices.json`.
- **Effective tags are shared.** The Mac grid, the web filters and `specimens.json` all read `WebPlateBuilder.resolveEffectiveTags`. Change the publish thresholds there, nowhere else.
- **Swift 6.0 CI type-checker.** The macOS CI job (`macos-15`, `swift test`) uses an older toolchain than the laptop. Long chained expressions can time out its type-checker. Split them into named intermediate values.
