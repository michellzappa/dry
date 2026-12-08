import CoreLocation
import DryCore
import Foundation
import SwiftData

/// Primary domain entity representing one electric bike and saddle cover sighting.
@Model
public final class Specimen {
    @Attribute(.unique) public var id: UUID
    public var slug: String?
    public var statusRaw: String
    public var capturedAt: Date
    public var curatedAt: Date?
    public var heroCaptureId: String?
    public var clusterLocked: Bool

    // Geography metadata
    public var buurtCode: String?
    public var buurtName: String?
    public var wijkCode: String?
    public var wijkName: String?
    public var stadsdeelCode: String?
    public var stadsdeelName: String?
    public var neighborhoodOverride: String?
    public var geoStatusRaw: String

    // Taxonomy metadata
    public var bikeBrand: String?
    public var bagOrigin: String?
    public var bagType: String?
    public var bagColor: String?
    public var integrityRaw: String?
    public var bikeStateRaw: String?
    public var saddleFacingRaw: String?
    public var notes: String?

    // Normalized framing metadata
    public var cropX: Double
    public var cropY: Double
    public var cropWidth: Double
    public var cropHeight: Double
    public var rotationDegrees: Double
    public var aspectRatioRaw: String

    // Unconfirmed AI suggestion payload stored separately from confirmed fields
    public var pendingSuggestionJSON: Data?

    @Relationship(deleteRule: .nullify, inverse: \Capture.specimen)
    public var captures: [Capture] = []

    public init(
        id: UUID = UUID(),
        slug: String? = nil,
        status: SpecimenStatus = .inbox,
        capturedAt: Date,
        curatedAt: Date? = nil,
        heroCaptureId: String? = nil,
        clusterLocked: Bool = false,
        buurtCode: String? = nil,
        buurtName: String? = nil,
        wijkCode: String? = nil,
        wijkName: String? = nil,
        stadsdeelCode: String? = nil,
        stadsdeelName: String? = nil,
        neighborhoodOverride: String? = nil,
        geoStatus: GeoStatus = .missingCoordinates,
        bikeBrand: String? = nil,
        bagOrigin: String? = nil,
        bagType: String? = nil,
        bagColor: String? = nil,
        integrity: BagIntegrity? = nil,
        bikeState: BikeState? = nil,
        saddleFacing: SaddleFacing? = nil,
        notes: String? = nil,
        cropX: Double = 0.0,
        cropY: Double = 0.0,
        cropWidth: Double = 1.0,
        cropHeight: Double = 1.0,
        rotationDegrees: Double = 0.0,
        aspectRatio: AspectRatio = .fourByFive,
        pendingSuggestionJSON: Data? = nil
    ) {
        self.id = id
        self.slug = slug
        self.statusRaw = status.rawValue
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
        self.geoStatusRaw = geoStatus.rawValue
        self.bikeBrand = bikeBrand
        self.bagOrigin = bagOrigin
        self.bagType = bagType
        self.bagColor = bagColor
        self.integrityRaw = integrity?.rawValue
        self.bikeStateRaw = bikeState?.rawValue
        self.saddleFacingRaw = saddleFacing?.rawValue
        self.notes = notes
        self.cropX = cropX
        self.cropY = cropY
        self.cropWidth = cropWidth
        self.cropHeight = cropHeight
        self.rotationDegrees = rotationDegrees
        self.aspectRatioRaw = aspectRatio.rawValue
        self.pendingSuggestionJSON = pendingSuggestionJSON
    }

    public var status: SpecimenStatus {
        get { SpecimenStatus(rawValue: statusRaw) ?? .inbox }
        set { statusRaw = newValue.rawValue }
    }

    public var geoStatus: GeoStatus {
        get { GeoStatus(rawValue: geoStatusRaw) ?? .missingCoordinates }
        set { geoStatusRaw = newValue.rawValue }
    }

    public var integrity: BagIntegrity? {
        get { integrityRaw.flatMap(BagIntegrity.init(rawValue:)) }
        set { integrityRaw = newValue?.rawValue }
    }

    public var bikeState: BikeState? {
        get { bikeStateRaw.flatMap(BikeState.init(rawValue:)) }
        set { bikeStateRaw = newValue?.rawValue }
    }

    public var saddleFacing: SaddleFacing? {
        get { saddleFacingRaw.flatMap(SaddleFacing.init(rawValue:)) }
        set { saddleFacingRaw = newValue?.rawValue }
    }

    public var timeOfDayBucket: TimeOfDayBucket {
        TimeOfDayBucket.from(date: capturedAt)
    }

    public var aspectRatio: AspectRatio {
        get { AspectRatio(rawValue: aspectRatioRaw) ?? .fourByFive }
        set { aspectRatioRaw = newValue.rawValue }
    }

    public var framing: FramingState {
        get {
            FramingState(
                crop: NormalizedRect(x: cropX, y: cropY, width: cropWidth, height: cropHeight),
                rotationDegrees: rotationDegrees,
                aspectRatio: aspectRatio
            )
        }
        set {
            let clampedCrop = newValue.crop.clamped()
            cropX = clampedCrop.x
            cropY = clampedCrop.y
            cropWidth = clampedCrop.width
            cropHeight = clampedCrop.height
            rotationDegrees = min(max(newValue.rotationDegrees, -15.0), 15.0)
            aspectRatio = newValue.aspectRatio
        }
    }

    public var sortedCaptures: [Capture] {
        captures.sorted { lhs, rhs in
            if lhs.creationDate != rhs.creationDate {
                return lhs.creationDate < rhs.creationDate
            }
            return lhs.localIdentifier < rhs.localIdentifier
        }
    }

    public var anchorCapture: Capture? {
        sortedCaptures.first
    }

    public var heroCapture: Capture? {
        if let heroCaptureId,
           let match = captures.first(where: { $0.localIdentifier == heroCaptureId }) {
            return match
        }
        return sortedCaptures.first
    }

    public var hasMissingHero: Bool {
        heroCapture?.missingFromPhotos ?? false
    }

    public var displayNeighborhood: String {
        if let override = neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return override
        }
        let resolution = GeoResolution(
            status: geoStatus,
            buurtCode: buurtCode,
            buurtName: buurtName,
            wijkCode: wijkCode,
            wijkName: wijkName,
            stadsdeelCode: stadsdeelCode,
            stadsdeelName: stadsdeelName
        )
        return resolution.displayLabel
    }

    public var anchorLatitude: Double? {
        heroCapture?.latitude ?? anchorCapture?.latitude
    }

    public var anchorLongitude: Double? {
        heroCapture?.longitude ?? anchorCapture?.longitude
    }

    public func applyGeoResolution(_ geo: GeoResolution) {
        self.geoStatus = geo.status
        self.buurtCode = geo.buurtCode
        self.buurtName = geo.buurtName
        self.wijkCode = geo.wijkCode
        self.wijkName = geo.wijkName
        self.stadsdeelCode = geo.stadsdeelCode
        self.stadsdeelName = geo.stadsdeelName
    }

    public func resolutionAssessment(floorPx: Int = 1600) -> ResolutionAssessment? {
        guard let hero = heroCapture else { return nil }
        return FramingCalculator.assessResolution(
            orientedWidth: hero.orientedPixelWidth,
            orientedHeight: hero.orientedPixelHeight,
            framing: framing,
            digitalZoomRatio: hero.digitalZoomRatio,
            floorPx: floorPx
        )
    }
}

/// PhotoKit asset reference 1:1 with one PHAsset in the watched Album.
@Model
public final class Capture {
    @Attribute(.unique) public var localIdentifier: String
    public var cloudIdentifier: String?
    public var originalFilename: String?
    public var creationDate: Date
    public var latitude: Double?
    public var longitude: Double?
    public var horizontalAccuracy: Double?
    public var orientedPixelWidth: Int
    public var orientedPixelHeight: Int
    public var exifStatusRaw: String
    public var missingFromPhotos: Bool

    // Extracted EXIF fields
    public var cameraModel: String?
    public var lensModel: String?
    public var focalLengthMm: Double?
    public var focalLength35mm: Int?
    public var digitalZoomRatio: Double?
    public var exposureTime: Double?
    public var fNumber: Double?
    public var iso: Int?
    public var colorProfileName: String?
    public var cameraProfileRaw: String

    public var specimen: Specimen?

    public init(
        localIdentifier: String,
        cloudIdentifier: String? = nil,
        originalFilename: String? = nil,
        creationDate: Date,
        latitude: Double? = nil,
        longitude: Double? = nil,
        horizontalAccuracy: Double? = nil,
        orientedPixelWidth: Int,
        orientedPixelHeight: Int,
        exifStatus: ExifStatus = .pending,
        missingFromPhotos: Bool = false,
        cameraModel: String? = nil,
        lensModel: String? = nil,
        focalLengthMm: Double? = nil,
        focalLength35mm: Int? = nil,
        digitalZoomRatio: Double? = nil,
        exposureTime: Double? = nil,
        fNumber: Double? = nil,
        iso: Int? = nil,
        colorProfileName: String? = nil,
        cameraProfile: CameraProfile = .other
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
        self.exifStatusRaw = exifStatus.rawValue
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
        self.cameraProfileRaw = cameraProfile.rawValue
    }

    public var exifStatus: ExifStatus {
        get { ExifStatus(rawValue: exifStatusRaw) ?? .pending }
        set { exifStatusRaw = newValue.rawValue }
    }

    public var cameraProfile: CameraProfile {
        get { CameraProfile(rawValue: cameraProfileRaw) ?? .other }
        set { cameraProfileRaw = newValue.rawValue }
    }

    public var clLocation: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    public var orientedDimensions: (width: Int, height: Int) {
        (orientedPixelWidth, orientedPixelHeight)
    }
}

/// Reusable export preset for Web Archive Bundle and Print Pack targets.
@Model
public final class ExportPreset {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var targetRaw: String
    public var aspectRatioRaw: String
    public var longEdgePx: Int
    public var bleedMm: Double
    public var dpi: Int
    public var colorSpaceRaw: String
    public var formatRaw: String
    public var gpsPolicyRaw: String

    public init(
        id: UUID = UUID(),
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
        self.targetRaw = target.rawValue
        self.aspectRatioRaw = aspectRatio.rawValue
        self.longEdgePx = longEdgePx
        self.bleedMm = bleedMm
        self.dpi = dpi
        self.colorSpaceRaw = colorSpace.rawValue
        self.formatRaw = format.rawValue
        self.gpsPolicyRaw = gpsPolicy.rawValue
    }

    public var target: ExportTarget {
        get { ExportTarget(rawValue: targetRaw) ?? .web }
        set { targetRaw = newValue.rawValue }
    }

    public var aspectRatio: AspectRatio {
        get { AspectRatio(rawValue: aspectRatioRaw) ?? .fourByFive }
        set { aspectRatioRaw = newValue.rawValue }
    }

    public var colorSpace: ExportColorSpace {
        get { ExportColorSpace(rawValue: colorSpaceRaw) ?? .srgb }
        set { colorSpaceRaw = newValue.rawValue }
    }

    public var format: ExportImageFormat {
        get { ExportImageFormat(rawValue: formatRaw) ?? .jpeg }
        set { formatRaw = newValue.rawValue }
    }

    public var gpsPolicy: GPSPolicy {
        get { GPSPolicy(rawValue: gpsPolicyRaw) ?? .coarsen150m }
        set { gpsPolicyRaw = newValue.rawValue }
    }
}

/// Factory for creating the persistent or in-memory SwiftData ModelContainer.
public enum DryModelContainer {
    public static func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Dry", isDirectory: true)
    }

    public static func defaultStoreURL() -> URL {
        appSupportDirectory().appendingPathComponent("dry.store")
    }

    @MainActor
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([Specimen.self, Capture.self, ExportPreset.self])
        let configuration: ModelConfiguration

        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let folder = appSupportDirectory()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: defaultStoreURL())
        }

        let container = try ModelContainer(for: schema, configurations: [configuration])
        try seedDefaultPresetsIfEmpty(in: container.mainContext)
        return container
    }

    @MainActor
    public static func seedDefaultPresetsIfEmpty(in context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<ExportPreset>())
        guard existing.isEmpty else { return }

        let webDefault = ExportPreset(
            name: "Web Archive Default",
            target: .web,
            aspectRatio: .fourByFive,
            longEdgePx: 1600,
            bleedMm: 0.0,
            dpi: 72,
            colorSpace: .srgb,
            format: .jpeg,
            gpsPolicy: .coarsen150m
        )

        let printDefault = ExportPreset(
            name: "A5 Zine 3mm Bleed",
            target: .print,
            aspectRatio: .fourByFive,
            longEdgePx: 0,
            bleedMm: 3.0,
            dpi: 300,
            colorSpace: .displayP3,
            format: .tiff,
            gpsPolicy: .omit
        )

        context.insert(webDefault)
        context.insert(printDefault)
        try context.save()
    }
}
