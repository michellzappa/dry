import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Errors thrown while rendering or encoding cropped images.
public enum CropRendererError: Error, LocalizedError {
    case invalidSourceDimensions
    case failedToCreateColorSpace
    case failedToCreateContext
    case failedToSnapshotImage
    case failedToCreateDestination
    case failedToFinalizeImage

    public var errorDescription: String? {
        switch self {
        case .invalidSourceDimensions: return "Source image has invalid dimensions."
        case .failedToCreateColorSpace: return "Could not create target CGColorSpace."
        case .failedToCreateContext: return "Could not create CoreGraphics bitmap context."
        case .failedToSnapshotImage: return "Could not render CGImage from context."
        case .failedToCreateDestination: return "Could not create ImageIO destination."
        case .failedToFinalizeImage: return "ImageIO failed to write output image."
        }
    }
}

/// Parameters controlling crop geometry, bleed expansion, color space, and encoding.
public struct CropRenderRequest: Sendable {
    public let framing: FramingState
    public let bleedFractionX: Double
    public let bleedFractionY: Double
    public let maxLongEdgePx: Int
    public let colorSpace: ExportColorSpace
    public let format: ExportImageFormat
    public let jpegQuality: Double
    public let dpi: Int

    public init(
        framing: FramingState,
        bleedFractionX: Double = 0.0,
        bleedFractionY: Double = 0.0,
        maxLongEdgePx: Int = 0,
        colorSpace: ExportColorSpace = .srgb,
        format: ExportImageFormat = .jpeg,
        jpegQuality: Double = 0.86,
        dpi: Int = 72
    ) {
        self.framing = framing
        self.bleedFractionX = max(bleedFractionX, 0.0)
        self.bleedFractionY = max(bleedFractionY, 0.0)
        self.maxLongEdgePx = max(maxLongEdgePx, 0)
        self.colorSpace = colorSpace
        self.format = format
        self.jpegQuality = min(max(jpegQuality, 0.1), 1.0)
        self.dpi = max(dpi, 72)
    }
}

/// Encoded image payload and metadata produced by CropRenderer.
public struct CropRenderResult: Sendable {
    public let data: Data
    public let width: Int
    public let height: Int
    public let bleedClipped: Bool

    public init(data: Data, width: Int, height: Int, bleedClipped: Bool) {
        self.data = data
        self.width = width
        self.height = height
        self.bleedClipped = bleedClipped
    }
}

/// CoreGraphics + ImageIO renderer producing EXIF/GPS-stripped web JPEGs and print TIFF/JPEG plates.
public enum CropRenderer {
    public static func render(
        sourceImage: CGImage,
        request: CropRenderRequest
    ) throws -> CropRenderResult {
        let rendered = try renderCGContextImage(sourceImage: sourceImage, request: request)
        let encoded = try encodeImage(
            rendered.image,
            format: request.format,
            jpegQuality: request.jpegQuality,
            dpi: request.dpi
        )

        return CropRenderResult(
            data: encoded,
            width: rendered.width,
            height: rendered.height,
            bleedClipped: rendered.bleedClipped
        )
    }

    /// Renders an oriented, straightened, and cropped CGImage directly in memory without JPEG encoding.
    public static func renderCroppedCGImage(
        sourceImage: CGImage,
        framing: FramingState,
        maxLongEdgePx: Int = 1024,
        colorSpace: ExportColorSpace = .srgb
    ) throws -> CGImage {
        let request = CropRenderRequest(
            framing: framing,
            maxLongEdgePx: maxLongEdgePx,
            colorSpace: colorSpace,
            format: .jpeg,
            jpegQuality: 0.9,
            dpi: 72
        )
        return try renderCGContextImage(sourceImage: sourceImage, request: request).image
    }

    private static func renderCGContextImage(
        sourceImage: CGImage,
        request: CropRenderRequest
    ) throws -> (image: CGImage, width: Int, height: Int, bleedClipped: Bool) {
        let srcW = Double(sourceImage.width)
        let srcH = Double(sourceImage.height)
        guard srcW >= 1, srcH >= 1 else {
            throw CropRendererError.invalidSourceDimensions
        }

        let crop = request.framing.crop.clamped()
        let baseCropW = crop.width * srcW
        let baseCropH = crop.height * srcH

        // Inscribed scale keeps straightened crop inside original crop box.
        let inscribedScale = FramingCalculator.rotationInscribedScale(
            degrees: request.framing.rotationDegrees,
            cropWidthPx: baseCropW,
            cropHeightPx: baseCropH
        )
        let trimW = baseCropW * inscribedScale
        let trimH = baseCropH * inscribedScale

        // Bleed adds bleedFraction on each side (2 * bleedFraction total).
        let renderCropW = trimW * (1.0 + 2.0 * request.bleedFractionX)
        let renderCropH = trimH * (1.0 + 2.0 * request.bleedFractionY)

        // Crop center in top-left image space.
        let cxTL = (crop.x + crop.width * 0.5) * srcW
        let cyTL = (crop.y + crop.height * 0.5) * srcH

        let theta = request.framing.rotationDegrees * .pi / 180.0
        let cosT = cos(theta)
        let sinT = sin(theta)
        let halfW = renderCropW * 0.5
        let halfH = renderCropH * 0.5

        var bleedClipped = false
        let cornerSigns: [(Double, Double)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        for (sx, sy) in cornerSigns {
            let dx = sx * halfW
            let dy = sy * halfH
            let sampleX = cxTL + dx * cosT - dy * sinT
            let sampleY = cyTL + dx * sinT + dy * cosT
            if sampleX < -0.5 || sampleX > srcW + 0.5 || sampleY < -0.5 || sampleY > srcH + 0.5 {
                bleedClipped = true
                break
            }
        }

        var outW = renderCropW
        var outH = renderCropH
        if request.maxLongEdgePx > 0 {
            let longEdge = max(outW, outH)
            if longEdge > Double(request.maxLongEdgePx) {
                let scale = Double(request.maxLongEdgePx) / longEdge
                outW *= scale
                outH *= scale
            }
        }

        let pixelW = max(Int(outW.rounded()), 1)
        let pixelH = max(Int(outH.rounded()), 1)

        guard let targetSpace = makeColorSpace(request.colorSpace) else {
            throw CropRendererError.failedToCreateColorSpace
        }

        let bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: targetSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw CropRendererError.failedToCreateContext
        }

        context.interpolationQuality = .high
        // Neutral white fill in case bleed exceeds source bounds.
        context.setFillColor(CGColor(colorSpace: targetSpace, components: [1, 1, 1, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))

        // Map top-left cyTL into CoreGraphics bottom-left coordinate space.
        let cxCG = cxTL
        let cyCG = srcH - cyTL

        context.translateBy(x: Double(pixelW) * 0.5, y: Double(pixelH) * 0.5)
        context.scaleBy(x: Double(pixelW) / renderCropW, y: Double(pixelH) / renderCropH)
        // SwiftUI positive degrees rotate clockwise; y-up CGContext positive angle is counter-clockwise.
        context.rotate(by: -theta)
        context.translateBy(x: -cxCG, y: -cyCG)
        context.draw(sourceImage, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))

        guard let outputImage = context.makeImage() else {
            throw CropRendererError.failedToSnapshotImage
        }

        return (outputImage, pixelW, pixelH, bleedClipped)
    }

    /// Encodes an EXIF/GPS-stripped sRGB JPEG preview of the uncropped source image for AI assist.
    public static func makeAIPreviewJPEG(
        sourceImage: CGImage,
        maxLongEdgePx: Int = 1024
    ) throws -> Data {
        let request = CropRenderRequest(
            framing: FramingState(crop: .full, rotationDegrees: 0, aspectRatio: .fourByFive),
            maxLongEdgePx: maxLongEdgePx,
            colorSpace: .srgb,
            format: .jpeg,
            jpegQuality: 0.82,
            dpi: 72
        )
        return try render(sourceImage: sourceImage, request: request).data
    }

    private static func makeColorSpace(_ space: ExportColorSpace) -> CGColorSpace? {
        switch space {
        case .srgb:
            return CGColorSpace(name: CGColorSpace.sRGB)
        case .displayP3:
            return CGColorSpace(name: CGColorSpace.displayP3)
        }
    }

    private static func encodeImage(
        _ image: CGImage,
        format: ExportImageFormat,
        jpegQuality: Double,
        dpi: Int
    ) throws -> Data {
        let mutableData = NSMutableData()
        let typeIdentifier: CFString
        switch format {
        case .jpeg:
            typeIdentifier = UTType.jpeg.identifier as CFString
        case .tiff:
            typeIdentifier = UTType.tiff.identifier as CFString
        }

        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            typeIdentifier,
            1,
            nil
        ) else {
            throw CropRendererError.failedToCreateDestination
        }

        var properties: [CFString: Any] = [:]
        if format == .tiff || dpi > 72 {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }

        switch format {
        case .jpeg:
            properties[kCGImageDestinationLossyCompressionQuality] = jpegQuality
        case .tiff:
            // LZW compression (5) with no GPS/EXIF blocks.
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFCompression: 5
            ]
        }

        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CropRendererError.failedToFinalizeImage
        }

        return mutableData as Data
    }
}
