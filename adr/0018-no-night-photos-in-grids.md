# 0018. No night photos in grids, one rule module

- **Status:** Accepted
- **Date:** 2026-12-17
- **Amends:** [0017-bag-box-from-review.md](0017-bag-box-from-review.md)

## Context

Night photos carry orange street light and black backgrounds. In a grid of daylight photos one of them reads as a mistake. mz decided to leave night photos out.

The rule for which photos join a grid lived twice, in Studio and in the Worker, and the two had drifted: the Worker did not check the resolution floor.

## Decision

1. A photo taken with the sun more than 4° below the horizon over Amsterdam joins no grid. The sun's height comes from the capture time, so nothing is tagged by hand. On the archive of 2026-12-17 this is 21 of 606 photos. Photos taken between 0° and 4° below the horizon still look like daylight and stay.
2. Which photos join grids and what they share lives in `web/lib/print-rules.ts`. Studio and the Worker import it.
3. A rule added later never applies to an issued grid. The Worker checks plates only for a new grid, or when an issued grid first becomes a print.

## Consequences

- Unissued grids regroup. Issued grids stay as they are, night photos included.
- A fixed clock time would miss winter evenings and catch summer ones, so the rule does not use the hour.
- The book planner keeps its own time-of-day buckets. They group pages and do not exclude photos.
