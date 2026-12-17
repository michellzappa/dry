# 0013. Minimal print face: photos, code, QR code

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

[0009](0009-issued-grids.md) put the grid number, issue date, rule, capture span and short URL in the print footer, on an off-white background. On the test file, mz found the text too much and the off-white a tint: on cotton paper the off-white prints as ink across the whole sheet. No print was released when this changed.

## Decision

- **Paper white.** A print file has a white background and no hairline around the photos. The only ink outside the photos is the code and the QR code.
- **Code and QR code only.** Under the grid, bottom right: the grid ID (8 hex characters) and a QR code to `dry.amsterdam/grid/<id>?src=print`. No number, size, date, rule or URL text. The grid page carries all of that.
- **By hand.** mz signs each print in pencil in the bottom margin, on the left, with the grid number and `1/1`.
- **Test files** carry the code `test` and a QR code to the Prints page.
- This supersedes the print part of "Exports carry the identity" in 0009. Postcards and IG posts keep their footers.

## Consequences

- The on-screen previews (`PrintPoster`, Studio, `/prints`) show the same face as the paper, white.
- A print without its page loses its metadata. The page is permanent ([0009](0009-issued-grids.md)), so the QR code is enough.
