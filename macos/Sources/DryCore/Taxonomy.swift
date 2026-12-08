import Foundation

/// Single selectable option inside spec/taxonomy.json.
public struct TaxonomyOption: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

/// Supported Framing aspect ratio definition from spec/taxonomy.json.
public struct AspectRatioOption: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let widthRatio: Double
    public let heightRatio: Double

    public init(id: String, label: String, widthRatio: Double, heightRatio: Double) {
        self.id = id
        self.label = label
        self.widthRatio = widthRatio
        self.heightRatio = heightRatio
    }
}

/// Errors thrown while loading or decoding taxonomy.json.
public enum TaxonomyError: Error, LocalizedError {
    case resourceNotFound

    public var errorDescription: String? {
        switch self {
        case .resourceNotFound:
            return "Bundled taxonomy.json resource was not found."
        }
    }
}

/// Shared canonical taxonomy loaded from bundled spec/taxonomy.json.
public struct TaxonomyCatalog: Codable, Equatable, Sendable {
    public let version: Int
    public let bagOrigin: [TaxonomyOption]
    public let bagType: [TaxonomyOption]
    public let bagColor: [TaxonomyOption]
    public let bikeBrand: [TaxonomyOption]
    public let integrity: [TaxonomyOption]
    public let bikeState: [TaxonomyOption]
    public let saddleFacing: [TaxonomyOption]
    public let cameraProfile: [TaxonomyOption]
    public let aspectRatios: [AspectRatioOption]

    private enum CodingKeys: String, CodingKey {
        case version
        case bagOrigin
        case bagType
        case bagColor
        case bikeBrand
        case integrity
        case bikeState
        case saddleFacing
        case cameraProfile
        case aspectRatios
    }

    public init(
        version: Int,
        bagOrigin: [TaxonomyOption],
        bagType: [TaxonomyOption],
        bagColor: [TaxonomyOption],
        bikeBrand: [TaxonomyOption],
        integrity: [TaxonomyOption],
        bikeState: [TaxonomyOption] = [],
        saddleFacing: [TaxonomyOption] = [],
        cameraProfile: [TaxonomyOption],
        aspectRatios: [AspectRatioOption]
    ) {
        self.version = version
        self.bagOrigin = bagOrigin
        self.bagType = bagType
        self.bagColor = bagColor
        self.bikeBrand = bikeBrand
        self.integrity = integrity
        self.bikeState = bikeState
        self.saddleFacing = saddleFacing
        self.cameraProfile = cameraProfile
        self.aspectRatios = aspectRatios
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        bagOrigin = try container.decode([TaxonomyOption].self, forKey: .bagOrigin)
        bagType = try container.decode([TaxonomyOption].self, forKey: .bagType)
        bagColor = try container.decode([TaxonomyOption].self, forKey: .bagColor)
        bikeBrand = try container.decode([TaxonomyOption].self, forKey: .bikeBrand)
        integrity = try container.decode([TaxonomyOption].self, forKey: .integrity)
        bikeState = try container.decodeIfPresent([TaxonomyOption].self, forKey: .bikeState) ?? []
        saddleFacing = try container.decodeIfPresent([TaxonomyOption].self, forKey: .saddleFacing) ?? []
        cameraProfile = try container.decode([TaxonomyOption].self, forKey: .cameraProfile)
        aspectRatios = try container.decode([AspectRatioOption].self, forKey: .aspectRatios)
    }

    public static func loadBundled() throws -> TaxonomyCatalog {
        guard let url = Bundle.module.url(forResource: "taxonomy", withExtension: "json") else {
            throw TaxonomyError.resourceNotFound
        }
        let data = try Data(contentsOf: url)
        return try decode(from: data)
    }

    public static func decode(from data: Data) throws -> TaxonomyCatalog {
        try JSONDecoder().decode(TaxonomyCatalog.self, from: data)
    }

    /// Returns the canonical label when value matches an option ID, or value itself for custom strings.
    public func label(for value: String?, in options: [TaxonomyOption]) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if let match = options.first(where: { $0.id.caseInsensitiveCompare(value) == .orderedSame }) {
            return match.label
        }
        return value
    }

    /// Merges custom local values not already present in base options.
    public func mergedOptions(base: [TaxonomyOption], customValues: [String]) -> [TaxonomyOption] {
        var result = base
        var seen = Set(base.flatMap { [$0.id.lowercased(), $0.label.lowercased()] })

        for raw in customValues {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                result.append(TaxonomyOption(id: trimmed, label: trimmed))
            }
        }

        return result
    }
}
