import Foundation

/// Normalized camera setup profile derived from EXIF tags.
public enum CameraProfile: String, Codable, CaseIterable, Sendable {
    case iphone15Pro5x
    case iphoneAir2x
    case other

    /// Human-readable label shown in the macOS UI and reports.
    public var displayLabel: String {
        switch self {
        case .iphone15Pro5x:
            return "iPhone 15 Pro (5x)"
        case .iphoneAir2x:
            return "iPhone Air (2x Digital)"
        case .other:
            return "Other"
        }
    }
}

/// Extraction state for ImageIO metadata on one Capture.
public enum ExifStatus: String, Codable, Sendable {
    case pending
    case extracted
    case failed
}

/// Resolution status for Gemeente Amsterdam administrative boundaries.
public enum GeoStatus: String, Codable, Sendable {
    case resolved
    case outsideAmsterdam
    case missingCoordinates
}

/// Resolved Gemeente Amsterdam Buurt, Wijk, and Stadsdeel metadata.
public struct GeoResolution: Codable, Equatable, Sendable {
    public let status: GeoStatus
    public let buurtCode: String?
    public let buurtName: String?
    public let wijkCode: String?
    public let wijkName: String?
    public let stadsdeelCode: String?
    public let stadsdeelName: String?

    public init(
        status: GeoStatus,
        buurtCode: String? = nil,
        buurtName: String? = nil,
        wijkCode: String? = nil,
        wijkName: String? = nil,
        stadsdeelCode: String? = nil,
        stadsdeelName: String? = nil
    ) {
        self.status = status
        self.buurtCode = buurtCode
        self.buurtName = buurtName
        self.wijkCode = wijkCode
        self.wijkName = wijkName
        self.stadsdeelCode = stadsdeelCode
        self.stadsdeelName = stadsdeelName
    }

    /// Compact label for lists and summary rows.
    public var displayLabel: String {
        switch status {
        case .resolved:
            if let wijkName, let buurtName, wijkName != buurtName {
                return "\(wijkName) · \(buurtName)"
            }
            return buurtName ?? wijkName ?? stadsdeelName ?? "Amsterdam"
        case .outsideAmsterdam:
            return "Outside Amsterdam"
        case .missingCoordinates:
            return "No GPS"
        }
    }
}

/// EXIF and orientation fields extracted from image headers.
public struct ExtractedExif: Codable, Equatable, Sendable {
    public let tiffMake: String?
    public let cameraModel: String?
    public let lensMake: String?
    public let lensModel: String?
    public let focalLengthMm: Double?
    public let focalLength35mm: Int?
    public let digitalZoomRatio: Double?
    public let exposureTime: Double?
    public let fNumber: Double?
    public let iso: Int?
    public let colorProfileName: String?
    public let exifOrientation: Int
    public let orientedPixelWidth: Int
    public let orientedPixelHeight: Int
    public let profile: CameraProfile

    public init(
        tiffMake: String? = nil,
        cameraModel: String? = nil,
        lensMake: String? = nil,
        lensModel: String? = nil,
        focalLengthMm: Double? = nil,
        focalLength35mm: Int? = nil,
        digitalZoomRatio: Double? = nil,
        exposureTime: Double? = nil,
        fNumber: Double? = nil,
        iso: Int? = nil,
        colorProfileName: String? = nil,
        exifOrientation: Int = 1,
        orientedPixelWidth: Int,
        orientedPixelHeight: Int,
        profile: CameraProfile
    ) {
        self.tiffMake = tiffMake
        self.cameraModel = cameraModel
        self.lensMake = lensMake
        self.lensModel = lensModel
        self.focalLengthMm = focalLengthMm
        self.focalLength35mm = focalLength35mm
        self.digitalZoomRatio = digitalZoomRatio
        self.exposureTime = exposureTime
        self.fNumber = fNumber
        self.iso = iso
        self.colorProfileName = colorProfileName
        self.exifOrientation = exifOrientation
        self.orientedPixelWidth = orientedPixelWidth
        self.orientedPixelHeight = orientedPixelHeight
        self.profile = profile
    }
}

/// Snapshot of one PhotoKit asset and its extracted EXIF state.
public struct SpikeAssetRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String { localIdentifier }

    public let localIdentifier: String
    public let cloudIdentifier: String?
    public let originalFilename: String?
    public let creationDate: Date
    public let latitude: Double?
    public let longitude: Double?
    public let horizontalAccuracy: Double?
    public let rawPixelWidth: Int
    public let rawPixelHeight: Int
    public var exifStatus: ExifStatus
    public var inCloud: Bool
    public var exifError: String?
    public var exif: ExtractedExif?

    public init(
        localIdentifier: String,
        cloudIdentifier: String? = nil,
        originalFilename: String? = nil,
        creationDate: Date,
        latitude: Double? = nil,
        longitude: Double? = nil,
        horizontalAccuracy: Double? = nil,
        rawPixelWidth: Int,
        rawPixelHeight: Int,
        exifStatus: ExifStatus = .pending,
        inCloud: Bool = false,
        exifError: String? = nil,
        exif: ExtractedExif? = nil
    ) {
        self.localIdentifier = localIdentifier
        self.cloudIdentifier = cloudIdentifier
        self.originalFilename = originalFilename
        self.creationDate = creationDate
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.rawPixelWidth = rawPixelWidth
        self.rawPixelHeight = rawPixelHeight
        self.exifStatus = exifStatus
        self.inCloud = inCloud
        self.exifError = exifError
        self.exif = exif
    }
}

/// Group of Captures anchored to its earliest Capture.
public struct SpikeClusterRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let anchorDate: Date
    public let anchorLatitude: Double?
    public let anchorLongitude: Double?
    public var geo: GeoResolution?
    public var captures: [SpikeAssetRecord]

    public init(
        id: String,
        anchorDate: Date,
        anchorLatitude: Double? = nil,
        anchorLongitude: Double? = nil,
        geo: GeoResolution? = nil,
        captures: [SpikeAssetRecord]
    ) {
        self.id = id
        self.anchorDate = anchorDate
        self.anchorLatitude = anchorLatitude
        self.anchorLongitude = anchorLongitude
        self.geo = geo
        self.captures = captures
    }

    /// Elapsed seconds between the earliest and latest Capture in this cluster.
    public var timeSpanSeconds: TimeInterval {
        guard
            let earliest = captures.map(\.creationDate).min(),
            let latest = captures.map(\.creationDate).max()
        else {
            return 0
        }
        return latest.timeIntervalSince(earliest)
    }

    /// Distinct CameraProfile values present in encounter order.
    public var cameraProfiles: [CameraProfile] {
        var seen = Set<CameraProfile>()
        var result: [CameraProfile] = []
        for capture in captures {
            let profile = capture.exif?.profile ?? .other
            if seen.insert(profile).inserted {
                result.append(profile)
            }
        }
        return result
    }
}

/// Aggregated EXIF signature counts across an Album scan.
public struct CameraSignatureSummary: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let cameraModel: String
    public let lensModel: String
    public let focalLength35mm: Int?
    public let digitalZoomRatio: Double?
    public let classifiedProfile: CameraProfile
    public let count: Int

    public init(
        id: String,
        cameraModel: String,
        lensModel: String,
        focalLength35mm: Int? = nil,
        digitalZoomRatio: Double? = nil,
        classifiedProfile: CameraProfile,
        count: Int
    ) {
        self.id = id
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.focalLength35mm = focalLength35mm
        self.digitalZoomRatio = digitalZoomRatio
        self.classifiedProfile = classifiedProfile
        self.count = count
    }
}

/// JSON export written by the Phase 0 PhotoKit spike.
public struct SpikeReport: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let albumTitle: String
    public let totalAssets: Int
    public let clusterCount: Int
    public let extractedCount: Int
    public let failedCount: Int
    public let inCloudCount: Int
    public let cameraSignatures: [CameraSignatureSummary]
    public let clusters: [SpikeClusterRecord]

    public init(
        generatedAt: Date,
        albumTitle: String,
        totalAssets: Int,
        clusterCount: Int,
        extractedCount: Int,
        failedCount: Int,
        inCloudCount: Int,
        cameraSignatures: [CameraSignatureSummary],
        clusters: [SpikeClusterRecord]
    ) {
        self.generatedAt = generatedAt
        self.albumTitle = albumTitle
        self.totalAssets = totalAssets
        self.clusterCount = clusterCount
        self.extractedCount = extractedCount
        self.failedCount = failedCount
        self.inCloudCount = inCloudCount
        self.cameraSignatures = cameraSignatures
        self.clusters = clusters
    }
}
