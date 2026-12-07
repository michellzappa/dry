import Foundation

/// Supported Framing aspect ratio locks.
public enum AspectRatio: String, Codable, CaseIterable, Sendable {
    case fourByFive = "4:5"
    case oneByOne = "1:1"
    case threeByFour = "3:4"

    public var widthRatio: Double {
        switch self {
        case .fourByFive: return 4.0
        case .oneByOne: return 1.0
        case .threeByFour: return 3.0
        }
    }

    public var heightRatio: Double {
        switch self {
        case .fourByFive: return 5.0
        case .oneByOne: return 1.0
        case .threeByFour: return 4.0
        }
    }

    public var numericRatio: Double {
        widthRatio / heightRatio
    }

    public var displayLabel: String {
        rawValue
    }
}

/// Normalized rectangle (0.0...1.0) in oriented Hero Capture image coordinates.
public struct NormalizedRect: Codable, Equatable, Sendable {
    public static let minSize = 0.05
    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Clamps size into [0.05, 1.0] and origin inside image bounds.
    public func clamped() -> NormalizedRect {
        let clampedW = min(max(width, Self.minSize), 1.0)
        let clampedH = min(max(height, Self.minSize), 1.0)
        let clampedX = min(max(x, 0.0), 1.0 - clampedW)
        let clampedY = min(max(y, 0.0), 1.0 - clampedH)
        return NormalizedRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }

    /// Returns the largest centered crop inside oriented pixel dimensions matching aspectRatio.
    public static func centeredAspectCrop(
        imageWidth: Double,
        imageHeight: Double,
        aspectRatio: AspectRatio
    ) -> NormalizedRect {
        guard imageWidth > 0, imageHeight > 0 else {
            return .full
        }

        let imageRatio = imageWidth / imageHeight
        let targetRatio = aspectRatio.numericRatio

        let normWidth: Double
        let normHeight: Double

        if imageRatio >= targetRatio {
            // Image is wider than target aspect: full height fits, shrink normalized width.
            normHeight = 1.0
            normWidth = targetRatio / imageRatio
        } else {
            // Image is taller than target aspect: full width fits, shrink normalized height.
            normWidth = 1.0
            normHeight = imageRatio / targetRatio
        }

        let rect = NormalizedRect(
            x: (1.0 - normWidth) / 2.0,
            y: (1.0 - normHeight) / 2.0,
            width: normWidth,
            height: normHeight
        )
        return rect.clamped()
    }

    /// Returns a normalized crop preserving center while locking exact oriented pixel aspect ratio.
    public func enforcingAspectRatio(
        _ aspectRatio: AspectRatio,
        imageWidth: Double,
        imageHeight: Double
    ) -> NormalizedRect {
        guard imageWidth > 0, imageHeight > 0 else {
            return clamped()
        }

        let base = clamped()
        let cx = min(max(base.x + base.width * 0.5, 0.0), 1.0)
        let cy = min(max(base.y + base.height * 0.5, 0.0), 1.0)

        let targetRatio = aspectRatio.numericRatio
        let heightPerWidth = imageWidth / (targetRatio * imageHeight)
        guard heightPerWidth > 0 else { return base }

        let curWpx = base.width * imageWidth
        let curHpx = base.height * imageHeight

        var desiredW = (curWpx / max(curHpx, 1.0)) > targetRatio
            ? (curHpx * targetRatio) / imageWidth
            : base.width

        let maxW = min(1.0, 1.0 / heightPerWidth)
        let minW = min(max(Self.minSize, Self.minSize / heightPerWidth), maxW)
        desiredW = min(max(desiredW, minW), maxW)
        let desiredH = desiredW * heightPerWidth

        let finalX = min(max(cx - desiredW * 0.5, 0.0), 1.0 - desiredW)
        let finalY = min(max(cy - desiredH * 0.5, 0.0), 1.0 - desiredH)
        return NormalizedRect(x: finalX, y: finalY, width: desiredW, height: desiredH)
    }
}

/// Combined crop rectangle, straighten angle, and aspect lock for one Specimen.
public struct FramingState: Codable, Equatable, Sendable {
    public var crop: NormalizedRect
    public var rotationDegrees: Double
    public var aspectRatio: AspectRatio

    public init(
        crop: NormalizedRect,
        rotationDegrees: Double = 0.0,
        aspectRatio: AspectRatio = .fourByFive
    ) {
        self.crop = crop.clamped()
        self.rotationDegrees = min(max(rotationDegrees, -15.0), 15.0)
        self.aspectRatio = aspectRatio
    }
}

/// Output pixel and optical-equivalent resolution audit for print warnings.
public struct ResolutionAssessment: Equatable, Sendable {
    public let croppedWidthPx: Int
    public let croppedHeightPx: Int
    public let croppedLongEdgePx: Int
    public let effectiveOpticalLongEdgePx: Int
    public let floorPx: Int
    public let belowResolutionFloor: Bool

    public init(
        croppedWidthPx: Int,
        croppedHeightPx: Int,
        croppedLongEdgePx: Int,
        effectiveOpticalLongEdgePx: Int,
        floorPx: Int,
        belowResolutionFloor: Bool
    ) {
        self.croppedWidthPx = croppedWidthPx
        self.croppedHeightPx = croppedHeightPx
        self.croppedLongEdgePx = croppedLongEdgePx
        self.effectiveOpticalLongEdgePx = effectiveOpticalLongEdgePx
        self.floorPx = floorPx
        self.belowResolutionFloor = belowResolutionFloor
    }
}

/// Pure Framing geometry and optical resolution floor calculations.
public enum FramingCalculator {
    /// Exact inscribed scale factor <= 1.0 so rotated crops stay within source bounds.
    public static func rotationInscribedScale(
        degrees: Double,
        cropWidthPx: Double,
        cropHeightPx: Double
    ) -> Double {
        let clampedDegrees = abs(min(max(degrees, -45.0), 45.0))
        guard clampedDegrees > 0.0001, cropWidthPx > 0, cropHeightPx > 0 else {
            return 1.0
        }

        let theta = clampedDegrees * .pi / 180.0
        let cosT = cos(theta)
        let sinT = sin(theta)

        let scaleX = cropWidthPx / (cropWidthPx * cosT + cropHeightPx * sinT)
        let scaleY = cropHeightPx / (cropWidthPx * sinT + cropHeightPx * cosT)
        return min(min(scaleX, scaleY), 1.0)
    }

    /// Evaluates cropped output dimensions and optical-equivalent floor warning.
    public static func assessResolution(
        orientedWidth: Int,
        orientedHeight: Int,
        framing: FramingState,
        digitalZoomRatio: Double?,
        floorPx: Int = 1600
    ) -> ResolutionAssessment {
        let safeW = max(orientedWidth, 1)
        let safeH = max(orientedHeight, 1)

        let rawCropW = framing.crop.width * Double(safeW)
        let rawCropH = framing.crop.height * Double(safeH)
        let scale = rotationInscribedScale(
            degrees: framing.rotationDegrees,
            cropWidthPx: rawCropW,
            cropHeightPx: rawCropH
        )

        let croppedW = max(Int((rawCropW * scale).rounded()), 1)
        let croppedH = max(Int((rawCropH * scale).rounded()), 1)
        let croppedLongEdge = max(croppedW, croppedH)

        let zoom = max(digitalZoomRatio ?? 1.0, 1.0)
        let effectiveLongEdge = max(Int((Double(croppedLongEdge) / zoom).rounded()), 1)

        return ResolutionAssessment(
            croppedWidthPx: croppedW,
            croppedHeightPx: croppedH,
            croppedLongEdgePx: croppedLongEdge,
            effectiveOpticalLongEdgePx: effectiveLongEdge,
            floorPx: floorPx,
            belowResolutionFloor: effectiveLongEdge < floorPx
        )
    }
}
