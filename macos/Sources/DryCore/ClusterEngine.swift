import CoreLocation
import Foundation

/// Thresholds for anchor-based spatiotemporal clustering.
public struct ClusterConfig: Equatable, Sendable {
    public let maxTimeDelta: TimeInterval
    public let maxDistanceMeters: Double
    public let missingGPSTimeDelta: TimeInterval
    /// A follow-up shot this soon after the anchor joins it when the two fixes
    /// overlap within their reported GPS accuracy. Phone GPS in the city drifts
    /// 15 to 70 m between shots seconds apart, so a fixed 15 m split one bike
    /// into two Specimens.
    public let followUpTimeDelta: TimeInterval
    /// Upper bound on the accuracy-widened radius for a follow-up shot.
    public let maxFollowUpDistanceMeters: Double
    /// Two shots close in time and place still stay apart when their whole-frame
    /// Vision feature prints are further apart than this. Two bikes parked side
    /// by side, shot from each side seconds apart, otherwise fold into one.
    public let maxLookDistance: Float

    public init(
        maxTimeDelta: TimeInterval = 90,
        maxDistanceMeters: Double = 15,
        missingGPSTimeDelta: TimeInterval = 15,
        followUpTimeDelta: TimeInterval = 20,
        maxFollowUpDistanceMeters: Double = 100,
        maxLookDistance: Float = 0.8
    ) {
        self.maxTimeDelta = maxTimeDelta
        self.maxDistanceMeters = maxDistanceMeters
        self.missingGPSTimeDelta = missingGPSTimeDelta
        self.followUpTimeDelta = followUpTimeDelta
        self.maxFollowUpDistanceMeters = maxFollowUpDistanceMeters
        self.maxLookDistance = maxLookDistance
    }
}

/// Time and optional WGS84 position of one Capture, as the clustering rule sees it.
public struct ClusterPoint: Equatable, Sendable {
    public let date: Date
    public let latitude: Double?
    public let longitude: Double?
    /// Reported horizontal accuracy in metres, when the photo has one.
    public let horizontalAccuracy: Double?

    public init(date: Date, latitude: Double?, longitude: Double?, horizontalAccuracy: Double? = nil) {
        self.date = date
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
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
            if distance <= config.maxDistanceMeters { return true }
            guard timeDelta <= config.followUpTimeDelta else { return false }
            let overlap = max(point.horizontalAccuracy ?? 0, 0) + max(anchor.horizontalAccuracy ?? 0, 0)
            return distance <= min(overlap, config.maxFollowUpDistanceMeters)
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
        matchingAnchorIndices(for: point, anchors: anchors, config: config).first
    }

    /// Every anchor that accepts `point` on time and place, newest first, so the
    /// caller can skip one that fails the look check and try the next.
    public static func matchingAnchorIndices(
        for point: ClusterPoint,
        anchors: [ClusterPoint?],
        config: ClusterConfig = ClusterConfig()
    ) -> [Int] {
        anchors.indices.reversed().filter { index in
            guard let anchor = anchors[index] else { return false }
            return matches(point, anchor: anchor, config: config)
        }
    }

    /// True when a new shot looks like the Specimen it would join. `distances`
    /// holds its feature-print distance to each member that has a print. With no
    /// print to compare, time and place decide alone, as before.
    public static func looksAlike(distances: [Float], config: ClusterConfig = ClusterConfig()) -> Bool {
        guard let nearest = distances.min() else { return true }
        return nearest <= config.maxLookDistance
    }
}
