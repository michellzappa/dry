@testable import DryCore
import XCTest

final class FramingMathTests: XCTestCase {
    func testCenteredAspectCropPortraitAndLandscape() {
        // Portrait 3024x4032 (3:4 = 0.75) cropped to 4:5 (0.80): full width, trimmed height.
        let portraitCrop = NormalizedRect.centeredAspectCrop(
            imageWidth: 3024,
            imageHeight: 4032,
            aspectRatio: .fourByFive
        )
        XCTAssertEqual(portraitCrop.width, 1.0, accuracy: 0.0001)
        XCTAssertEqual(portraitCrop.x, 0.0, accuracy: 0.0001)
        let resultingPortraitRatio = (portraitCrop.width * 3024) / (portraitCrop.height * 4032)
        XCTAssertEqual(resultingPortraitRatio, 0.8, accuracy: 0.001)

        // Landscape 4032x3024 (4:3 = 1.333) cropped to 4:5 (0.80): full height, trimmed width.
        let landscapeCrop = NormalizedRect.centeredAspectCrop(
            imageWidth: 4032,
            imageHeight: 3024,
            aspectRatio: .fourByFive
        )
        XCTAssertEqual(landscapeCrop.height, 1.0, accuracy: 0.0001)
        XCTAssertEqual(landscapeCrop.y, 0.0, accuracy: 0.0001)
        let resultingLandscapeRatio = (landscapeCrop.width * 4032) / (landscapeCrop.height * 3024)
        XCTAssertEqual(resultingLandscapeRatio, 0.8, accuracy: 0.001)
    }

    func testNormalizedRectClamped() {
        let clamped = NormalizedRect(x: -0.2, y: 0.9, width: 1.5, height: 0.3).clamped()
        XCTAssertEqual(clamped.width, 1.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.height, 0.3, accuracy: 0.0001)
        XCTAssertEqual(clamped.y, 0.7, accuracy: 0.0001)
    }

    func testRotationInscribedScaleAndResolutionAssessment() {
        XCTAssertEqual(
            FramingCalculator.rotationInscribedScale(degrees: 0, cropWidthPx: 3024, cropHeightPx: 3780),
            1.0,
            accuracy: 0.0001
        )

        let rotatedScale = FramingCalculator.rotationInscribedScale(
            degrees: 10,
            cropWidthPx: 3024,
            cropHeightPx: 3780
        )
        XCTAssertLessThan(rotatedScale, 0.9)
        XCTAssertGreaterThan(rotatedScale, 0.75)

        // Optical 5x shot with full 4:5 crop passes 1600px floor.
        let proFraming = FramingState(
            crop: NormalizedRect.centeredAspectCrop(imageWidth: 3024, imageHeight: 4032, aspectRatio: .fourByFive),
            rotationDegrees: 0,
            aspectRatio: .fourByFive
        )
        let proRes = FramingCalculator.assessResolution(
            orientedWidth: 3024,
            orientedHeight: 4032,
            framing: proFraming,
            digitalZoomRatio: 1.0,
            floorPx: 1600
        )
        XCTAssertFalse(proRes.belowResolutionFloor)
        XCTAssertEqual(proRes.effectiveOpticalLongEdgePx, 3780)

        // 2x digital zoom cropped tightly drops below 1600px optical floor.
        let tightCrop = FramingState(
            crop: NormalizedRect(x: 0.2, y: 0.2, width: 0.5, height: 0.46875),
            rotationDegrees: 0,
            aspectRatio: .fourByFive
        )
        let airRes = FramingCalculator.assessResolution(
            orientedWidth: 3024,
            orientedHeight: 4032,
            framing: tightCrop,
            digitalZoomRatio: 2.0,
            floorPx: 1600
        )
        XCTAssertTrue(airRes.belowResolutionFloor)
        XCTAssertLessThan(airRes.effectiveOpticalLongEdgePx, 1600)
    }
}
