import Foundation

/// Sequential human-readable slug generator (dry-0001, dry-0002, ...).
public enum SlugAllocator {
    public static func nextSlug(existingSlugs: Set<String>, prefix: String = "dry") -> String {
        let targetPrefix = prefix.lowercased() + "-"
        var highestIndex = 0

        for slug in existingSlugs {
            let lowered = slug.lowercased()
            guard lowered.hasPrefix(targetPrefix) else { continue }
            let suffix = lowered.dropFirst(targetPrefix.count)
            if let value = Int(suffix), value > highestIndex {
                highestIndex = value
            }
        }

        let next = highestIndex + 1
        return String(format: "%@-%04d", prefix.lowercased(), next)
    }
}

/// Coordinate coarsening for public Web Archive exports.
public enum GPSCoarsener {
    public struct Coordinates: Codable, Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    // ~150m grid at Amsterdam latitude (52.37 N).
    private static let latStep = 0.00135
    private static let lonStep = 0.00220

    public static func apply(
        policy: GPSPolicy,
        latitude: Double?,
        longitude: Double?,
        buurtCentroid: Coordinates? = nil
    ) -> Coordinates? {
        switch policy {
        case .exact:
            guard let latitude, let longitude else { return nil }
            return Coordinates(latitude: latitude, longitude: longitude)
        case .omit:
            return nil
        case .buurtCentroid:
            return buurtCentroid
        case .coarsen150m:
            guard let latitude, let longitude else { return nil }
            let snappedLat = (floor(latitude / latStep) + 0.5) * latStep
            let snappedLon = (floor(longitude / lonStep) + 0.5) * lonStep
            return Coordinates(
                latitude: (snappedLat * 1_000_000).rounded() / 1_000_000,
                longitude: (snappedLon * 1_000_000).rounded() / 1_000_000
            )
        }
    }
}
