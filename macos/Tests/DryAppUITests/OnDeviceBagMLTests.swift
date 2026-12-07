import CoreGraphics
@testable import DryAppUI
@testable import DryCore
import Foundation
import XCTest

final class OnDeviceBagMLTests: XCTestCase {
    private func makeSolidCGImage(red: Double, green: Double, blue: Double, width: Int = 200, height: Int = 200) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw XCTSkip("Could not create sRGB CGContext.")
        }
        ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let img = ctx.makeImage() else {
            throw XCTSkip("Could not create synthetic CGImage.")
        }
        return img
    }

    func testColorHistogramSeparatesRedBlueAndWhiteAndCropIsFourByFive() throws {
        let redImg = try makeSolidCGImage(red: 0.9, green: 0.1, blue: 0.1)
        let blueImg = try makeSolidCGImage(red: 0.1, green: 0.3, blue: 0.9)
        let whiteImg = try makeSolidCGImage(red: 0.95, green: 0.95, blue: 0.95)

        let redHist = OnDeviceBagMLService.computeColorHistogram(from: redImg)
        let blueHist = OnDeviceBagMLService.computeColorHistogram(from: blueImg)
        let whiteHist = OnDeviceBagMLService.computeColorHistogram(from: whiteImg)

        XCTAssertEqual(redHist.count, 24)
        XCTAssertLessThan(BagMLClassifier.cosineSimilarity(redHist, blueHist), 0.1)
        XCTAssertLessThan(BagMLClassifier.cosineSimilarity(redHist, whiteHist), 0.1)
        XCTAssertGreaterThan(BagMLClassifier.cosineSimilarity(blueHist, blueHist), 0.99)

        // Cropped CGImage preserves exact 4:5 output ratio.
        let wideSource = try makeSolidCGImage(red: 0.2, green: 0.6, blue: 0.9, width: 400, height: 300)
        let crop = NormalizedRect.centeredAspectCrop(imageWidth: 400, imageHeight: 300, aspectRatio: .fourByFive)
        let cropped = try CropRenderer.renderCroppedCGImage(
            sourceImage: wideSource,
            framing: FramingState(crop: crop, rotationDegrees: 0, aspectRatio: .fourByFive),
            maxLongEdgePx: 1024
        )
        XCTAssertEqual(Double(cropped.width) / Double(cropped.height), 0.8, accuracy: 0.01)
    }

    func testBagMLCacheRoundTrip() throws {
        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bag-ml-cache-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: tempCacheURL) }

        let service = OnDeviceBagMLService(cacheURL: tempCacheURL)
        let id = UUID()
        let record = BagMLFeatureRecord(
            specimenID: id,
            imageFingerprint: "fp-1",
            featureVector: BagMLClassifier.l2Normalize([0.6, 0.8]),
            colorHistogram: BagMLClassifier.l2Normalize([1, 0]),
            ocrTokens: ["Albert Heijn"]
        )
        service.store(record)
        try service.saveCache()

        let reloaded = OnDeviceBagMLService(cacheURL: tempCacheURL)
        let loadedMap = reloaded.loadCache()
        XCTAssertEqual(loadedMap[id], record)
        XCTAssertEqual(reloaded.cachedRecord(for: id, matchingFingerprint: "fp-1"), record)
        XCTAssertNil(reloaded.cachedRecord(for: id, matchingFingerprint: "fp-other"))
    }
}
