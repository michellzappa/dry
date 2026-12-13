@testable import DryCore
import XCTest

final class SlugAndGPSTests: XCTestCase {
    func testSlugAllocatorSequentialAndGapSafe() {
        XCTAssertEqual(SlugAllocator.nextSlug(existingSlugs: []), "dry-0001")
        XCTAssertEqual(
            SlugAllocator.nextSlug(existingSlugs: ["dry-0001", "dry-0004", "custom"]),
            "dry-0005"
        )
    }

    func testGPSCoarseningPolicies() {
        let lat = 52.356962
        let lon = 4.888580

        let exact = GPSCoarsener.apply(policy: .exact, latitude: lat, longitude: lon)
        XCTAssertEqual(exact?.latitude ?? 0, lat, accuracy: 0.000001)
        XCTAssertEqual(exact?.longitude ?? 0, lon, accuracy: 0.000001)

        XCTAssertNil(GPSCoarsener.apply(policy: .omit, latitude: lat, longitude: lon))

        let centroid = GPSCoarsener.Coordinates(latitude: 52.357, longitude: 4.890)
        XCTAssertEqual(
            GPSCoarsener.apply(policy: .buurtCentroid, latitude: lat, longitude: lon, buurtCentroid: centroid),
            centroid
        )

        let coarsenedA = GPSCoarsener.apply(policy: .coarsen150m, latitude: lat, longitude: lon)
        let coarsenedB = GPSCoarsener.apply(policy: .coarsen150m, latitude: lat + 0.00005, longitude: lon - 0.00005)
        XCTAssertNotNil(coarsenedA)
        XCTAssertEqual(coarsenedA, coarsenedB)
        XCTAssertNotEqual(coarsenedA?.latitude, lat)

        let fineA = GPSCoarsener.apply(policy: .coarsen10m, latitude: lat, longitude: lon)
        let fineNear = GPSCoarsener.apply(policy: .coarsen10m, latitude: lat + 0.00001, longitude: lon + 0.00001)
        let fineFar = GPSCoarsener.apply(policy: .coarsen10m, latitude: lat - 0.00025, longitude: lon + 0.00025)
        XCTAssertNotNil(fineA)
        XCTAssertEqual(fineA, fineNear)
        XCTAssertNotEqual(fineA, fineFar)
        XCTAssertNotEqual(fineA?.latitude, lat)
        XCTAssertEqual(
            GPSCoarsener.apply(policy: .coarsen150m, latitude: lat, longitude: lon),
            GPSCoarsener.apply(policy: .coarsen150m, latitude: lat - 0.00025, longitude: lon + 0.00025)
        )
    }
}
