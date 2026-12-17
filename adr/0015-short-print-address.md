# 0015. Short print address, no number on the paper

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

[0013](0013-minimal-print-face.md) printed the 8-character grid ID next to the QR code and had mz number each print in pencil. mz wants a shorter code that is part of an address, and no number on the print.

## Decision

- **Short code.** A print gets a 4-character code when it is released: lowercase letters and digits without 0, 1, i, l and o, so it reads unambiguously on paper. The Worker draws it at random, unique across prints, and stores it as `code` on the grid. Grids that are not prints have no code.
- **Printed address.** Under the grid, bottom right: `dry.amsterdam/p/<code>` and a QR code to `dry.amsterdam/p/<code>?src=print`. Nothing else.
- **Redirect.** `/p/<code>` answers `301` to the print's page `/grid/<id>`, keeping the query string. An unknown code is a 404.
- **No number on the paper.** The print carries no grid number and no `1/1`, printed or by hand. This supersedes the "By hand" line of 0013. The number lives on the print's page.

## Consequences

- `/p/<code>` is permanent: every printed address depends on it.
- A code is fixed at release, like the photos and the price ([0010](0010-released-prints.md)).
- 31⁴ (about 920,000) codes leave room for any edition the archive can make.
