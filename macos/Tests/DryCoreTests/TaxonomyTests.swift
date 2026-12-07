@testable import DryCore
import XCTest

final class TaxonomyTests: XCTestCase {
    func testBundledTaxonomyLoadsAllSections() throws {
        let catalog = try TaxonomyCatalog.loadBundled()
        XCTAssertEqual(catalog.version, 1)
        XCTAssertFalse(catalog.bagOrigin.isEmpty)
        XCTAssertFalse(catalog.bagType.isEmpty)
        XCTAssertFalse(catalog.bagColor.isEmpty)
        XCTAssertFalse(catalog.bikeBrand.isEmpty)
        XCTAssertFalse(catalog.integrity.isEmpty)
        XCTAssertFalse(catalog.cameraProfile.isEmpty)
        XCTAssertFalse(catalog.aspectRatios.isEmpty)
    }

    func testLabelResolvesCanonicalAndCustomValues() throws {
        let catalog = try TaxonomyCatalog.loadBundled()
        XCTAssertEqual(catalog.label(for: "albert-heijn", in: catalog.bagOrigin), "Albert Heijn")
        XCTAssertEqual(catalog.label(for: "Custom Shop", in: catalog.bagOrigin), "Custom Shop")
        XCTAssertNil(catalog.label(for: "   ", in: catalog.bagOrigin))
    }

    func testMergedOptionsDeduplicatesCaseInsensitively() throws {
        let catalog = try TaxonomyCatalog.loadBundled()
        let merged = catalog.mergedOptions(
            base: catalog.bikeBrand,
            customValues: ["VanMoof", "custom-cargo", "Custom-Cargo", "   "]
        )
        let labels = merged.map(\.label)
        XCTAssertEqual(labels.filter { $0.lowercased() == "vanmoof" }.count, 1)
        XCTAssertEqual(labels.filter { $0.lowercased() == "custom-cargo" }.count, 1)
    }
}
