import Foundation

/// Portable JSON snapshot mirroring the SwiftData store.
public struct LibraryBackup: Codable, Equatable, Sendable {
    public let backupVersion: Int
    public let exportedAt: Date
    public let albumTitle: String
    public let specimens: [SpecimenBackup]
    public let captures: [CaptureBackup]
    public let presets: [ExportPresetBackup]

    public init(
        backupVersion: Int = 1,
        exportedAt: Date,
        albumTitle: String,
        specimens: [SpecimenBackup],
        captures: [CaptureBackup],
        presets: [ExportPresetBackup]
    ) {
        self.backupVersion = backupVersion
        self.exportedAt = exportedAt
        self.albumTitle = albumTitle
        self.specimens = specimens
        self.captures = captures
        self.presets = presets
    }
}

/// Serializable Specimen record inside dry-library-backup.json.
public struct SpecimenBackup: Codable, Equatable, Sendable {
    public let id: UUID
    public let slug: String?
    public let status: SpecimenStatus
    public let capturedAt: Date
    public let curatedAt: Date?
    public let heroCaptureId: String?
    public let clusterLocked: Bool
    public let buurtCode: String?
    public let buurtName: String?
    public let wijkCode: String?
    public let wijkName: String?
    public let stadsdeelCode: String?
    public let stadsdeelName: String?
    public let neighborhoodOverride: String?
    public let geoStatus: GeoStatus
    public let bikeBrand: String?
    public let bagOrigin: String?
    public let bagType: String?
    public let bagColor: String?
    public let integrity: BagIntegrity?
    public let bikeState: BikeState?
    public let saddleFacing: SaddleFacing?
    public let notes: String?
    public let cropX: Double
    public let cropY: Double
    public let cropWidth: Double
    public let cropHeight: Double
    public let rotationDegrees: Double
    public let aspectRatio: AspectRatio
    public let pendingSuggestion: TriageSuggestion?

    public init(
        id: UUID,
        slug: String?,
        status: SpecimenStatus,
        capturedAt: Date,
        curatedAt: Date?,
        heroCaptureId: String?,
        clusterLocked: Bool,
        buurtCode: String?,
        buurtName: String?,
        wijkCode: String?,
        wijkName: String?,
        stadsdeelCode: String?,
        stadsdeelName: String?,
        neighborhoodOverride: String?,
        geoStatus: GeoStatus,
        bikeBrand: String?,
        bagOrigin: String?,
        bagType: String?,
        bagColor: String?,
        integrity: BagIntegrity?,
        bikeState: BikeState? = nil,
        saddleFacing: SaddleFacing? = nil,
        notes: String?,
        cropX: Double,
        cropY: Double,
        cropWidth: Double,
        cropHeight: Double,
        rotationDegrees: Double,
        aspectRatio: AspectRatio,
        pendingSuggestion: TriageSuggestion? = nil
    ) {
        self.id = id
        self.slug = slug
        self.status = status
        self.capturedAt = capturedAt
        self.curatedAt = curatedAt
        self.heroCaptureId = heroCaptureId
        self.clusterLocked = clusterLocked
        self.buurtCode = buurtCode
        self.buurtName = buurtName
        self.wijkCode = wijkCode
        self.wijkName = wijkName
        self.stadsdeelCode = stadsdeelCode
        self.stadsdeelName = stadsdeelName
        self.neighborhoodOverride = neighborhoodOverride
        self.geoStatus = geoStatus
        self.bikeBrand = bikeBrand
        self.bagOrigin = bagOrigin
        self.bagType = bagType
        self.bagColor = bagColor
        self.integrity = integrity
        self.bikeState = bikeState
        self.saddleFacing = saddleFacing
        self.notes = notes
        self.cropX = cropX
        self.cropY = cropY
        self.cropWidth = cropWidth
        self.cropHeight = cropHeight
        self.rotationDegrees = rotationDegrees
        self.aspectRatio = aspectRatio
        self.pendingSuggestion = pendingSuggestion
    }
}

/// Serializable Capture record inside dry-library-backup.json.
public struct CaptureBackup: Codable, Equatable, Sendable {
    public let localIdentifier: String
    public let cloudIdentifier: String?
    public let originalFilename: String?
    public let creationDate: Date
    public let latitude: Double?
    public let longitude: Double?
    public let horizontalAccuracy: Double?
    public let orientedPixelWidth: Int
    public let orientedPixelHeight: Int
    public let exifStatus: ExifStatus
    public let missingFromPhotos: Bool
    public let cameraModel: String?
    public let lensModel: String?
    public let focalLengthMm: Double?
    public let focalLength35mm: Int?
    public let digitalZoomRatio: Double?
    public let exposureTime: Double?
    public let fNumber: Double?
    public let iso: Int?
    public let colorProfileName: String?
    public let cameraProfile: CameraProfile
    public let specimenId: UUID?

    public init(
        localIdentifier: String,
        cloudIdentifier: String?,
        originalFilename: String?,
        creationDate: Date,
        latitude: Double?,
        longitude: Double?,
        horizontalAccuracy: Double?,
        orientedPixelWidth: Int,
        orientedPixelHeight: Int,
        exifStatus: ExifStatus,
        missingFromPhotos: Bool,
        cameraModel: String?,
        lensModel: String?,
        focalLengthMm: Double?,
        focalLength35mm: Int?,
        digitalZoomRatio: Double?,
        exposureTime: Double?,
        fNumber: Double?,
        iso: Int?,
        colorProfileName: String?,
        cameraProfile: CameraProfile,
        specimenId: UUID?
    ) {
        self.localIdentifier = localIdentifier
        self.cloudIdentifier = cloudIdentifier
        self.originalFilename = originalFilename
        self.creationDate = creationDate
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.orientedPixelWidth = orientedPixelWidth
        self.orientedPixelHeight = orientedPixelHeight
        self.exifStatus = exifStatus
        self.missingFromPhotos = missingFromPhotos
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.focalLengthMm = focalLengthMm
        self.focalLength35mm = focalLength35mm
        self.digitalZoomRatio = digitalZoomRatio
        self.exposureTime = exposureTime
        self.fNumber = fNumber
        self.iso = iso
        self.colorProfileName = colorProfileName
        self.cameraProfile = cameraProfile
        self.specimenId = specimenId
    }
}

/// Serializable ExportPreset record inside dry-library-backup.json.
public struct ExportPresetBackup: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let target: ExportTarget
    public let aspectRatio: AspectRatio
    public let longEdgePx: Int
    public let bleedMm: Double
    public let dpi: Int
    public let colorSpace: ExportColorSpace
    public let format: ExportImageFormat
    public let gpsPolicy: GPSPolicy

    public init(
        id: UUID,
        name: String,
        target: ExportTarget,
        aspectRatio: AspectRatio,
        longEdgePx: Int,
        bleedMm: Double,
        dpi: Int,
        colorSpace: ExportColorSpace,
        format: ExportImageFormat,
        gpsPolicy: GPSPolicy
    ) {
        self.id = id
        self.name = name
        self.target = target
        self.aspectRatio = aspectRatio
        self.longEdgePx = longEdgePx
        self.bleedMm = bleedMm
        self.dpi = dpi
        self.colorSpace = colorSpace
        self.format = format
        self.gpsPolicy = gpsPolicy
    }
}

/// Encodes and decodes LibraryBackup JSON with ISO-8601 dates and sorted keys.
public enum LibraryBackupCodec {
    public static func encode(_ backup: LibraryBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    public static func decode(_ data: Data) throws -> LibraryBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LibraryBackup.self, from: data)
    }
}
