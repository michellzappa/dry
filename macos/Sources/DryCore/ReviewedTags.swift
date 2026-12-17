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
    /// The bag, as x, y, width, height in the normalized source photo (top-left origin).
    public var bagBox: NormalizedRect?
    /// The hero capture the box was measured on; a box for another capture is ignored.
    public var boxCapture: String?
    /// False when the bag is not on the saddle (fallen, held, missing): the photo stays out of grids.
    public var bagOnSaddle: Bool?

    public init(
        bagOrigin: String? = nil,
        bagColor: String? = nil,
        bikeBrand: String? = nil,
        saddleFacing: String? = nil,
        replaces: [String]? = nil,
        bagBox: NormalizedRect? = nil,
        bagOnSaddle: Bool? = nil,
        boxCapture: String? = nil
    ) {
        self.bagOrigin = bagOrigin
        self.bagColor = bagColor
        self.bikeBrand = bikeBrand
        self.saddleFacing = saddleFacing
        self.replaces = replaces
        self.bagBox = bagBox
        self.bagOnSaddle = bagOnSaddle
        self.boxCapture = boxCapture
    }

    /// The bag box, when it was measured on this hero capture.
    public func bagBox(forHero heroCaptureId: String?) -> NormalizedRect? {
        guard let bagBox, boxCapture == nil || boxCapture == heroCaptureId else { return nil }
        return bagBox
    }

    public func replacesHand(_ field: String) -> Bool {
        replaces?.contains(field) ?? false
    }

    private struct Entry: Decodable {
        let bagOrigin: String?
        let bagColor: String?
        let bikeBrand: String?
        let saddleFacing: String?
        let replaces: [String]?
        let bagBox: [Double]?
        let bagOnSaddle: Bool?
        let boxCapture: String?
    }

    private struct File: Decodable {
        let version: Int
        let tags: [String: Entry]
    }

    /// A box inside the photo, or nil. A bad box is dropped, never clamped into a guess.
    static func box(_ raw: [Double]?) -> NormalizedRect? {
        guard let raw, raw.count == 4, raw.allSatisfy({ $0.isFinite }) else { return nil }
        let rect = NormalizedRect(x: raw[0], y: raw[1], width: raw[2], height: raw[3])
        guard rect.x >= 0, rect.y >= 0, rect.width > 0.005, rect.height > 0.005,
              rect.x + rect.width <= 1.001, rect.y + rect.height <= 1.001 else { return nil }
        return rect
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
                replaces: tags.replaces,
                bagBox: box(tags.bagBox),
                bagOnSaddle: tags.bagOnSaddle,
                boxCapture: tags.boxCapture
            )
        }
        return result
    }
}
