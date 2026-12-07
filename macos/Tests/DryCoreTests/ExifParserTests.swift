@testable import DryCore
import Foundation
import ImageIO
import XCTest

final class ExifParserTests: XCTestCase {
    func testNSNumberBridgingAndISOArray() {
        let tiffDict: [CFString: Any] = [
            kCGImagePropertyTIFFMake: "Apple",
            kCGImagePropertyTIFFModel: "iPhone 15 Pro",
            kCGImagePropertyTIFFOrientation: NSNumber(value: 1)
        ]
        let exifDict: [CFString: Any] = [
            kCGImagePropertyExifLensMake: "Apple",
            kCGImagePropertyExifLensModel: "iPhone 15 Pro back triple camera 15.66mm f/2.8",
            kCGImagePropertyExifFocalLength: NSNumber(value: 15.66),
            kCGImagePropertyExifFocalLenIn35mmFilm: NSNumber(value: 120),
            kCGImagePropertyExifDigitalZoomRatio: NSNumber(value: 1.0),
            kCGImagePropertyExifExposureTime: NSNumber(value: 0.004),
            kCGImagePropertyExifFNumber: NSNumber(value: 2.8),
            kCGImagePropertyExifISOSpeedRatings: [NSNumber(value: 125)]
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyPixelWidth: NSNumber(value: 4032),
            kCGImagePropertyPixelHeight: NSNumber(value: 3024),
            kCGImagePropertyOrientation: NSNumber(value: 1),
            kCGImagePropertyProfileName: "Display P3",
            kCGImagePropertyTIFFDictionary: tiffDict,
            kCGImagePropertyExifDictionary: exifDict
        ]

        let parsed = ExifParser.parse(
            properties: properties,
            fallbackPixelWidth: 100,
            fallbackPixelHeight: 100
        )

        XCTAssertEqual(parsed.tiffMake, "Apple")
        XCTAssertEqual(parsed.cameraModel, "iPhone 15 Pro")
        XCTAssertEqual(parsed.lensModel, "iPhone 15 Pro back triple camera 15.66mm f/2.8")
        XCTAssertEqual(parsed.focalLengthMm ?? 0, 15.66, accuracy: 0.001)
        XCTAssertEqual(parsed.focalLength35mm, 120)
        XCTAssertEqual(parsed.digitalZoomRatio ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(parsed.exposureTime ?? 0, 0.004, accuracy: 0.0001)
        XCTAssertEqual(parsed.fNumber ?? 0, 2.8, accuracy: 0.001)
        XCTAssertEqual(parsed.iso, 125)
        XCTAssertEqual(parsed.colorProfileName, "Display P3")
        XCTAssertEqual(parsed.orientedPixelWidth, 4032)
        XCTAssertEqual(parsed.orientedPixelHeight, 3024)
        XCTAssertEqual(parsed.profile, .iphone15Pro5x)
    }

    func testOrientationDimensionsTranspose() {
        for orientation in 1...4 {
            let dims = ExifParser.orientedDimensions(
                rawWidth: 4032,
                rawHeight: 3024,
                orientation: orientation
            )
            XCTAssertEqual(dims.width, 4032)
            XCTAssertEqual(dims.height, 3024)
        }

        for orientation in 5...8 {
            let dims = ExifParser.orientedDimensions(
                rawWidth: 4032,
                rawHeight: 3024,
                orientation: orientation
            )
            XCTAssertEqual(dims.width, 3024)
            XCTAssertEqual(dims.height, 4032)
        }
    }

    func testClassifyiPhone15Pro5x() {
        XCTAssertEqual(
            ExifParser.classifyProfile(
                cameraModel: "iPhone 15 Pro",
                focalLength35mm: 120,
                digitalZoomRatio: 1.0
            ),
            .iphone15Pro5x
        )

        XCTAssertEqual(
            ExifParser.classifyProfile(
                cameraModel: "iPhone 15 Pro",
                focalLength35mm: 24,
                digitalZoomRatio: 1.0
            ),
            .other
        )
    }

    func testClassifyiPhoneAir2x() {
        XCTAssertEqual(
            ExifParser.classifyProfile(
                cameraModel: "iPhone Air",
                focalLength35mm: 26,
                digitalZoomRatio: 2.0
            ),
            .iphoneAir2x
        )

        XCTAssertEqual(
            ExifParser.classifyProfile(
                cameraModel: "iPhone Air",
                focalLength35mm: 48,
                digitalZoomRatio: 1.0
            ),
            .iphoneAir2x
        )

        XCTAssertEqual(
            ExifParser.classifyProfile(
                cameraModel: "iPhone Air",
                focalLength35mm: 26,
                digitalZoomRatio: 1.0
            ),
            .other
        )
    }

    func testRealIPhoneAir2xFixture() {
        let tiffDict: [CFString: Any] = [
            kCGImagePropertyTIFFMake: "Apple",
            kCGImagePropertyTIFFModel: "iPhone Air",
            kCGImagePropertyTIFFOrientation: NSNumber(value: 6)
        ]
        let exifDict: [CFString: Any] = [
            kCGImagePropertyExifLensMake: "Apple",
            kCGImagePropertyExifLensModel: "iPhone Air back camera 5.96mm f/1.6",
            kCGImagePropertyExifFocalLength: NSNumber(value: 5.96),
            kCGImagePropertyExifFocalLenIn35mmFilm: NSNumber(value: 52)
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyPixelWidth: NSNumber(value: 4032),
            kCGImagePropertyPixelHeight: NSNumber(value: 3024),
            kCGImagePropertyOrientation: NSNumber(value: 6),
            kCGImagePropertyTIFFDictionary: tiffDict,
            kCGImagePropertyExifDictionary: exifDict
        ]

        let parsed = ExifParser.parse(
            properties: properties,
            fallbackPixelWidth: 3024,
            fallbackPixelHeight: 4032
        )

        XCTAssertEqual(parsed.profile, .iphoneAir2x)
        XCTAssertEqual(parsed.focalLength35mm, 52)
        XCTAssertNil(parsed.digitalZoomRatio)
        XCTAssertEqual(parsed.exifOrientation, 6)
        XCTAssertEqual(parsed.orientedPixelWidth, 3024)
        XCTAssertEqual(parsed.orientedPixelHeight, 4032)
    }

    func testFallbackDimensionsDoNotDoubleTranspose() {
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: NSNumber(value: 6),
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFModel: "iPhone Air"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifFocalLenIn35mmFilm: NSNumber(value: 52)
            ]
        ]

        let parsed = ExifParser.parse(
            properties: properties,
            fallbackPixelWidth: 3024,
            fallbackPixelHeight: 4032
        )

        XCTAssertEqual(parsed.orientedPixelWidth, 3024)
        XCTAssertEqual(parsed.orientedPixelHeight, 4032)
    }
}
