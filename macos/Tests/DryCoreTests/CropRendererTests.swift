import CoreGraphics
@testable import DryCore
import ImageIO
import XCTest

final class CropRendererTests: XCTestCase {
    func testTopLeftCropMapsCorrectlyAndStripsMetadata() throws {
        let source = try makeQuadrantImage(width: 200, height: 200)

        let request = CropRenderRequest(
            framing: FramingState(
                crop: NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5),
                rotationDegrees: 0,
                aspectRatio: .oneByOne
            ),
            maxLongEdgePx: 100,
            colorSpace: .srgb,
            format: .jpeg,
            jpegQuality: 0.92,
            dpi: 72
        )

        let result = try CropRenderer.render(sourceImage: source, request: request)
        XCTAssertEqual(result.width, 100)
        XCTAssertEqual(result.height, 100)
        XCTAssertFalse(result.bleedClipped)

        guard let imgSource = CGImageSourceCreateWithData(result.data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(imgSource, 0, nil) as? [CFString: Any],
              let decoded = CGImageSourceCreateImageAtIndex(imgSource, 0, nil) else {
            XCTFail("Failed to decode rendered JPEG")
            return
        }

        // Top-left quadrant must be Red and stripped of GPS, TIFF, and identifying EXIF tags.
        assertNoIdentifyingMetadata(in: props)

        let pixel = try centerPixelRGB(of: decoded)
        XCTAssertGreaterThan(pixel.r, 200)
        XCTAssertLessThan(pixel.g, 40)
        XCTAssertLessThan(pixel.b, 40)
    }

    func testPrintTiffCompressionDPIAndBleedClipping() throws {
        let source = try makeQuadrantImage(width: 400, height: 400)

        // Full-frame crop with bleed must flag bleedClipped = true.
        let clipped = try CropRenderer.render(
            sourceImage: source,
            request: CropRenderRequest(
                framing: FramingState(crop: .full, rotationDegrees: 0, aspectRatio: .oneByOne),
                bleedFractionX: 0.05,
                bleedFractionY: 0.05,
                maxLongEdgePx: 0,
                colorSpace: .displayP3,
                format: .tiff,
                dpi: 300
            )
        )
        XCTAssertTrue(clipped.bleedClipped)

        // Interior crop with room for bleed must not clip.
        let unclipped = try CropRenderer.render(
            sourceImage: source,
            request: CropRenderRequest(
                framing: FramingState(
                    crop: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
                    rotationDegrees: 0,
                    aspectRatio: .oneByOne
                ),
                bleedFractionX: 0.05,
                bleedFractionY: 0.05,
                maxLongEdgePx: 0,
                colorSpace: .displayP3,
                format: .tiff,
                dpi: 300
            )
        )
        XCTAssertFalse(unclipped.bleedClipped)

        guard let tiffSource = CGImageSourceCreateWithData(unclipped.data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(tiffSource, 0, nil) as? [CFString: Any] else {
            XCTFail("Failed to decode rendered TIFF")
            return
        }

        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        let dpiWidth = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue
        XCTAssertEqual(dpiWidth, 300)
        let tiffDict = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let compression = (tiffDict?[kCGImagePropertyTIFFCompression] as? NSNumber)?.intValue
        XCTAssertEqual(compression, 5)
    }

    func testAIPreviewCapsLongEdgeAndStripsMetadata() throws {
        let source = try makeQuadrantImage(width: 2400, height: 1800)
        let previewData = try CropRenderer.makeAIPreviewJPEG(sourceImage: source, maxLongEdgePx: 1024)

        guard let imgSource = CGImageSourceCreateWithData(previewData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(imgSource, 0, nil) as? [CFString: Any] else {
            XCTFail("Failed to decode AI preview JPEG")
            return
        }

        let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(max(width, height), 1024)
        assertNoIdentifyingMetadata(in: props)
    }

    private func assertNoIdentifyingMetadata(in props: [CFString: Any]) {
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            let allowedResolutionKeys: Set<CFString> = [
                kCGImagePropertyTIFFResolutionUnit,
                kCGImagePropertyTIFFXResolution,
                kCGImagePropertyTIFFYResolution
            ]
            XCTAssertTrue(Set(tiff.keys).isSubset(of: allowedResolutionKeys))
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            let allowedJPEGGeometryKeys: Set<CFString> = [
                kCGImagePropertyExifColorSpace,
                kCGImagePropertyExifPixelXDimension,
                kCGImagePropertyExifPixelYDimension
            ]
            XCTAssertTrue(Set(exif.keys).isSubset(of: allowedJPEGGeometryKeys))
        }
    }

    private func makeQuadrantImage(width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw CropRendererError.failedToCreateContext
        }

        let halfW = CGFloat(width) / 2.0
        let halfH = CGFloat(height) / 2.0

        // CGContext uses bottom-left origin: bottom is y=0, top is y=halfH.
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 1, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))

        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 0, 1])!)
        ctx.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))

        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 0, 0, 1])!)
        ctx.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))

        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 1, 0, 1])!)
        ctx.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))

        guard let image = ctx.makeImage() else {
            throw CropRendererError.failedToSnapshotImage
        }
        return image
    }

    private func centerPixelRGB(of image: CGImage) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var pixel = [UInt8](repeating: 0, count: 4)
        let cx = image.width / 2
        let cy = image.height / 2

        try pixel.withUnsafeMutableBytes { rawBuffer in
            guard let ctx = CGContext(
                data: rawBuffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else {
                throw CropRendererError.failedToCreateContext
            }
            ctx.draw(
                image,
                in: CGRect(
                    x: -CGFloat(cx),
                    y: -CGFloat(cy),
                    width: CGFloat(image.width),
                    height: CGFloat(image.height)
                )
            )
        }
        return (pixel[0], pixel[1], pixel[2])
    }
}
