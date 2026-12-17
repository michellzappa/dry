# 0012. The Prints page counts prints as dots

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

[0011](0011-prints-page-shows-every-print.md) put a poster for every possible print on `/prints`. mz never meant the page to show every print, only which ones exist.

## Decision

`/prints` shows a dot matrix by size: one dot per print the archive allows today. A released print is a filled dot that links to its permanent page. The others are open dots with no link. Posters show for released prints only, under the matrix. This supersedes 0011.

## Consequences

- Only a released print has a permalink, because only a released grid is frozen ([0009](0009-issued-grids.md)). An open dot has no fixed set of photos yet.
- With nothing released the page has no photos.
