@testable import DryCore
import Foundation
import XCTest

final class BundleAndPrintTests: XCTestCase {
    func testWebBundleJSONMatchesSchemaRequiredKeysAndExplicitNulls() throws {
        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let doc = WebBundleDocument(
            schemaVersion: 1,
            exportedAt: now,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            specimens: [
                BundleSpecimen(
                    id: UUID(),
                    slug: "dry-0001",
                    capturedAt: now,
                    curatedAt: now,
                    location: BundleLocation(
                        buurtCode: nil,
                        buurtName: nil,
                        wijkName: nil,
                        stadsdeelName: nil,
                        outsideAmsterdam: true,
                        latitude: 52.3568,
                        longitude: 4.8895
                    ),
                    taxonomy: BundleTaxonomy(
                        bikeBrand: nil,
                        bagOrigin: "albert-heijn",
                        bagType: nil,
                        bagColor: "blue",
                        integrity: nil
                    ),
                    camera: BundleCamera(
                        profile: .iphoneAir2x,
                        cameraModel: "iPhone Air",
                        lensModel: nil,
                        focalLength35mm: 52,
                        digitalZoomRatio: nil
                    ),
                    framing: BundleFraming(
                        aspectRatio: .fourByFive,
                        rotationDegrees: 0.0,
                        effectiveLongEdgePx: 1800,
                        belowResolutionFloor: false
                    ),
                    images: BundleImages(
                        master: "images/dry-0001/master.jpg",
                        w1600: "images/dry-0001/1600.jpg",
                        w800: "images/dry-0001/800.jpg",
                        width: 2400,
                        height: 3000
                    ),
                    captureCount: 2,
                    notes: nil
                )
            ]
        )

        let data = try WebBundleCodec.encode(doc)
        let decoded = try WebBundleCodec.decode(data)
        XCTAssertEqual(decoded, doc)

        let rawObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(rawObject?["schemaVersion"] as? Int, 1)
        XCTAssertEqual(rawObject?["taxonomyVersion"] as? Int, 1)
        XCTAssertEqual(rawObject?["gpsPolicy"] as? String, "coarsen150m")

        let specimens = rawObject?["specimens"] as? [[String: Any]]
        let item = try XCTUnwrap(specimens?.first)
        let location = try XCTUnwrap(item["location"] as? [String: Any])
        XCTAssertTrue(location.keys.contains("buurtCode"))
        XCTAssertTrue(location["buurtCode"] is NSNull)
        XCTAssertTrue(location.keys.contains("buurtName"))
        XCTAssertTrue(location.keys.contains("wijkName"))
        XCTAssertTrue(location.keys.contains("stadsdeelName"))

        let taxonomy = try XCTUnwrap(item["taxonomy"] as? [String: Any])
        XCTAssertEqual(
            Set(taxonomy.keys),
            Set(["bikeBrand", "bagOrigin", "bagType", "bagColor", "integrity"])
        )
        XCTAssertTrue(taxonomy["bikeBrand"] is NSNull)

        let camera = try XCTUnwrap(item["camera"] as? [String: Any])
        XCTAssertEqual(
            Set(camera.keys),
            Set(["profile", "cameraModel", "lensModel", "focalLength35mm", "digitalZoomRatio"])
        )
        XCTAssertTrue(camera["digitalZoomRatio"] is NSNull)
    }

    func testPrintPackFormattingCSVEscapingAndReport() {
        let filename = PrintPackFormatter.plateFilename(
            sequence: 7,
            bikeBrand: "Urban Arrow",
            bagOrigin: "Albert Heijn",
            buurtName: "Frans Halsbuurt",
            format: .tiff
        )
        XCTAssertEqual(filename, "007_urban-arrow_albert-heijn_frans-halsbuurt.tif")

        let csv = PrintPackFormatter.encodeInDesignCSV(rows: [
            PrintMergeRow(
                sequence: 1,
                slug: "dry-0001",
                capturedDate: "2026-12-07T16:00:00Z",
                buurt: "Oude \"Pijp\", Noord",
                wijk: "Oude Pijp",
                stadsdeel: "Zuid",
                bikeBrand: "VanMoof",
                bagOrigin: "Albert Heijn",
                bagType: "Grocery",
                bagColor: "Blue",
                integrity: "Intact",
                bikeState: "Parked",
                saddleFacing: "Left",
                cameraProfile: "iPhone Air (2x Digital)",
                imageRelativePath: "plates/001_vanmoof_albert-heijn_oude-pijp.tif"
            )
        ])
        XCTAssertTrue(csv.contains(",bikeState,saddleFacing,cameraProfile,@image\n"))
        XCTAssertTrue(csv.contains("\"Oude \"\"Pijp\"\", Noord\""))
        XCTAssertTrue(csv.contains(",Parked,Left,"))

        let tz = TimeZone(identifier: "Europe/Amsterdam")!
        let morning = ISO8601DateFormatter().date(from: "2026-12-08T09:15:00+01:00")!
        let evening = ISO8601DateFormatter().date(from: "2026-12-08T20:15:00+01:00")!
        let night = ISO8601DateFormatter().date(from: "2026-12-08T01:30:00+01:00")!
        XCTAssertEqual(TimeOfDayBucket.from(date: morning, timeZone: tz), .morning)
        XCTAssertEqual(TimeOfDayBucket.from(date: evening, timeZone: tz), .evening)
        XCTAssertEqual(TimeOfDayBucket.from(date: night, timeZone: tz), .night)

        let report = PrintPackFormatter.formatPrintReport(
            PrintExportSummary(
                exportedAt: Date(timeIntervalSince1970: 1_765_200_000),
                presetName: "A5 Zine 3mm Bleed",
                plateCount: 12,
                bleedMm: 3.0,
                dpi: 300,
                colorSpace: .displayP3,
                format: .tiff,
                warnings: [
                    PrintPlateWarning(
                        sequence: 3,
                        slug: "dry-0003",
                        effectiveLongEdgePx: 1400,
                        floorPx: 1600,
                        belowResolutionFloor: true,
                        bleedClipped: true
                    )
                ]
            )
        )
        XCTAssertTrue(report.contains("003 dry-0003: below-floor(1400px<1600px), bleed-clipped"))
    }

    func testSuggestionParserStripsFencesAndClampsValues() throws {
        let raw = """
        ```json
        {
          "crop": { "x": -0.1, "y": 0.2, "width": 1.2, "height": 0.5 },
          "bikeBrand": "vanmoof",
          "bagOrigin": "jumbo",
          "bagType": "grocery",
          "bagColor": "yellow",
          "integrity": "torn",
          "confidenceByField": { "crop": 1.4, "bikeBrand": -0.2 }
        }
        ```
        """

        let suggestion = try SuggestionParser.parse(rawText: raw, modelId: "test-model")
        XCTAssertEqual(suggestion.bikeBrand, "vanmoof")
        XCTAssertEqual(suggestion.bagOrigin, "jumbo")
        XCTAssertEqual(suggestion.integrity, .torn)
        XCTAssertEqual(suggestion.crop?.x ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(suggestion.crop?.width ?? -1, 1.0, accuracy: 0.0001)
        XCTAssertEqual(suggestion.confidenceByField["crop"] ?? -1, 1.0, accuracy: 0.0001)
        XCTAssertEqual(suggestion.confidenceByField["bikeBrand"] ?? -1, 0.0, accuracy: 0.0001)
    }
}
