# 0010. Released prints: price, sold state and the Prints page

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

Grids have numbers and public pages ([0009](0009-issued-grids.md)), and a print spends its photos (the photo budget, [docs/08-editions.md](../docs/08-editions.md)). Until now a grid became a print only when mz exported the print file, so nothing could be offered for sale before it was printed. The prints are the product and need their own place on the site.

## Decision

- **Release makes a print.** mz releases a grid in Studio Prints. Release issues the grid (or takes its existing number), marks it `print: true` and spends its photos at that size. It is permanent. Exporting a print file releases it too, after the same confirmation.
- **Price is fixed at release.** €150 (2×2), €340 (3×3), €600 (4×4), in `web/lib/print-prices.json`. The Worker sets `priceEur`; a client value is ignored. Later price changes apply to later releases only.
- **Sold is a mark.** `sold` on the grid, set by mz in Studio. There is no checkout. A visitor leaves an email on the print page; mz answers and takes payment by hand.
- **The Prints page** (`/prints`, `/nl/prints`) shows released prints and how many the archive allows today: released plus still releasable, per size. The number grows with new photos.
- **Uniqueness claim.** "No two prints of one size share a photo." A photo can still be in one print of each size, and on any number of postcards and posts. Copy does not claim more.
- **Front page.** The archive stays at `/` until 12 prints are released. Then Prints takes `/`.

## Consequences

- A released grid cannot be withdrawn. A wrong tag on a released print stays wrong, so mz checks every photo before release.
- A plate that later leaves the archive drops off the print's page. Do not exclude a photo that is in a released print.
- Emails left on a print page sit in R2 `private/waitlist.json` with the print number. Studio lists them; nothing notifies mz.
- Online payment needs a new decision.
