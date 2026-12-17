import Foundation

/// Provenance of a published taxonomy tag (hand-labeled vs model-inferred).
public enum BundleLabelSource: String, Codable, Equatable, Sendable {
    case human
    case model
}

/// Nearest hand-labeled exemplar neighbor recorded in root ML summary.
public struct BundleMLNeighbor: Codable, Equatable, Sendable {
    public let specimenId: UUID
    public let similarity: Double
    public let bagOrigin: String

    public init(specimenId: UUID, similarity: Double, bagOrigin: String) {
        self.specimenId = specimenId
        self.similarity = similarity
        self.bagOrigin = bagOrigin
    }
}

/// Global on-device model evaluation and showcase telemetry in specimens.json.
public struct BundleMLSummary: Codable, Equatable, Sendable {
    public let modelName: String
    public let scannedCount: Int
    public let handLabeledBagOriginCount: Int
    public let modelClassifiedBagOriginCount: Int
    public let modelClassifiedBagColorCount: Int
    public let modelClassifiedBikeBrandCount: Int
    public let distinctBagBrandsTrained: Int
    public let leaveOneOutEvaluatedCount: Int
    public let leaveOneOutCorrectCount: Int
    public let leaveOneOutAccuracy: Double?
    public let exemplarSpecimenId: UUID?
    public let exemplarNeighbors: [BundleMLNeighbor]

    public init(
        modelName: String,
        scannedCount: Int,
        handLabeledBagOriginCount: Int,
        modelClassifiedBagOriginCount: Int,
        modelClassifiedBagColorCount: Int,
        modelClassifiedBikeBrandCount: Int,
        distinctBagBrandsTrained: Int,
        leaveOneOutEvaluatedCount: Int,
        leaveOneOutCorrectCount: Int,
        leaveOneOutAccuracy: Double?,
        exemplarSpecimenId: UUID?,
        exemplarNeighbors: [BundleMLNeighbor]
    ) {
        self.modelName = modelName
        self.scannedCount = scannedCount
        self.handLabeledBagOriginCount = handLabeledBagOriginCount
        self.modelClassifiedBagOriginCount = modelClassifiedBagOriginCount
        self.modelClassifiedBagColorCount = modelClassifiedBagColorCount
        self.modelClassifiedBikeBrandCount = modelClassifiedBikeBrandCount
        self.distinctBagBrandsTrained = distinctBagBrandsTrained
        self.leaveOneOutEvaluatedCount = leaveOneOutEvaluatedCount
        self.leaveOneOutCorrectCount = leaveOneOutCorrectCount
        self.leaveOneOutAccuracy = leaveOneOutAccuracy
        self.exemplarSpecimenId = exemplarSpecimenId
        self.exemplarNeighbors = exemplarNeighbors
    }

    private enum CodingKeys: String, CodingKey {
        case modelName
        case scannedCount
        case handLabeledBagOriginCount
        case modelClassifiedBagOriginCount
        case modelClassifiedBagColorCount
        case modelClassifiedBikeBrandCount
        case distinctBagBrandsTrained
        case leaveOneOutEvaluatedCount
        case leaveOneOutCorrectCount
        case leaveOneOutAccuracy
        case exemplarSpecimenId
        case exemplarNeighbors
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(modelName, forKey: .modelName)
        try container.encode(scannedCount, forKey: .scannedCount)
        try container.encode(handLabeledBagOriginCount, forKey: .handLabeledBagOriginCount)
        try container.encode(modelClassifiedBagOriginCount, forKey: .modelClassifiedBagOriginCount)
        try container.encode(modelClassifiedBagColorCount, forKey: .modelClassifiedBagColorCount)
        try container.encode(modelClassifiedBikeBrandCount, forKey: .modelClassifiedBikeBrandCount)
        try container.encode(distinctBagBrandsTrained, forKey: .distinctBagBrandsTrained)
        try container.encode(leaveOneOutEvaluatedCount, forKey: .leaveOneOutEvaluatedCount)
        try container.encode(leaveOneOutCorrectCount, forKey: .leaveOneOutCorrectCount)
        try container.encode(leaveOneOutAccuracy, forKey: .leaveOneOutAccuracy)
        try container.encode(exemplarSpecimenId, forKey: .exemplarSpecimenId)
        try container.encode(exemplarNeighbors, forKey: .exemplarNeighbors)
    }
}

/// Per-specimen ML provenance, dominant bag color swatch, 2D cluster coordinates, and OCR hits.
public struct BundleSpecimenML: Codable, Equatable, Sendable {
    public let bagOriginSource: BundleLabelSource?
    public let bagOriginConfidence: Double?
    public let bagColorSource: BundleLabelSource?
    public let bikeBrandSource: BundleLabelSource?
    public let saddleFacingSource: BundleLabelSource?
    public let dominantColorHex: String?
    public let embeddingX: Double?
    public let embeddingY: Double?
    public let subjectFrameCoverage: Double?
    public let ocrTokens: [String]
    /// False keeps the plate out of grids (adr/0017). Absent means allowed.
    public let gridReady: Bool?

    public init(
        bagOriginSource: BundleLabelSource?,
        bagOriginConfidence: Double?,
        bagColorSource: BundleLabelSource?,
        bikeBrandSource: BundleLabelSource?,
        saddleFacingSource: BundleLabelSource? = nil,
        dominantColorHex: String?,
        embeddingX: Double?,
        embeddingY: Double?,
        subjectFrameCoverage: Double? = nil,
        ocrTokens: [String],
        gridReady: Bool? = nil
    ) {
        self.bagOriginSource = bagOriginSource
        self.bagOriginConfidence = bagOriginConfidence
        self.bagColorSource = bagColorSource
        self.bikeBrandSource = bikeBrandSource
        self.saddleFacingSource = saddleFacingSource
        self.dominantColorHex = dominantColorHex
        self.embeddingX = embeddingX
        self.embeddingY = embeddingY
        self.subjectFrameCoverage = subjectFrameCoverage
        self.ocrTokens = ocrTokens
        self.gridReady = gridReady
    }

    private enum CodingKeys: String, CodingKey {
        case bagOriginSource
        case bagOriginConfidence
        case bagColorSource
        case bikeBrandSource
        case saddleFacingSource
        case dominantColorHex
        case embeddingX
        case embeddingY
        case subjectFrameCoverage
        case ocrTokens
        case gridReady
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bagOriginSource, forKey: .bagOriginSource)
        try container.encode(bagOriginConfidence, forKey: .bagOriginConfidence)
        try container.encode(bagColorSource, forKey: .bagColorSource)
        try container.encode(bikeBrandSource, forKey: .bikeBrandSource)
        try container.encodeIfPresent(saddleFacingSource, forKey: .saddleFacingSource)
        try container.encode(dominantColorHex, forKey: .dominantColorHex)
        try container.encode(embeddingX, forKey: .embeddingX)
        try container.encode(embeddingY, forKey: .embeddingY)
        try container.encodeIfPresent(subjectFrameCoverage, forKey: .subjectFrameCoverage)
        try container.encode(ocrTokens, forKey: .ocrTokens)
        try container.encodeIfPresent(gridReady, forKey: .gridReady)
    }
}

/// Root manifest conforming strictly to spec/bundle.schema.json (schemaVersion 1).
public struct WebBundleDocument: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let exportedAt: Date
    public let taxonomyVersion: Int
    public let gpsPolicy: GPSPolicy
    public let specimens: [BundleSpecimen]
    public let mlSummary: BundleMLSummary?

    public init(
        schemaVersion: Int = 1,
        exportedAt: Date,
        taxonomyVersion: Int,
        gpsPolicy: GPSPolicy,
        specimens: [BundleSpecimen],
        mlSummary: BundleMLSummary? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.taxonomyVersion = taxonomyVersion
        self.gpsPolicy = gpsPolicy
        self.specimens = specimens
        self.mlSummary = mlSummary
    }
}

/// Exported Specimen object conforming to spec/bundle.schema.json#/$defs/specimen.
public struct BundleSpecimen: Codable, Equatable, Sendable {
    public let id: UUID
    public let slug: String
    public let capturedAt: Date
    public let curatedAt: Date
    public let location: BundleLocation
    public let taxonomy: BundleTaxonomy
    public let camera: BundleCamera
    public let framing: BundleFraming
    public let images: BundleImages
    public let captureCount: Int
    public let notes: String?
    public let ml: BundleSpecimenML?

    public init(
        id: UUID,
        slug: String,
        capturedAt: Date,
        curatedAt: Date,
        location: BundleLocation,
        taxonomy: BundleTaxonomy,
        camera: BundleCamera,
        framing: BundleFraming,
        images: BundleImages,
        captureCount: Int,
        notes: String?,
        ml: BundleSpecimenML? = nil
    ) {
        self.id = id
        self.slug = slug
        self.capturedAt = capturedAt
        self.curatedAt = curatedAt
        self.location = location
        self.taxonomy = taxonomy
        self.camera = camera
        self.framing = framing
        self.images = images
        self.captureCount = captureCount
        self.notes = notes
        self.ml = ml
    }
}

/// Location sub-object with explicit JSON null emission for required nullable fields.
public struct BundleLocation: Codable, Equatable, Sendable {
    public let buurtCode: String?
    public let buurtName: String?
    public let wijkName: String?
    public let stadsdeelName: String?
    public let outsideAmsterdam: Bool
    public let latitude: Double?
    public let longitude: Double?

    public init(
        buurtCode: String?,
        buurtName: String?,
        wijkName: String?,
        stadsdeelName: String?,
        outsideAmsterdam: Bool,
        latitude: Double?,
        longitude: Double?
    ) {
        self.buurtCode = buurtCode
        self.buurtName = buurtName
        self.wijkName = wijkName
        self.stadsdeelName = stadsdeelName
        self.outsideAmsterdam = outsideAmsterdam
        self.latitude = latitude
        self.longitude = longitude
    }

    private enum CodingKeys: String, CodingKey {
        case buurtCode, buurtName, wijkName, stadsdeelName, outsideAmsterdam, latitude, longitude
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(buurtCode, forKey: .buurtCode)
        try container.encode(buurtName, forKey: .buurtName)
        try container.encode(wijkName, forKey: .wijkName)
        try container.encode(stadsdeelName, forKey: .stadsdeelName)
        try container.encode(outsideAmsterdam, forKey: .outsideAmsterdam)
        try container.encodeIfPresent(latitude, forKey: .latitude)
        try container.encodeIfPresent(longitude, forKey: .longitude)
    }
}

/// Taxonomy sub-object emitting explicit JSON null for unset required keys.
public struct BundleTaxonomy: Codable, Equatable, Sendable {
    public let bikeBrand: String?
    public let bagOrigin: String?
    public let bagType: String?
    public let bagColor: String?
    public let integrity: String?
    public let bikeState: String?
    public let saddleFacing: String?

    public init(
        bikeBrand: String?,
        bagOrigin: String?,
        bagType: String?,
        bagColor: String?,
        integrity: String?,
        bikeState: String? = nil,
        saddleFacing: String? = nil
    ) {
        self.bikeBrand = bikeBrand
        self.bagOrigin = bagOrigin
        self.bagType = bagType
        self.bagColor = bagColor
        self.integrity = integrity
        self.bikeState = bikeState
        self.saddleFacing = saddleFacing
    }

    private enum CodingKeys: String, CodingKey {
        case bikeBrand, bagOrigin, bagType, bagColor, integrity, bikeState, saddleFacing
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bikeBrand, forKey: .bikeBrand)
        try container.encode(bagOrigin, forKey: .bagOrigin)
        try container.encode(bagType, forKey: .bagType)
        try container.encode(bagColor, forKey: .bagColor)
        try container.encode(integrity, forKey: .integrity)
        try container.encodeIfPresent(bikeState, forKey: .bikeState)
        try container.encodeIfPresent(saddleFacing, forKey: .saddleFacing)
    }
}

/// Camera sub-object emitting explicit JSON null for optional metadata in required keys.
public struct BundleCamera: Codable, Equatable, Sendable {
    public let profile: CameraProfile
    public let cameraModel: String?
    public let lensModel: String?
    public let focalLength35mm: Int?
    public let digitalZoomRatio: Double?

    public init(
        profile: CameraProfile,
        cameraModel: String?,
        lensModel: String?,
        focalLength35mm: Int?,
        digitalZoomRatio: Double?
    ) {
        self.profile = profile
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.focalLength35mm = focalLength35mm
        self.digitalZoomRatio = digitalZoomRatio
    }

    private enum CodingKeys: String, CodingKey {
        case profile, cameraModel, lensModel, focalLength35mm, digitalZoomRatio
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profile, forKey: .profile)
        try container.encode(cameraModel, forKey: .cameraModel)
        try container.encode(lensModel, forKey: .lensModel)
        try container.encode(focalLength35mm, forKey: .focalLength35mm)
        try container.encode(digitalZoomRatio, forKey: .digitalZoomRatio)
    }
}

/// Exported Framing summary per Specimen.
public struct BundleFraming: Codable, Equatable, Sendable {
    public let aspectRatio: AspectRatio
    public let rotationDegrees: Double
    public let effectiveLongEdgePx: Int
    public let belowResolutionFloor: Bool

    public init(
        aspectRatio: AspectRatio,
        rotationDegrees: Double,
        effectiveLongEdgePx: Int,
        belowResolutionFloor: Bool
    ) {
        self.aspectRatio = aspectRatio
        self.rotationDegrees = rotationDegrees
        self.effectiveLongEdgePx = effectiveLongEdgePx
        self.belowResolutionFloor = belowResolutionFloor
    }
}

/// Relative image variant paths and master dimensions inside the exported Bundle.
public struct BundleImages: Codable, Equatable, Sendable {
    public let master: String
    public let w1600: String
    public let w800: String
    public let width: Int
    public let height: Int

    public init(
        master: String,
        w1600: String,
        w800: String,
        width: Int,
        height: Int
    ) {
        self.master = master
        self.w1600 = w1600
        self.w800 = w800
        self.width = width
        self.height = height
    }
}

/// Encodes and decodes specimens.json with ISO-8601 dates and sorted keys.
public enum WebBundleCodec {
    public static func encode(_ document: WebBundleDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document)
    }

    public static func decode(_ data: Data) throws -> WebBundleDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WebBundleDocument.self, from: data)
    }
}
