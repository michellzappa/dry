# 0016. Artist name on the print

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

[0015](0015-short-print-address.md) left only the short address and the QR code under the grid. mz wants their name on the print.

## Decision

- Bottom left, under the grid, on the same line and in the same type as the address: the artist's name, read from `siteCopy.authorName` in `web/lib/site-copy.json`.
- Bottom right stays as 0015 has it: `dry.amsterdam/p/<code>` and the QR code.
- Test files carry the name too.

## Consequences

- A print shows three things outside the photos: the name, the address and the QR code.
- A change to `authorName` changes later print files, never a print already made.
