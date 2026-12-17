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
}
