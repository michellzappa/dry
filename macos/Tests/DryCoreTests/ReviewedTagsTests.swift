import XCTest
@testable import DryCore

final class ReviewedTagsTests: XCTestCase {
    func testKeepsKnownTagsAndNoneDropsTheRest() throws {
        let taxonomy = try TaxonomyCatalog.loadBundled()
        let id = UUID()
        let json = """
        {"version":1,"tags":{"\(id.uuidString)":{"bagColor":"clear","bikeBrand":"none",
        "saddleFacing":"up","bagOrigin":"jumbo","replaces":["bagColor"]},"not-an-id":{}}}
        """
        let tags = try ReviewedTags.decode(Data(json.utf8), taxonomy: taxonomy)

        XCTAssertEqual(tags.count, 1)
        XCTAssertEqual(tags[id]?.bagColor, "clear")
        XCTAssertEqual(tags[id]?.bikeBrand, ReviewedTags.none)
        XCTAssertEqual(tags[id]?.bagOrigin, "jumbo")
        XCTAssertNil(tags[id]?.saddleFacing)
        XCTAssertEqual(tags[id]?.replacesHand("bagColor"), true)
        XCTAssertEqual(tags[id]?.replacesHand("bikeBrand"), false)
    }

    func testReadsBagBoxAndDropsABadOne() throws {
        let taxonomy = try TaxonomyCatalog.loadBundled()
        let good = UUID()
        let bad = UUID()
        let json = """
        {"version":1,"tags":{"\(good.uuidString)":{"bagBox":[0.2,0.3,0.4,0.25],"bagOnSaddle":false},
        "\(bad.uuidString)":{"bagBox":[0.8,0.3,0.4,0.25]}}}
        """
        let tags = try ReviewedTags.decode(Data(json.utf8), taxonomy: taxonomy)

        XCTAssertEqual(tags[good]?.bagBox, NormalizedRect(x: 0.2, y: 0.3, width: 0.4, height: 0.25))
        XCTAssertEqual(tags[good]?.bagOnSaddle, false)
        XCTAssertNil(tags[bad]?.bagBox)
        XCTAssertNil(tags[bad]?.bagOnSaddle)
    }
}
