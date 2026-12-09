# 0006. On-device Vision model for tagging

- **Status:** Accepted
- **Date:** 2026-12-09
- **Supersedes:** [0003-optional-ai-suggestions-boundary.md](0003-optional-ai-suggestions-boundary.md)

## Context

[0003](0003-optional-ai-suggestions-boundary.md) planned an optional cloud vision API, called one photo at a time with the `A` key in a Triage view. During the first real curation pass (about 600 sightings), mz did not tag photos one at a time. mz corrected guesses in bulk. A per-photo cloud call was too slow, cost money, and sent pixels off the Mac. The Triage view and the `A` shortcut were then removed when Dry became one Catalog screen.

## Decision

Dry tags sightings with an on-device model that learns from mz's corrections. Nothing leaves the Mac to make a guess.

1. **Features:** `OnDeviceBagMLService` extracts, per Specimen, an Apple Vision feature print, a 24-bin HSV histogram of the saddle area, and Dutch and English OCR tokens. It caches them in `bag-ml-cache.plist` in Application Support, keyed by a fingerprint of the Hero Capture and Framing.
2. **Classifier:** `BagMLClassifier` (DryCore, pure Swift) predicts `bagOrigin` with k-nearest-neighbour and class-prototype similarity over hand-labelled examples, fused with an OCR brand lexicon. It predicts `bagColor` from the histogram and `bikeBrand` from similarity plus OCR.
3. **Human labels win:** A value that mz set always beats a model guess. The model trains only on hand-verified labels. Labels set by bulk auto-accept stay out of training until mz confirms or changes them.
4. **Guesses publish with provenance:** `WebPlateBuilder.resolveEffectiveTags` merges human labels and confident model guesses into the effective tags. The Mac UI, the web filters and `specimens.json` all use these tags. The Bundle records the source (`human` or `model`) of each of these tags, and the confidence of a model bag origin, so the public site can show which tags are guesses.
5. **Measured trust:** The Model sheet reports leave-one-out accuracy, and precision at each auto-accept level (80, 85, 90 or 95%), before mz accepts guesses in bulk. Every bulk accept has a one-step undo.
6. **No cloud path in the workflow:** The cloud suggestion code from 0003 (`VisionSuggestionService`, `SuggestionParser`, the AI Assist section in Settings, `Specimen.pendingSuggestionJSON`) has no UI trigger. It is scheduled for removal in the app cleanup milestone.

## Consequences

- Tagging is free, offline and fast enough to rerun after every correction.
- Guesses can be wrong in public. The `model` provenance in the Bundle and the confidence thresholds are the safeguard, not a review gate.
- Model quality depends on mz tagging a few examples per brand. The Model sheet shows the training distribution so that gaps are visible.
- Removing the cloud path also removes a SwiftData field. That change needs a schema migration step and a backup round-trip check.
