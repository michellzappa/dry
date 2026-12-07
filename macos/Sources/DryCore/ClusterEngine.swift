import CoreLocation
import Foundation

/// Thresholds for anchor-based spatiotemporal clustering.
public struct ClusterConfig: Sendable {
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

/// Groups Captures into Specimens against each cluster's anchor Capture.
public enum ClusterEngine {
    /// Groups Captures into deterministic clusters without single-linkage chaining.
    public static func cluster(
        _ captures: [SpikeAssetRecord],
        config: ClusterConfig = ClusterConfig(),
        geoResolver: AmsterdamGeoResolver? = nil
    ) -> [SpikeClusterRecord] {
        let sorted = captures.sorted { lhs, rhs in
            if lhs.creationDate != rhs.creationDate {
                return lhs.creationDate < rhs.creationDate
            }
            return lhs.localIdentifier < rhs.localIdentifier
        }

        var clusters: [SpikeClusterRecord] = []

        for capture in sorted {
            if let matchIndex = findMatchingClusterIndex(
                for: capture,
                in: clusters,
                config: config
            ) {
                clusters[matchIndex].captures.append(capture)
            } else {
                let resolvedGeo = geoResolver?.resolve(
                    latitude: capture.latitude,
                    longitude: capture.longitude
                )
                let cluster = SpikeClusterRecord(
                    id: capture.localIdentifier,
                    anchorDate: capture.creationDate,
                    anchorLatitude: capture.latitude,
                    anchorLongitude: capture.longitude,
                    geo: resolvedGeo,
                    captures: [capture]
                )
                clusters.append(cluster)
            }
        }

        return clusters
    }

    /// Aggregates distinct EXIF camera signatures sorted by descending frequency.
    public static func summarizeSignatures(
        _ captures: [SpikeAssetRecord]
    ) -> [CameraSignatureSummary] {
        struct Key: Hashable {
            let cameraModel: String
            let lensModel: String
            let focalLength35mm: Int?
            let roundedZoom: Double?
            let profile: CameraProfile
        }

        var counts: [Key: Int] = [:]

        for capture in captures {
            guard let exif = capture.exif else { continue }
            let roundedZoom = exif.digitalZoomRatio.map { ($0 * 100).rounded() / 100 }
            let key = Key(
                cameraModel: exif.cameraModel ?? "Unknown",
                lensModel: exif.lensModel ?? "Unknown",
                focalLength35mm: exif.focalLength35mm,
                roundedZoom: roundedZoom,
                profile: exif.profile
            )
            counts[key, default: 0] += 1
        }

        return counts.map { key, count in
            let focalText = key.focalLength35mm.map(String.init) ?? "nil"
            let zoomText = key.roundedZoom.map { String(format: "%.2f", $0) } ?? "nil"
            let identifier = "\(key.cameraModel)|\(key.lensModel)|\(focalText)|\(zoomText)|\(key.profile.rawValue)"

            return CameraSignatureSummary(
                id: identifier,
                cameraModel: key.cameraModel,
                lensModel: key.lensModel,
                focalLength35mm: key.focalLength35mm,
                digitalZoomRatio: key.roundedZoom,
                classifiedProfile: key.profile,
                count: count
            )
        }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count {
                return lhs.count > rhs.count
            }
            if lhs.cameraModel != rhs.cameraModel {
                return lhs.cameraModel < rhs.cameraModel
            }
            return lhs.id < rhs.id
        }
    }

    private static func findMatchingClusterIndex(
        for capture: SpikeAssetRecord,
        in clusters: [SpikeClusterRecord],
        config: ClusterConfig
    ) -> Int? {
        for index in clusters.indices.reversed() {
            let anchor = clusters[index]
            let timeDelta = abs(capture.creationDate.timeIntervalSince(anchor.anchorDate))

            if timeDelta > config.maxTimeDelta {
                // Sorted input guarantees all earlier anchors have an even larger delta.
                break
            }

            if
                let capLat = capture.latitude,
                let capLon = capture.longitude,
                let ancLat = anchor.anchorLatitude,
                let ancLon = anchor.anchorLongitude
            {
                let captureLocation = CLLocation(latitude: capLat, longitude: capLon)
                let anchorLocation = CLLocation(latitude: ancLat, longitude: ancLon)
                if captureLocation.distance(from: anchorLocation) <= config.maxDistanceMeters {
                    return index
                }
            } else if timeDelta <= config.missingGPSTimeDelta {
                return index
            }
        }

        return nil
    }
}
