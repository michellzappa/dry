# Dry

Dry is an open-source exhibition archive and native macOS curator by Michell Zappa documenting expensive electric bikes in Amsterdam with disposable plastic bags pulled over their saddles.

Live archive: [dry.michellzappa.com](https://dry.michellzappa.com)
Source repository: [github.com/michellzappa/dry](https://github.com/michellzappa/dry)

## System layout

| Surface | Role | Path |
|---|---|---|
| Shared contracts | Canonical taxonomy and export bundle schema | [spec/taxonomy.json](spec/taxonomy.json), [spec/bundle.schema.json](spec/bundle.schema.json) |
| macOS curator | Reads Apple Photos via PhotoKit without copying files, clusters bursts, resolves Amsterdam neighborhoods offline, predicts bag tags on-device with Vision, frames 4:5 plates, and publishes to R2 | `macos/` |
| Public web archive | Static Next.js archive, central Amsterdam Leaflet map on PDOK tiles, build-time share cards, Markdown twins, and Cloudflare Worker + R2 (`dry-media`) | `web/` |
| Print Pack | Bleed-expanded plates, InDesign Data Merge CSV, and preflight report | Exported by `macos/` |

## Verification

Run `./scripts/verify --all` (or `./scripts/verify --changed`) to check shared contracts, changelog and feature maps, Worker syntax, TypeScript/Next.js static export + `og:image` share cards, and macOS Swift tests on macOS.

## Documentation

- [Overview and glossary](docs/00-overview.md)
- [Requirements](docs/01-requirements.md)
- [Domain model](docs/02-domain-model.md)
- [Architecture and GeoJSON pipeline](docs/03-architecture.md)
- [Triage UI, shortcuts, and camera calibration](docs/04-triage-and-ui.md)
- [Export contracts and web archive](docs/05-export-and-web.md)
- [Milestones](docs/MILESTONES.md) and [Roadmap](docs/06-roadmap.md)

## Architecture decisions

- [0001. PhotoKit reference over library copy](adr/0001-photokit-reference-over-copy.md)
- [0002. Bundle decoupling and R2 media](adr/0002-bundle-decoupling-and-r2-media.md) (Superseded by 0005)
- [0003. Optional AI suggestions boundary](adr/0003-optional-ai-suggestions-boundary.md)
- [0004. Public GPS coarsening](adr/0004-public-gps-coarsening.md)
- [0005. Live R2 publish and Worker archive](adr/0005-live-r2-publish-and-worker-archive.md)

## License

MIT. See [LICENSE](LICENSE).
