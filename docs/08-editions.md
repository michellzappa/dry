# Editions: grids, prints and the finite game

Status: working strategy, 2026-12-16. Counts come from the live archive on that date and change when photos are added or labelled. Rules that Studio or the Worker enforce say so.

## Two games

- **Infinite game: the archive.** The site, the map, Instagram posts, Reels and postcards. It never ends. Any combination of photos is allowed, and the same photo can appear any number of times.
- **Finite game: prints.** Signed, numbered one-of-one prints. A print run has a known end. The supply grows only when mz photographs and labels more bikes.

## The unit: a grid

A grid is 4, 9 or 16 photos (2×2, 3×3, 4×4). Its rules come in four steps, and each step only narrows the one before.

**1. Which photos join grids.** All of these hold:

- The bag is on the saddle and whole, sharp enough to read, and nobody is riding. Photos that fail this by eye are listed in `web/lib/print-exclude.json`.
- The photo is large enough to print (the resolution floor).
- Its saddle facing, bag and bike brand come from mz or the review, not from an unchecked on-device guess ([adr/0017](../adr/0017-bag-box-from-review.md)).
- It was taken by daylight. A night shot is one taken with the sun more than 4° below the horizon over Amsterdam ([adr/0018](../adr/0018-no-night-photos-in-grids.md)).

A photo that joins no grid stays in the archive and on the map.

**2. What one grid shares:**

- **Saddle facing**: left or right.
- **Bag**: the store when the bag has a store label, else the bag colour.
- **Bike brand**, or all unlabelled.

**3. How photos are picked.** The photos that share the three values form a **family**. Inside a family, Studio cuts grids from photos that look alike: the bag at about the same scale, in a similar scene. Bags in one grid stay within 2.5 times of each other in scale. Inside a grid, photos are in hue order.

**4. What is frozen.** Once a grid has a number, its photos never change and later rules do not apply to it.

The prints are not launched yet. Until launch, released grids are test data: mz can have them cleared, and numbering starts again at 001. From launch on, a release is permanent.

Enforced: steps 1 and 2 live in `web/lib/print-rules.ts`. Studio builds grids with them and the Worker refuses a new grid that breaks them. Step 3 is Studio only.

## Grid identity

A grid gets its identity the first time it is exported ([adr/0009](../adr/0009-issued-grids.md)):

- **Number**: Grid No. 001, 002 and so on, one series for all sizes, in issue order. A number is never reused.
- **Issue date**: the Amsterdam date of the first export.
- **Page**: `dry.amsterdam/grid/<id>` with the photos, the rule, the issue date and the capture span.
- **Frozen**: the photos of an issued grid never change.

Enforced: the Worker stores issued grids in R2 `data/grids.json` and returns the same number when the same set of photos is exported again.

## Prints

**The grid is the one-of-one.** Each issued grid is printed once, signed, and sold once. Its photos can appear in other prints (see the uniqueness rule below).

The grid size sets the print size, so a single photo has about the same physical size in every print:

| Grid | Print | Export resolution |
|---|---|---|
| 2×2 | 40×50 cm | 300 dpi |
| 3×3 | 60×75 cm | 240 dpi |
| 4×4 | 80×100 cm | 200 dpi |

A print is the photos on white paper. Under the grid it carries only mz's name, bottom left, and its short address, `dry.amsterdam/p/<code>`, with a QR code to it, bottom right ([adr/0013](../adr/0013-minimal-print-face.md), [adr/0015](../adr/0015-short-print-address.md), [adr/0016](../adr/0016-artist-name-on-print.md)). The 4-character code is given at release. The print carries no number. Its page holds the rest: number, size, issue date, rule and capture span.

Enforced: Studio Prints exports only an issued strict grid. A free pick, or a grid that fails to issue, exports nothing. "Print file" on a released print draws it again from its frozen photos. The photos are frozen, their crop is not: a later re-crop in Dry changes the file.

Prices: €150 (2×2), €340 (3×3), €600 (4×4), unframed, shipping paid by the buyer. They live in `web/lib/print-prices.json`. Prices rise as numbers sell. Earlier numbers keep their price.

Each size earns about the same per photo (€37.50 to €37.78), so one photo is worth at most about €113 across its three prints.

## Release and sale

A grid goes on sale when mz releases it in Studio Prints ([adr/0010](../adr/0010-released-prints.md)). Release fixes the number, the price and the photos. `dry.amsterdam/prints` shows a dot per print possible today and the released prints. A released print has its own page, with a form to ask about it. mz takes payment by hand and marks the print sold in Studio.

The first release is 12 prints, 4 of each size. When 12 are released, Prints becomes the front page.

## Marketplaces

mz lists released prints on Facebook Marketplace and Marktplaats (decided 2026-12-17). A secondhand market is where the bikes and bags already live, so selling a one-off there is part of the work. On Facebook, Muse (Meta's agent) answers buyers, and the ad says so: mz photographs, prints and signs, the machine answers and does not haggle.

- Studio Prints > Listing gives the ad in Dutch or English, the rules to paste to Muse and a square picture. The words live in `web/lib/listing-copy.json`.
- Prints are made after they sell (decided 2026-12-17, no test print first). The ad says it is early and to allow about two weeks.
- Payment is a request mz sends from the ING business account. The personal Tikkie app is not for business use.
- "Copy Muse skill" gives Muse the standing steps; each listing brings its own rules.
- The price is fixed. Buyers go to the print's page, with `src=fbm` or `src=marktplaats`.
- The picture is the print file. Replace it with a photo of a printed one once one exists.
- A sale means taking the print's ads down everywhere, then Studio > Mark sold.

## Uniqueness: making prints finite

How many prints the archive allows depends on how many photos two prints of the same size may share. Each rule is a packing problem: with "share at most *s*", no group of *s* + 1 photos may appear in two prints, which gives a hard ceiling.

| Rule for prints of one size | 2×2 | 3×3 | 4×4 | Finite in practice |
|---|---|---|---|---|
| Exact set of photos differs | ~4.6 million | ~1.2 trillion | ~3×10¹⁷ | No |
| Share at most half the photos | ≤ 56,406 | ≤ 615,199 | ≤ 100 million | No |
| Share at most 1 photo | ≤ 1,527 | ≤ 247 | ≤ 70 | Yes |
| **Share no photo (photo budget)** | **94** | **34** | **16** | **Yes: 144 prints** (the count on 2026-12-16; `/prints` shows today's) |

**Rule: the photo budget** (decided 2026-12-16). A photo appears in at most one print of each size, so in at most 3 prints. The edition is finite now (144 prints), easy to state, and checkable on each grid page. It grows only with new photos: in the last 12 months mz added 156 photos, and about two thirds of photos land in a grid.

Instagram posts and postcards stay free: any issued grid may reuse any photo. Only a print spends its photos.

Enforced: releasing or exporting a print marks its grid as a print in `data/grids.json` (`print: true`, `printedAt`, `priceEur`). The Worker refuses a print that shares a photo with another print of the same size. Studio Prints offers only grids cut from photos in no print of that size, and shows how many prints are left at each size. A release cannot be undone.

## Release

Supply is not the limit. Demand and pacing are. Release a few grids at a steady rhythm rather than the whole edition at once. Release more only when the released ones sell.

## Growing the edition

- Label saddle facing on the 105 sharp photos without it. They are in no grid today.
- Label store on bags that have none. Unlabelled bags fall back to colour families, which look less uniform.
- Keep photographing.

## Print files and the lab

Studio Prints renders the print file at the print size and tags it for the lab: the PNG carries its print resolution (300 dpi for 2×2, 240 for 3×3, 200 for 4×4) and sRGB. "Download test file" and "Download print PNG" also upload the file to R2 (`private/print-files/`) and list a **lab link** under the controls: `dry.amsterdam/f/<token>/<file>`. Anyone with the link can download that one file, so send it only to the lab. Links are not indexed and never appear on public pages. The list lives in R2 `private/print-files.json`; only a Studio session can read it.

## Measuring channels

Every channel links with a source tag: `dry.amsterdam/?src=<tag>`, lowercase letters, digits and dashes. The Worker keeps the first tag a visitor arrives with for 180 days and stores it with their waitlist signup (`src`, plus `slot` for the form placement). A signup with no tag is `direct`.

Enforced: print QR codes carry `src=print`. Postcard QR codes carry the QR source set in Studio Postcards (default `card`; use one tag per stack, such as `card-athenaeum`).

## Open decisions

- Lab and paper: pick the lab for a 40×50 cm print (WhiteWall or Belvedere) before the first sale. There is no test print first. Studio Prints has "Print file" on every released print.
- The release rhythm after the first 12.
- A certificate of authenticity, and online payment.
- The book: print run size and the number of preorders that triggers it.
