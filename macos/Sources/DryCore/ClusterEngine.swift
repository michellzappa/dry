import CoreLocation
import Foundation

/// Thresholds for anchor-based spatiotemporal clustering.
public struct ClusterConfig: Equatable, Sendable {
    public let maxTimeDelta: TimeInterval
    public let maxDistanceMeters: Double
    public let missingGPSTimeDelta: TimeInterval

    public init(
        maxTimeDelta: TimeInterval = 90,
        maxDistanceMeters: Double = 15,
        missingGPSTimeDelta: TimeInterval = 15
    ) {
        self.maxTimeDelta = maxTimeDelta
        self.maxDistanceMeters = maxDistanceMeters
        self.missingGPSTimeDelta = missingGPSTimeDelta
    }
}

/// Time and optional WGS84 position of one Capture, as the clustering rule sees it.
public struct ClusterPoint: Equatable, Sendable {
    public let date: Date
    public let latitude: Double?
    public let longitude: Double?

    public init(date: Date, latitude: Double?, longitude: Double?) {
        self.date = date
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// The single clustering rule for Dry: a new Capture joins a Specimen when it is
/// close in time and space to that Specimen's anchor (its earliest Capture).
/// Comparing against the anchor, not every member, stops a walk along a row of
/// parked bikes from chaining into one Specimen.
public enum ClusterEngine {
    /// True when `point` belongs to the Specimen whose anchor is `anchor`.
    public static func matches(
        _ point: ClusterPoint,
        anchor: ClusterPoint,
        config: ClusterConfig = ClusterConfig()
    ) -> Bool {
        let timeDelta = abs(point.date.timeIntervalSince(anchor.date))
        guard timeDelta <= config.maxTimeDelta else { return false }

        if
            let lat = point.latitude,
            let lon = point.longitude,
            let anchorLat = anchor.latitude,
            let anchorLon = anchor.longitude
        {
            let distance = CLLocation(latitude: lat, longitude: lon)
                .distance(from: CLLocation(latitude: anchorLat, longitude: anchorLon))
            return distance <= config.maxDistanceMeters
        }
        return timeDelta <= config.missingGPSTimeDelta
    }

    /// Index of the newest anchor that accepts `point`, searching from the end.
    /// A `nil` anchor (a locked or empty Specimen) never matches.
    public static func matchingAnchorIndex(
        for point: ClusterPoint,
        anchors: [ClusterPoint?],
        config: ClusterConfig = ClusterConfig()
    ) -> Int? {
        for index in anchors.indices.reversed() {
            if let anchor = anchors[index], matches(point, anchor: anchor, config: config) {
                return index
            }
        }
        return nil
    }
}
