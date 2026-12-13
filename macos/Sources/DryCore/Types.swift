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
    case manualOverride
}

/// Curation workflow state for one Specimen.
public enum SpecimenStatus: String, Codable, CaseIterable, Sendable {
    case inbox
    case curated
    case archived

    public var displayLabel: String {
        switch self {
        case .inbox: return "Auto"
        case .curated: return "Refined"
        case .archived: return "Excluded"
        }
    }
}

/// Physical condition of the saddle cover.
public enum BagIntegrity: String, Codable, CaseIterable, Sendable {
    case intact
    case torn
    case waterlogged
    case textile

    public var displayLabel: String {
        switch self {
        case .intact: return "Intact"
        case .torn: return "Torn"
        case .waterlogged: return "Waterlogged"
        case .textile: return "Textile"
        }
    }
}

/// Bike stationary vs mounted rider state.
public enum BikeState: String, Codable, CaseIterable, Sendable {
    case parked
    case mounted

    public var displayLabel: String {
        switch self {
        case .parked: return "Parked"
        case .mounted: return "Mounted"
        }
    }
}

/// Direction the saddle nose faces in the plate (left/right for book spreads).
public enum SaddleFacing: String, Codable, CaseIterable, Sendable {
    case left
    case right

    public var displayLabel: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

/// Time-of-day capture window evaluated in Amsterdam local time.
public enum TimeOfDayBucket: String, Codable, CaseIterable, Sendable {
    case morning
    case afternoon
    case evening
    case night

    public var displayLabel: String {
        switch self {
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }

    public static func from(
        date: Date,
        timeZone: TimeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
    ) -> TimeOfDayBucket {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 6..<12: return .morning
        case 12..<18: return .afternoon
        case 18..<22: return .evening
        default: return .night
        }
    }
}

/// Public coordinate policy applied during Web Bundle export.
public enum GPSPolicy: String, Codable, CaseIterable, Sendable {
    case coarsen10m
    case coarsen150m
    case buurtCentroid
    case exact
    case omit

    public var displayLabel: String {
        switch self {
        case .coarsen10m: return "Coarsen 10m"
        case .coarsen150m: return "Coarsen 150m"
        case .buurtCentroid: return "Buurt Centroid"
        case .exact: return "Exact"
        case .omit: return "Omit"
        }
    }
}

/// Target pipeline for an ExportPreset.
public enum ExportTarget: String, Codable, CaseIterable, Sendable {
    case web
    case print
}

/// Color profile for exported plates.
public enum ExportColorSpace: String, Codable, CaseIterable, Sendable {
    case srgb
    case displayP3
}

/// File format for exported plates.
public enum ExportImageFormat: String, Codable, CaseIterable, Sendable {
    case jpeg
    case tiff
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
            return wijkName ?? buurtName ?? stadsdeelName ?? "Amsterdam"
        case .outsideAmsterdam:
            return "Outside Amsterdam"
        case .missingCoordinates:
            return "No GPS"
        case .manualOverride:
            return buurtName ?? wijkName ?? stadsdeelName ?? "Manual"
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
