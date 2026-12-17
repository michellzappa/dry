import Foundation

/// Framing decisions that follow the bag itself (adr/0017).
///
/// The bag box comes from the plate review, in normalized source-image
/// coordinates with a top-left origin, the same space as a crop.
public enum BagFraming {
    /// The share of the crop that the bag fills (0...1): the real subject scale.
    public static func coverage(of bag: NormalizedRect, in crop: NormalizedRect, imageWidth: Double, imageHeight: Double) -> Double? {
        let ix = max(bag.x, crop.x)
        let iy = max(bag.y, crop.y)
        let ax = min(bag.x + bag.width, crop.x + crop.width)
        let ay = min(bag.y + bag.height, crop.y + crop.height)
        guard ax > ix, ay > iy, crop.width > 0, crop.height > 0 else { return nil }
        let inside = (ax - ix) * (ay - iy)
        let area = crop.width * crop.height
        let value = min(max(inside / area, 0), 1)
        return (value * 10_000).rounded() / 10_000
    }

    /// How far the bag centre sits from the crop centre, as a share of the crop side (0 is centred).
    public static func offset(of bag: NormalizedRect, in crop: NormalizedRect) -> Double {
        let dx = (bag.x + bag.width / 2 - (crop.x + crop.width / 2)) / max(crop.width, 1e-9)
        let dy = (bag.y + bag.height / 2 - (crop.y + crop.height / 2)) / max(crop.height, 1e-9)
        return max(abs(dx), abs(dy))
    }

    /// A crop of the same shape that puts the bag nearer the centre, or nil when the bag is
    /// already central enough or no allowed crop helps.
    ///
    /// The crop first moves. It shrinks only when the photo edge stops it, never below
    /// `minScale` of its width and never below `floorPx` on the long edge, so a print keeps its
    /// resolution. The whole bag stays inside the new crop.
    public static func recentered(
        crop: NormalizedRect,
        bag: NormalizedRect,
        imageWidth: Double,
        imageHeight: Double,
        tolerance: Double = 0.12,
        minScale: Double = 0.85,
        floorPx: Double = 1600
    ) -> NormalizedRect? {
        guard imageWidth > 0, imageHeight > 0, crop.width > 0, crop.height > 0 else { return nil }
        let before = offset(of: bag, in: crop)
        guard before > tolerance else { return nil }

        let bagCentreX = bag.x + bag.width / 2
        let bagCentreY = bag.y + bag.height / 2
        let longEdge = { (w: Double, h: Double) in max(w * imageWidth, h * imageHeight) }

        var best: (rect: NormalizedRect, offset: Double)?
        var scale = 1.0
        while scale >= minScale - 1e-9 {
            let w = crop.width * scale
            let h = crop.height * scale
            if scale < 1, longEdge(w, h) < floorPx { break }
            let x = min(max(bagCentreX - w / 2, 0), 1 - w)
            let y = min(max(bagCentreY - h / 2, 0), 1 - h)
            let rect = NormalizedRect(x: x, y: y, width: w, height: h)
            let fits = bag.x >= x - 1e-9 && bag.y >= y - 1e-9
                && bag.x + bag.width <= x + w + 1e-9 && bag.y + bag.height <= y + h + 1e-9
            if fits {
                let after = offset(of: bag, in: rect)
                // Each smaller crop must centre the bag clearly better to cost resolution.
                if best == nil || after < best!.offset - 0.03 {
                    best = (rect, after)
                }
                if after <= tolerance / 2 { break }
            }
            scale -= 0.05
        }

        guard let best, before - best.offset >= 0.06 else { return nil }
        return best.rect
    }
}
