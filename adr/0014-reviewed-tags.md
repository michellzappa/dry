# 0014. Reviewed tags beside the library

- **Status:** Accepted
- **Date:** 2026-12-17
- **Amends:** [0006-on-device-vision-model.md](0006-on-device-vision-model.md)

## Context

Prints group photos by tags, and most tags were model guesses. A random sample of 60 photos showed that about one in three bag colour guesses was wrong, mainly white bags tagged orange. The colour guess reads a fixed rectangle in the middle of the photo, not the bag. mz asked to clean the data without tagging by hand.

## Decision

1. A cloud model reviewed every published plate once, without seeing the existing tags. The plates are public and EXIF-stripped.
2. The result lives in `reviewed-tags.json` in Application Support, not in the store and not in this repository.
3. Order of trust: mz's own label, then a reviewed tag, then the model guess. The value `none` drops a guess.
4. Reviewed tags never train the on-device model. The Bundle records them as `model`.
5. A reviewed tag replaces a hand label only where mz agreed, listed per field in `replaces`.

Scored against mz's hand labels: saddle facing 107 of 108, bike brand 48 of 52 where the review was sure. Bag colour and bag origin differ more, mostly on naming (`clear` against `white`, `unbranded` against `produce`).

## Consequences

- Deleting the file and publishing again removes every reviewed tag.
- Photos added after the review get on-device guesses only. The colour guess is still poor.
- 0006 still holds for the app: it makes no cloud call.
