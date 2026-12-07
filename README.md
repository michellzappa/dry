# Dry

Dry is a photo archive of electric bikes in Amsterdam, like VanMoofs, with plastic bags over their saddles.

## System layout

| Surface | Role | Path |
|---|---|---|
| Shared contracts | Canonical taxonomy and export bundle schema | [spec/taxonomy.json](spec/taxonomy.json), [spec/bundle.schema.json](spec/bundle.schema.json) |
| macOS curator | Reads live Apple Photos album, clusters bursts, resolves Amsterdam neighborhoods, frames, tags, and exports | `macos/` (Phase 1 & 2 built) |
| Public web archive | Live archive at `https://dry.michellzappa.com` on Cloudflare Workers + R2 (`dry-media`) | `web/` (live R2 sync) |
| Print Pack | Color-managed TIFF or JPEG plates, InDesign merge CSV, and preflight report | Exported by `macos/` (Phase 2 built) |

## Documentation

- [Overview and glossary](docs/00-overview.md)
- [Requirements](docs/01-requirements.md)
- [Domain model](docs/02-domain-model.md)
- [Architecture and GeoJSON pipeline](docs/03-architecture.md)
- [Triage UI, shortcuts, and camera calibration](docs/04-triage-and-ui.md)
- [Export contracts and web archive](docs/05-export-and-web.md)
- [Roadmap and open decisions](docs/06-roadmap.md)

## Architecture decisions

- [0001. PhotoKit reference over library copy](adr/0001-photokit-reference-over-copy.md)
- [0002. Bundle decoupling and R2 media](adr/0002-bundle-decoupling-and-r2-media.md) (Superseded by 0005)
- [0003. Optional AI suggestions boundary](adr/0003-optional-ai-suggestions-boundary.md)
- [0004. Public GPS coarsening](adr/0004-public-gps-coarsening.md)
- [0005. Live R2 publish and Worker archive](adr/0005-live-r2-publish-and-worker-archive.md)

## Status

`Dry.app` macOS Curator and live web archive at `https://dry.michellzappa.com` are built with automatic incremental R2 sync. See [docs/06-roadmap.md](docs/06-roadmap.md) for optional Phase 4 items.
