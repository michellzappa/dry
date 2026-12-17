import Foundation

/// Tags from a one-off review of the plates, kept beside the library (adr/0014).
///
/// Order of trust: mz's own label, then a reviewed tag, then the model guess.
/// Reviewed tags are never written to the store and never train the model.
/// Delete the file to remove them all.
public struct ReviewedTags: Codable, Equatable, Sendable {
    /// Says that there is nothing to tag, so the model guess is dropped too.
    public static let none = "none"

    public var bagOrigin: String?
    public var bagColor: String?
    public var bikeBrand: String?
    public var saddleFacing: String?
    /// Fields where mz agreed that the reviewed tag replaces the hand label.
    public var replaces: [String]?

    public init(
        bagOrigin: String? = nil,
        bagColor: String? = nil,
        bikeBrand: String? = nil,
        saddleFacing: String? = nil,
        replaces: [String]? = nil
    ) {
        self.bagOrigin = bagOrigin
        self.bagColor = bagColor
        self.bikeBrand = bikeBrand
        self.saddleFacing = saddleFacing
        self.replaces = replaces
    }

    public func replacesHand(_ field: String) -> Bool {
        replaces?.contains(field) ?? false
    }

    private struct File: Decodable {
        let version: Int
        let tags: [String: ReviewedTags]
    }

    /// Reads the review file. A tag the taxonomy does not know is dropped, so
    /// a bad file can only remove opinions, never publish a new value.
    public static func decode(_ data: Data, taxonomy: TaxonomyCatalog) throws -> [UUID: ReviewedTags] {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.version == 1 else { return [:] }

        func known(_ value: String?, _ options: [TaxonomyOption]) -> String? {
            guard let value else { return nil }
            return value == none || options.contains { $0.id == value } ? value : nil
        }

        var result: [UUID: ReviewedTags] = [:]
        for (key, tags) in file.tags {
            guard let id = UUID(uuidString: key) else { continue }
            result[id] = ReviewedTags(
                bagOrigin: known(tags.bagOrigin, taxonomy.bagOrigin),
                bagColor: known(tags.bagColor, taxonomy.bagColor),
                bikeBrand: known(tags.bikeBrand, taxonomy.bikeBrand),
                saddleFacing: known(tags.saddleFacing, taxonomy.saddleFacing),
                replaces: tags.replaces
            )
        }
        return result
    }
}
