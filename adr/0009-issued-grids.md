# 0009. Issued grids: frozen, numbered, public

- **Status:** Accepted
- **Date:** 2026-12-16

## Context

Studio builds strict grids (same saddle facing, bag and bike brand) for IG posts, postcards and prints. It computes them live from `data/specimens.json`. A new plate or a changed label moves plates between grids, so a live grid has no stable identity. A printed number, URL or date needs one.

## Decision

- **Issuing freezes a grid.** The first export of a strict grid (Send to Murmur, PNG download, postcard print) issues it. Re-exporting the same plates returns the same grid. A free pick (filters, not a strict grid) is never issued.
- **Storage.** `data/grids.json` in R2 `dry-media` holds every issued grid: opaque `id` (8 lowercase hex characters), `number`, `size` (4, 9 or 16), `rule` (the facing, bag and bike filter), `label`, `plateIds` (Specimen IDs, in display order), `issuedAt` (ISO date, Europe/Amsterdam) and `shareImage` (R2 key). The Worker writes it with an ETag check so two issues cannot take the same number.
- **Numbering.** One series across all sizes, in issue order: Grid No. 001, 002 and so on. Numbers are never reused or renumbered. This is an edition number. The rule that the site never shows `dry-0001` Specimen numbering still holds.
- **Date.** A grid shows its issue date and, as metadata, the capture span of its plates.
- **Public page.** `/grid/:id` and `/nl/grid/:id` are server-rendered by the Worker, like Specimen pages. Each page shows the number, size, rule, issue date, capture span and districts, links every plate to its Specimen page, and shares an 800×1000 JPEG of the grid that Studio renders at issue time.
- **Auth.** `POST /api/grids/issue` needs the Studio session or the publish token, and fails closed when `DRY_PUBLISH_TOKEN` is unset. The Worker checks that every plate ID is live and that the count matches the size.
- **Exports carry the identity.** Postcard and print footers show the number, issue date and short URL. The postcard and print QR codes link to the grid page. The IG caption gets the number and the URL.

## Consequences

- A grid's URL and number survive archive changes. A plate that later leaves the archive drops out of the page; the grid keeps its number.
- `grids.json` is a second public data file in R2 next to `specimens.json`. The Mac app does not read or write it.
- Studio gains one network call per first export. When it fails, the export still runs without a number, and Studio says so.
