import XCTest
@testable import DryCore

final class BagFramingTests: XCTestCase {
    // A 3000 x 4000 portrait photo. A full-width 4:5 crop is 0.9375 high.
    private let w = 3000.0
    private let h = 4000.0

    func testCoverageIsTheBagShareOfTheCrop() {
        let crop = NormalizedRect(x: 0, y: 0, width: 1, height: 0.9375)
        let bag = NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.25)
        XCTAssertEqual(BagFraming.coverage(of: bag, in: crop, imageWidth: w, imageHeight: h)!, 0.1333, accuracy: 0.0001)
        let outside = NormalizedRect(x: 0, y: 0.95, width: 0.1, height: 0.04)
        XCTAssertNil(BagFraming.coverage(of: outside, in: crop, imageWidth: w, imageHeight: h))
    }

    func testCentredBagKeepsItsCrop() {
        let crop = NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75)
        let bag = NormalizedRect(x: 0.4, y: 0.38, width: 0.2, height: 0.2)
        XCTAssertNil(BagFraming.recentered(crop: crop, bag: bag, imageWidth: w, imageHeight: h))
    }

    func testOffCentreBagMovesTheCropWithoutShrinking() {
        let crop = NormalizedRect(x: 0.2, y: 0.2, width: 0.6, height: 0.5625)
        let bag = NormalizedRect(x: 0.25, y: 0.4, width: 0.1, height: 0.1)
        let moved = BagFraming.recentered(crop: crop, bag: bag, imageWidth: w, imageHeight: h)!
        XCTAssertEqual(moved.width, crop.width, accuracy: 1e-9)
        XCTAssertEqual(moved.height, crop.height, accuracy: 1e-9)
        XCTAssertEqual(BagFraming.offset(of: bag, in: moved), 0, accuracy: 0.05)
    }

    func testEdgeBagShrinksNoMoreThanAllowed() {
        // Full-width crop: it moves down, then shrinks to bring the bag in from the side.
        let crop = NormalizedRect(x: 0, y: 0.1, width: 1, height: 0.75)
        let bag = NormalizedRect(x: 0.32, y: 0.7, width: 0.1, height: 0.1)
        let moved = BagFraming.recentered(crop: crop, bag: bag, imageWidth: w, imageHeight: h)!
        XCTAssertGreaterThanOrEqual(moved.width, 0.85 - 1e-9)
        XCTAssertLessThan(BagFraming.offset(of: bag, in: moved), BagFraming.offset(of: bag, in: crop))
        XCTAssertEqual(moved.width * w / (moved.height * h), crop.width * w / (crop.height * h), accuracy: 1e-6)
    }

    func testBagAtThePhotoEdgeIsNotWorthTheResolution() {
        let crop = NormalizedRect(x: 0, y: 0.03, width: 1, height: 0.9375)
        let bag = NormalizedRect(x: 0.02, y: 0.4, width: 0.2, height: 0.12)
        XCTAssertNil(BagFraming.recentered(crop: crop, bag: bag, imageWidth: w, imageHeight: h))
    }

    func testNeverShrinksBelowTheResolutionFloor() {
        // A small photo: any shrink drops the long edge below 1600 px.
        let crop = NormalizedRect(x: 0, y: 0.03, width: 1, height: 0.9375)
        let bag = NormalizedRect(x: 0.02, y: 0.4, width: 0.2, height: 0.12)
        XCTAssertNil(BagFraming.recentered(crop: crop, bag: bag, imageWidth: 1280, imageHeight: 1707))
    }
}
