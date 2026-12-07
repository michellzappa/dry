@testable import DryCore
import Foundation
import XCTest

final class AmsterdamGeoResolverTests: XCTestCase {
    func testBundledGeoJSONResolvesRealScreenshotCoordinate() throws {
        let resolver = try AmsterdamGeoResolver.loadBundled()
        XCTAssertGreaterThan(resolver.featureCount, 400)

        let result = resolver.resolve(latitude: 52.356962, longitude: 4.888580)
        XCTAssertEqual(result.status, .resolved)
        XCTAssertEqual(result.buurtName, "Frans Halsbuurt")
        XCTAssertEqual(result.wijkName, "Oude Pijp")
        XCTAssertEqual(result.stadsdeelName, "Zuid")
        XCTAssertEqual(result.displayLabel, "Oude Pijp · Frans Halsbuurt")
    }

    func testBundledGeoJSONResolvesKnownNeighborhoods() throws {
        let resolver = try AmsterdamGeoResolver.loadBundled()

        let jordaan = resolver.resolve(latitude: 52.3745, longitude: 4.8810)
        XCTAssertEqual(jordaan.status, .resolved)
        XCTAssertFalse((jordaan.buurtName ?? "").isEmpty)
        XCTAssertFalse((jordaan.wijkName ?? "").isEmpty)
        XCTAssertFalse((jordaan.stadsdeelName ?? "").isEmpty)

        let oudZuid = resolver.resolve(latitude: 52.3580, longitude: 4.8810)
        XCTAssertEqual(oudZuid.status, .resolved)
        XCTAssertEqual(oudZuid.stadsdeelName, "Zuid")
    }

    func testOutsideAmsterdamAndMissingCoordinates() throws {
        let resolver = try AmsterdamGeoResolver.loadBundled()

        let rotterdam = resolver.resolve(latitude: 51.9244, longitude: 4.4777)
        XCTAssertEqual(rotterdam.status, .outsideAmsterdam)
        XCTAssertEqual(rotterdam.displayLabel, "Outside Amsterdam")

        let missing = resolver.resolve(latitude: nil, longitude: nil)
        XCTAssertEqual(missing.status, .missingCoordinates)
        XCTAssertEqual(missing.displayLabel, "No GPS")
    }

    func testPolygonWithInteriorHole() throws {
        let geoJSON = """
        {
          "type": "FeatureCollection",
          "features": [
            {
              "type": "Feature",
              "properties": {
                "buurtCode": "TEST01",
                "buurtName": "Ring Buurt",
                "wijkCode": "TW",
                "wijkName": "Test Wijk",
                "stadsdeelCode": "T",
                "stadsdeelName": "Test Stadsdeel"
              },
              "geometry": {
                "type": "Polygon",
                "coordinates": [
                  [[4.80, 52.30], [4.90, 52.30], [4.90, 52.40], [4.80, 52.40], [4.80, 52.30]],
                  [[4.83, 52.33], [4.87, 52.33], [4.87, 52.37], [4.83, 52.37], [4.83, 52.33]]
                ]
              }
            }
          ]
        }
        """
        let resolver = try AmsterdamGeoResolver(geoJSONData: Data(geoJSON.utf8))

        let insideRing = resolver.resolve(latitude: 52.31, longitude: 4.81)
        XCTAssertEqual(insideRing.status, .resolved)
        XCTAssertEqual(insideRing.buurtName, "Ring Buurt")

        let insideHole = resolver.resolve(latitude: 52.35, longitude: 4.85)
        XCTAssertEqual(insideHole.status, .outsideAmsterdam)
    }

    func testBuurtCentroidLookup() throws {
        let resolver = try AmsterdamGeoResolver.loadBundled()
        let centroid = try XCTUnwrap(resolver.centroid(forBuurtCode: "KE01"))
        let resolved = resolver.resolve(latitude: centroid.latitude, longitude: centroid.longitude)
        XCTAssertEqual(resolved.status, .resolved)
        XCTAssertEqual(resolved.buurtCode, "KE01")
        XCTAssertEqual(resolved.buurtName, "Frans Halsbuurt")
        XCTAssertNil(resolver.centroid(forBuurtCode: "UNKNOWN"))
    }
}
