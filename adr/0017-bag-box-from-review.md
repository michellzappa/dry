# 0017. Bag box from the plate review

- **Status:** Accepted
- **Date:** 2026-12-17
- **Amends:** [0014-reviewed-tags.md](0014-reviewed-tags.md)

## Context

Grids put plates together by tags, then by subject scale. The scale was the area of the Vision attention-saliency box, which grows with a busy street, not with the bag. On the live set it ran backwards: small bags read as close-ups (issue #41). The on-device colour guess reads a fixed rectangle in the middle of the frame. Some bags also sit off-centre in their crop.

Apple Vision cannot find the bag on its own. Tested on 24 plates on 2026-12-17: the foreground instance mask outlines the whole bike, and the image classifier scores bagged saddles near zero. A cloud review drew tight bag boxes on 10 of 10 test plates and spotted a bag lying on the ground.

mz asked to clean the data without tagging by hand.

## Decision

1. `scripts/review-plates.mjs` runs the 0014 review again for every plate that has no bag box. It runs `claude -p` on mz's Mac, per batch of new photos. The reviewer sees only the public, EXIF-stripped plate, never the current tags.
2. Besides the tags, the review records a box around the bag (`bagBox`, in the source photo, with the hero capture it was measured on) and whether the bag is on the saddle (`bagOnSaddle`). Tags already in `reviewed-tags.json` stay.
3. The published subject scale is the share of the plate the bag box fills. A plate without a box publishes no scale.
4. At launch, Dry.app moves a crop once when the bag sits more than 12% of the frame off-centre. It moves the crop first and shrinks it only at the photo edge, to at most 85% of its width and never below the 1600 px floor. Simulated on the library on 2026-12-17, this moves 67 of 598 crops. `bag-centering.json` in Application Support keeps every old crop, and a photo in it is never moved again, so mz's own framing wins after that.
5. A plate is grid-ready only when the bag is on the saddle and its saddle facing, bag and bike brand come from mz or the review. The Bundle carries `ml.gridReady`. Studio and the Worker leave a plate that is not grid-ready out of grids. It stays in the archive.
6. Inside a family, Studio cuts grids of plates that look alike: bag scale first, then the scene on the archive similarity map. A grid whose bags differ more than 2.5 times in scale is not made.

## Consequences

- The review costs Claude usage on mz's subscription for each batch. New photos stay out of grids until it runs.
- Issued grids do not change ([0009](0009-issued-grids.md)). Unissued grids regroup.
- The on-device model still makes no cloud call ([0006](0006-on-device-vision-model.md)).
- Deleting `bagBox` entries and publishing again removes the scale; deleting `bag-centering.json` does not undo moved crops: its `from` values do.
