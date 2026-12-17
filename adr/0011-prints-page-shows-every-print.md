# 0011. The Prints page shows every print

- **Status:** Superseded by 0012
- **Date:** 2026-12-17

## Context

[0010](0010-released-prints.md) listed only released prints on `/prints`. With nothing released, the page was empty. The prints are the product, and the archive already allows every one of them.

## Decision

`/prints` shows every print the archive allows today, by size: released prints first, then the grids still free to release. An unreleased print shows its photos, rule and price, says "Not released", and has no number, page or QR code. This replaces the Prints page rule in 0010. The rest of 0010 stands.

## Consequences

- An unreleased set can change when a photo is added or a tag changes. The page says so while nothing is released.
- Tags that the model guessed show in public before mz has checked them.
