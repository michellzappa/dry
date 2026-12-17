import CoreGraphics
import DryCore
import Foundation

/// Resolved tag values and provenance (human vs on-device ML) matching WebPlateBuilder output.
public struct EffectiveSpecimenTags: Sendable, Equatable {
    public let bagOrigin: String?
    public let bagOriginSource: BundleLabelSource?
    public let bagOriginConfidence: Double?
    public let handLabeledBagOrigin: Bool
    public let bagColor: String?
    public let bagColorSource: BundleLabelSource?
    public let bagColorConfidence: Double?
    public let dominantColorHex: String?
    public let bikeBrand: String?
    public let bikeBrandSource: BundleLabelSource?
    public let bikeBrandConfidence: Double?
    public let saddleFacing: String?
    public let saddleFacingSource: BundleLabelSource?
    public let saddleFacingConfidence: Double?
    public let ocrTokens: [String]

    public var hasAnyModelTag: Bool {
        bagOriginSource == .model || bagColorSource == .model || bikeBrandSource == .model || saddleFacingSource == .model
    }

    public var hasAnyHumanTag: Bool {
        bagOriginSource == .human || bagColorSource == .human || bikeBrandSource == .human || saddleFacingSource == .human
    }

    public init(
        bagOrigin: String?,
        bagOriginSource: BundleLabelSource?,
        bagOriginConfidence: Double?,
        handLabeledBagOrigin: Bool,
        bagColor: String?,
        bagColorSource: BundleLabelSource?,
        bagColorConfidence: Double? = nil,
        dominantColorHex: String?,
        bikeBrand: String?,
        bikeBrandSource: BundleLabelSource?,
        bikeBrandConfidence: Double? = nil,
        saddleFacing: String? = nil,
        saddleFacingSource: BundleLabelSource? = nil,
        saddleFacingConfidence: Double? = nil,
        ocrTokens: [String]
    ) {
        self.bagOrigin = bagOrigin
        self.bagOriginSource = bagOriginSource
        self.bagOriginConfidence = bagOriginConfidence
        self.handLabeledBagOrigin = handLabeledBagOrigin
        self.bagColor = bagColor
        self.bagColorSource = bagColorSource
        self.bagColorConfidence = bagColorConfidence
        self.dominantColorHex = dominantColorHex
        self.bikeBrand = bikeBrand
        self.bikeBrandSource = bikeBrandSource
        self.bikeBrandConfidence = bikeBrandConfidence
        self.saddleFacing = saddleFacing
        self.saddleFacingSource = saddleFacingSource
        self.saddleFacingConfidence = saddleFacingConfidence
        self.ocrTokens = ocrTokens
    }
}

/// On-device ML predictions, color swatches, 2D embeddings, and evaluation passed to plate export.
public struct WebPlateMLContext: Sendable {
    public let modelName: String
    public let predictions: [UUID: BagMLPrediction]
    public let records: [UUID: BagMLFeatureRecord]
    public let colorPredictions: [UUID: BagMLColorPrediction]
    public let bikeBrandPredictions: [UUID: String]
    public let saddleFacingPredictions: [UUID: String]
    public let embeddings2D: [UUID: (x: Double, y: Double)]
    public let autoAcceptedBagOriginIDs: Set<UUID>
    public let evaluation: BagMLEvaluationSummary
    public let trainingRecords: [(label: String, record: BagMLFeatureRecord)]
    public let scannedCount: Int
    public let reviewedTags: [UUID: ReviewedTags]

    public init(
        modelName: String = "Apple Vision FeaturePrint + HSV + OCR",
        predictions: [UUID: BagMLPrediction],
        records: [UUID: BagMLFeatureRecord],
        colorPredictions: [UUID: BagMLColorPrediction],
        bikeBrandPredictions: [UUID: String],
        saddleFacingPredictions: [UUID: String] = [:],
        embeddings2D: [UUID: (x: Double, y: Double)],
        autoAcceptedBagOriginIDs: Set<UUID>,
        evaluation: BagMLEvaluationSummary,
        trainingRecords: [(label: String, record: BagMLFeatureRecord)],
        scannedCount: Int,
        reviewedTags: [UUID: ReviewedTags] = [:]
    ) {
        self.modelName = modelName
        self.predictions = predictions
        self.records = records
        self.colorPredictions = colorPredictions
        self.bikeBrandPredictions = bikeBrandPredictions
        self.saddleFacingPredictions = saddleFacingPredictions
        self.embeddings2D = embeddings2D
        self.autoAcceptedBagOriginIDs = autoAcceptedBagOriginIDs
        self.evaluation = evaluation
        self.trainingRecords = trainingRecords
        self.scannedCount = scannedCount
        self.reviewedTags = reviewedTags
    }
}

/// Immutable normalized snapshot of a Specimen ready for plate rendering and manifest assembly.
public struct WebPlateJob: Sendable {
    public let id: UUID
    public let slug: String
    public let capturedAt: Date
    public let curatedAt: Date
    public let heroLocalIdentifier: String
    public let imageFingerprint: String
    public let framing: FramingState
    public let digitalZoomRatio: Double?
    public let buurtCode: String?
    public let buurtName: String?
    public let wijkName: String?
    public let stadsdeelName: String?
    public let outsideAmsterdam: Bool
    public let coarsenedLocation: GPSCoarsener.Coordinates?
    public let bikeBrand: String?
    public let bagOrigin: String?
    public let bagType: String?
    public let bagColor: String?
    public let integrityRaw: String?
    public let bikeStateRaw: String?
    public let saddleFacingRaw: String?
    public let cameraProfile: CameraProfile
    public let cameraModel: String?
    public let lensModel: String?
    public let focalLength35mm: Int?
    public let captureCount: Int
    public let notes: String?
    public let belowResolutionFloor: Bool
    public let effectiveLongEdgePx: Int
    public let ml: BundleSpecimenML?
    public let handLabeledBagOrigin: Bool
}

/// Three sRGB JPEG variants generated for a single Web Specimen plate.
public struct RenderedWebVariants: Sendable {
    public let master: CropRenderResult
    public let w1600: CropRenderResult
    public let w800: CropRenderResult
}

/// Shared job builder, manifest mapper, and CoreGraphics plate renderer for LivePublishService and the Print Pack ML context.
public enum WebPlateBuilder {
    @MainActor
    public static func buildJobs(
        specimens: [Specimen],
        geoResolver: AmsterdamGeoResolver?,
        gpsPolicy: GPSPolicy,
        resolutionFloorPx: Int,
        includeAuto: Bool = true,
        mlContext: WebPlateMLContext? = nil
    ) -> (jobs: [WebPlateJob], skippedMissingCount: Int) {
        let publishable = specimens
            .filter { includeAuto ? ($0.status != .archived) : ($0.status == .curated) }
            .sorted { lhs, rhs in
                let ls = lhs.slug ?? "zzzz"
                let rs = rhs.slug ?? "zzzz"
                return ls == rs ? lhs.capturedAt < rhs.capturedAt : ls < rs
            }

        var existingSlugs = Set(specimens.compactMap(\.slug))
        var jobs: [WebPlateJob] = []
        var skippedMissing = 0

        for specimen in publishable {
            guard let hero = specimen.heroCapture, !hero.missingFromPhotos else {
                skippedMissing += 1
                continue
            }

            let slug: String
            if let currentSlug = specimen.slug, !currentSlug.isEmpty {
                slug = currentSlug
            } else {
                let allocated = SlugAllocator.nextSlug(existingSlugs: existingSlugs)
                existingSlugs.insert(allocated)
                specimen.slug = allocated
                slug = allocated
            }

            if specimen.curatedAt == nil {
                specimen.curatedAt = Date()
            }

            let centroid = geoResolver?.centroid(forBuurtCode: specimen.buurtCode)
            let coords = GPSCoarsener.apply(
                policy: gpsPolicy,
                latitude: specimen.anchorLatitude,
                longitude: specimen.anchorLongitude,
                buurtCentroid: centroid
            )

            let assessment = specimen.resolutionAssessment(floorPx: resolutionFloorPx)
            let effectiveLongEdge = assessment?.effectiveOpticalLongEdgePx
                ?? max(hero.orientedPixelWidth, hero.orientedPixelHeight)
            let belowFloor = assessment?.belowResolutionFloor ?? false

            let safeBuurtName = specimen.neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBuurtName = (safeBuurtName?.isEmpty == false) ? safeBuurtName : specimen.buurtName
            let sanitizedFocal = hero.focalLength35mm.flatMap { $0 >= 1 ? $0 : nil }
            let framing = specimen.framing

            let resolvedTax = resolveTaxonomyAndML(specimen: specimen, mlContext: mlContext)

            jobs.append(
                WebPlateJob(
                    id: specimen.id,
                    slug: slug,
                    capturedAt: specimen.capturedAt,
                    curatedAt: specimen.curatedAt ?? Date(),
                    heroLocalIdentifier: hero.localIdentifier,
                    imageFingerprint: LiveSyncEngine.imageFingerprint(
                        heroLocalIdentifier: hero.localIdentifier,
                        framing: framing
                    ),
                    framing: framing,
                    digitalZoomRatio: hero.digitalZoomRatio,
                    buurtCode: specimen.buurtCode,
                    buurtName: resolvedBuurtName,
                    wijkName: specimen.wijkName,
                    stadsdeelName: specimen.stadsdeelName,
                    outsideAmsterdam: specimen.geoStatus == .outsideAmsterdam,
                    coarsenedLocation: coords,
                    bikeBrand: resolvedTax.bikeBrand,
                    bagOrigin: resolvedTax.bagOrigin,
                    bagType: specimen.bagType,
                    bagColor: resolvedTax.bagColor,
                    integrityRaw: specimen.integrityRaw,
                    bikeStateRaw: specimen.bikeStateRaw,
                    saddleFacingRaw: resolvedTax.saddleFacing,
                    cameraProfile: hero.cameraProfile,
                    cameraModel: hero.cameraModel,
                    lensModel: hero.lensModel,
                    focalLength35mm: sanitizedFocal,
                    captureCount: max(specimen.captures.count, 1),
                    notes: specimen.notes,
                    belowResolutionFloor: belowFloor,
                    effectiveLongEdgePx: max(effectiveLongEdge, 1),
                    ml: resolvedTax.mlPayload,
                    handLabeledBagOrigin: resolvedTax.handLabeledBagOrigin
                )
            )
        }

        return (jobs, skippedMissing)
    }

    public static func makeBundleSpecimen(
        job: WebPlateJob,
        width: Int,
        height: Int
    ) -> BundleSpecimen {
        BundleSpecimen(
            id: job.id,
            slug: job.slug,
            capturedAt: job.capturedAt,
            curatedAt: job.curatedAt,
            location: BundleLocation(
                buurtCode: job.buurtCode,
                buurtName: job.buurtName,
                wijkName: job.wijkName,
                stadsdeelName: job.stadsdeelName,
                outsideAmsterdam: job.outsideAmsterdam,
                latitude: job.coarsenedLocation?.latitude,
                longitude: job.coarsenedLocation?.longitude
            ),
            taxonomy: BundleTaxonomy(
                bikeBrand: job.bikeBrand,
                bagOrigin: job.bagOrigin,
                bagType: job.bagType,
                bagColor: job.bagColor,
                integrity: job.integrityRaw,
                bikeState: job.bikeStateRaw,
                saddleFacing: job.saddleFacingRaw
            ),
            camera: BundleCamera(
                profile: job.cameraProfile,
                cameraModel: job.cameraModel,
                lensModel: job.lensModel,
                focalLength35mm: job.focalLength35mm,
                digitalZoomRatio: job.digitalZoomRatio
            ),
            framing: BundleFraming(
                aspectRatio: job.framing.aspectRatio,
                rotationDegrees: job.framing.rotationDegrees,
                effectiveLongEdgePx: job.effectiveLongEdgePx,
                belowResolutionFloor: job.belowResolutionFloor
            ),
            images: BundleImages(
                master: "images/\(job.slug)/master.jpg",
                w1600: "images/\(job.slug)/1600.jpg",
                w800: "images/\(job.slug)/800.jpg",
                width: max(width, 1),
                height: max(height, 1)
            ),
            captureCount: job.captureCount,
            notes: job.notes,
            ml: job.ml
        )
    }

    public static func buildMLSummary(
        jobs: [WebPlateJob],
        mlContext: WebPlateMLContext
    ) -> BundleMLSummary {
        let handLabeledCount = jobs.filter(\.handLabeledBagOrigin).count
        let modelBagOriginCount = jobs.filter { $0.ml?.bagOriginSource == .model }.count
        let modelBagColorCount = jobs.filter { $0.ml?.bagColorSource == .model }.count
        let modelBikeBrandCount = jobs.filter { $0.ml?.bikeBrandSource == .model }.count

        let publishedIDs = Set(jobs.map(\.id))
        let publishedTraining = mlContext.trainingRecords.filter { publishedIDs.contains($0.record.specimenID) }

        let exemplar = pickShowcaseExemplar(
            jobs: jobs,
            records: mlContext.records,
            publishedTraining: publishedTraining
        )

        var neighbors: [BundleMLNeighbor] = []
        if let exemplar,
           let record = mlContext.records[exemplar.id] {
            let matches = BagMLClassifier.nearestTrainingNeighbors(
                target: record,
                trainingSet: publishedTraining,
                limit: 3,
                excludeSpecimenID: exemplar.id
            )
            neighbors = matches.map {
                BundleMLNeighbor(
                    specimenId: $0.specimenID,
                    similarity: $0.similarity,
                    bagOrigin: $0.label
                )
            }
        }

        return BundleMLSummary(
            modelName: mlContext.modelName,
            scannedCount: mlContext.scannedCount,
            handLabeledBagOriginCount: handLabeledCount,
            modelClassifiedBagOriginCount: modelBagOriginCount,
            modelClassifiedBagColorCount: modelBagColorCount,
            modelClassifiedBikeBrandCount: modelBikeBrandCount,
            distinctBagBrandsTrained: mlContext.evaluation.distinctBrands,
            leaveOneOutEvaluatedCount: mlContext.evaluation.leaveOneOutEvaluatedCount,
            leaveOneOutCorrectCount: mlContext.evaluation.leaveOneOutCorrectCount,
            leaveOneOutAccuracy: mlContext.evaluation.leaveOneOutAccuracy,
            exemplarSpecimenId: exemplar?.id,
            exemplarNeighbors: neighbors
        )
    }

    private static func pickShowcaseExemplar(
        jobs: [WebPlateJob],
        records: [UUID: BagMLFeatureRecord],
        publishedTraining: [(label: String, record: BagMLFeatureRecord)]
    ) -> WebPlateJob? {
        let withRecord = jobs.filter { records[$0.id] != nil }
        let hasTraining = !publishedTraining.isEmpty

        if hasTraining {
            if let ocrModelMatch = withRecord.first(where: {
                $0.ml?.bagOriginSource == .model &&
                !($0.ml?.ocrTokens.isEmpty ?? true) &&
                !BagMLClassifier.nearestTrainingNeighbors(
                    target: records[$0.id]!,
                    trainingSet: publishedTraining,
                    limit: 1,
                    excludeSpecimenID: $0.id
                ).isEmpty
            }) {
                return ocrModelMatch
            }
        }

        let sortedModelMatches = withRecord
            .filter { $0.ml?.bagOriginSource == .model }
            .sorted { ($0.ml?.bagOriginConfidence ?? 0) > ($1.ml?.bagOriginConfidence ?? 0) }
        if let bestModel = sortedModelMatches.first {
            return bestModel
        }

        if let labeled = withRecord.first(where: { $0.bagOrigin != nil }) {
            return labeled
        }
        return withRecord.first ?? jobs.first
    }

    /// A visual origin guess publishes at this confidence with this lead over the runner-up.
    /// Leave-one-out on 87 hand labels (2026-12-09): 0.65 kept 95% precision and covered
    /// 40 of 87 bikes, where 0.72 covered 20. Re-check before you lower it again.
    public static let originPublishConfidence = 0.65
    public static let originPublishLead = 0.15

    @MainActor
    public static func resolveEffectiveTags(
        specimen: Specimen,
        prediction: BagMLPrediction?,
        colorPrediction: BagMLColorPrediction?,
        bikeBrandPrediction: String?,
        bikeBrandConfidence: Double? = nil,
        saddleFacingPrediction: String? = nil,
        saddleFacingConfidence: Double? = nil,
        ocrTokens: [String],
        isAutoAcceptedOrigin: Bool,
        reviewed: ReviewedTags? = nil
    ) -> EffectiveSpecimenTags {
        func hand(_ value: String?, _ field: String) -> String? {
            reviewed?.replacesHand(field) == true ? nil : nonEmpty(value)
        }
        let rawOrigin = hand(specimen.bagOrigin, "bagOrigin")
        let rawColor = hand(specimen.bagColor, "bagColor")
        let rawBrand = hand(specimen.bikeBrand, "bikeBrand")
        let rawFacing = hand(specimen.saddleFacingRaw, "saddleFacing")
        /// A reviewed tag as a published value; `none` publishes nothing.
        func shown(_ value: String) -> String? { value == ReviewedTags.none ? nil : value }

        let effectiveOrigin: String?
        let originSource: BundleLabelSource?
        let originConfidence: Double?
        let handLabeledOrigin: Bool

        if let reviewedOrigin = reviewed?.bagOrigin, rawOrigin == nil || isAutoAcceptedOrigin {
            effectiveOrigin = shown(reviewedOrigin)
            originSource = effectiveOrigin == nil ? nil : .model
            originConfidence = nil
            handLabeledOrigin = false
        } else if let rawOrigin {
            effectiveOrigin = rawOrigin
            if isAutoAcceptedOrigin {
                originSource = .model
                originConfidence = prediction?.topCandidates.first?.confidence
                handLabeledOrigin = false
            } else {
                originSource = .human
                originConfidence = nil
                handLabeledOrigin = true
            }
        } else if let top = prediction?.topCandidates.first {
            let runnerUp = prediction?.topCandidates.dropFirst().first?.confidence ?? 0.0
            let clearVisualLead = top.confidence >= originPublishConfidence && (top.confidence - runnerUp) >= originPublishLead
            if top.source == .ocr || top.source == .combined || clearVisualLead {
                effectiveOrigin = top.label
                originSource = .model
                originConfidence = top.confidence
            } else {
                effectiveOrigin = nil
                originSource = nil
                originConfidence = nil
            }
            handLabeledOrigin = false
        } else {
            effectiveOrigin = nil
            originSource = nil
            originConfidence = nil
            handLabeledOrigin = false
        }

        let effectiveColor: String?
        let colorSource: BundleLabelSource?
        if let rawColor {
            effectiveColor = rawColor
            colorSource = .human
        } else if let reviewedColor = reviewed?.bagColor {
            effectiveColor = shown(reviewedColor)
            colorSource = effectiveColor == nil ? nil : .model
        } else if let colorPrediction {
            effectiveColor = colorPrediction.colorID
            colorSource = .model
        } else {
            effectiveColor = nil
            colorSource = nil
        }

        let effectiveBrand: String?
        let brandSource: BundleLabelSource?
        if let rawBrand {
            effectiveBrand = rawBrand
            brandSource = .human
        } else if let reviewedBrand = reviewed?.bikeBrand {
            effectiveBrand = shown(reviewedBrand)
            brandSource = effectiveBrand == nil ? nil : .model
        } else if let bikeBrandPrediction = nonEmpty(bikeBrandPrediction) {
            effectiveBrand = bikeBrandPrediction
            brandSource = .model
        } else {
            effectiveBrand = nil
            brandSource = nil
        }

        let effectiveFacing: String?
        let facingSource: BundleLabelSource?
        if let rawFacing {
            effectiveFacing = rawFacing
            facingSource = .human
        } else if let reviewedFacing = reviewed?.saddleFacing {
            effectiveFacing = shown(reviewedFacing)
            facingSource = effectiveFacing == nil ? nil : .model
        } else if let saddleFacingPrediction = nonEmpty(saddleFacingPrediction) {
            effectiveFacing = saddleFacingPrediction
            facingSource = .model
        } else {
            effectiveFacing = nil
            facingSource = nil
        }

        return EffectiveSpecimenTags(
            bagOrigin: effectiveOrigin,
            bagOriginSource: originSource,
            bagOriginConfidence: originConfidence,
            handLabeledBagOrigin: handLabeledOrigin,
            bagColor: effectiveColor,
            bagColorSource: colorSource,
            bagColorConfidence: colorSource == .model && reviewed?.bagColor == nil ? colorPrediction?.confidence : nil,
            dominantColorHex: colorPrediction?.hexColor,
            bikeBrand: effectiveBrand,
            bikeBrandSource: brandSource,
            bikeBrandConfidence: brandSource == .model && reviewed?.bikeBrand == nil ? bikeBrandConfidence : nil,
            saddleFacing: effectiveFacing,
            saddleFacingSource: facingSource,
            saddleFacingConfidence: facingSource == .model && reviewed?.saddleFacing == nil ? saddleFacingConfidence : nil,
            ocrTokens: ocrTokens
        )
    }

    @MainActor
    private static func resolveTaxonomyAndML(
        specimen: Specimen,
        mlContext: WebPlateMLContext?
    ) -> (
        bagOrigin: String?,
        bagColor: String?,
        bikeBrand: String?,
        saddleFacing: String?,
        mlPayload: BundleSpecimenML?,
        handLabeledBagOrigin: Bool
    ) {
        guard let mlContext else {
            let plain = resolveEffectiveTags(
                specimen: specimen,
                prediction: nil,
                colorPrediction: nil,
                bikeBrandPrediction: nil,
                saddleFacingPrediction: nil,
                ocrTokens: [],
                isAutoAcceptedOrigin: false
            )
            return (plain.bagOrigin, plain.bagColor, plain.bikeBrand, plain.saddleFacing, nil, plain.handLabeledBagOrigin)
        }

        let record = mlContext.records[specimen.id]
        let reviewed = mlContext.reviewedTags[specimen.id]
        let effective = resolveEffectiveTags(
            specimen: specimen,
            prediction: mlContext.predictions[specimen.id],
            colorPrediction: mlContext.colorPredictions[specimen.id],
            bikeBrandPrediction: mlContext.bikeBrandPredictions[specimen.id],
            saddleFacingPrediction: mlContext.saddleFacingPredictions[specimen.id],
            ocrTokens: record?.ocrTokens ?? [],
            isAutoAcceptedOrigin: mlContext.autoAcceptedBagOriginIDs.contains(specimen.id),
            reviewed: reviewed
        )
        let scale = bagScale(specimen: specimen, reviewed: reviewed)
        let gridReady = isGridReady(specimen: specimen, reviewed: reviewed)

        let hasAnyML = record != nil
            || effective.bagOriginSource != nil
            || effective.bagColorSource != nil
            || effective.bikeBrandSource != nil
            || effective.saddleFacingSource != nil
        let mlPayload: BundleSpecimenML? = hasAnyML ? BundleSpecimenML(
            bagOriginSource: effective.bagOriginSource,
            bagOriginConfidence: effective.bagOriginConfidence,
            bagColorSource: effective.bagColorSource,
            bikeBrandSource: effective.bikeBrandSource,
            saddleFacingSource: effective.saddleFacingSource,
            dominantColorHex: effective.dominantColorHex,
            embeddingX: mlContext.embeddings2D[specimen.id]?.x,
            embeddingY: mlContext.embeddings2D[specimen.id]?.y,
            subjectFrameCoverage: scale,
            ocrTokens: effective.ocrTokens,
            gridReady: gridReady
        ) : nil

        return (effective.bagOrigin, effective.bagColor, effective.bikeBrand, effective.saddleFacing, mlPayload, effective.handLabeledBagOrigin)
    }

    /// The share of the plate the bag fills, from the reviewed bag box (adr/0017).
    /// Without a box the plate publishes no scale: the old saliency box measured the scene, not the bag.
    @MainActor
    static func bagScale(specimen: Specimen, reviewed: ReviewedTags?) -> Double? {
        guard let hero = specimen.heroCapture,
              let bag = reviewed?.bagBox(forHero: hero.localIdentifier) else { return nil }
        return BagFraming.coverage(
            of: bag,
            in: specimen.framing.crop,
            imageWidth: Double(max(hero.orientedPixelWidth, 1)),
            imageHeight: Double(max(hero.orientedPixelHeight, 1))
        )
    }

    /// A plate joins grids only when the tags that pick its grid come from mz or the review,
    /// and the bag sits on the saddle. An on-device guess alone waits for the next review.
    @MainActor
    static func isGridReady(specimen: Specimen, reviewed: ReviewedTags?) -> Bool {
        if reviewed?.bagOnSaddle == false { return false }
        func trusted(_ hand: String?, _ review: String?, _ field: String) -> Bool {
            let handSet = nonEmpty(hand) != nil && reviewed?.replacesHand(field) != true
            return handSet || review != nil
        }
        let facing = trusted(specimen.saddleFacingRaw, reviewed?.saddleFacing, "saddleFacing")
        let brand = trusted(specimen.bikeBrand, reviewed?.bikeBrand, "bikeBrand")
        let bag = trusted(specimen.bagOrigin, reviewed?.bagOrigin, "bagOrigin")
            || trusted(specimen.bagColor, reviewed?.bagColor, "bagColor")
        return facing && brand && bag
    }

    private static func nonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public nonisolated static func renderVariants(
        image: CGImage,
        framing: FramingState
    ) async throws -> RenderedWebVariants {
        try await Task.detached(priority: .userInitiated) {
            let master = try CropRenderer.render(
                sourceImage: image,
                request: CropRenderRequest(
                    framing: framing,
                    maxLongEdgePx: 0,
                    colorSpace: .srgb,
                    format: .jpeg,
                    jpegQuality: 0.92,
                    dpi: 72
                )
            )
            let w1600 = try CropRenderer.render(
                sourceImage: image,
                request: CropRenderRequest(
                    framing: framing,
                    maxLongEdgePx: 1600,
                    colorSpace: .srgb,
                    format: .jpeg,
                    jpegQuality: 0.86,
                    dpi: 72
                )
            )
            let w800 = try CropRenderer.render(
                sourceImage: image,
                request: CropRenderRequest(
                    framing: framing,
                    maxLongEdgePx: 800,
                    colorSpace: .srgb,
                    format: .jpeg,
                    jpegQuality: 0.84,
                    dpi: 72
                )
            )
            return RenderedWebVariants(master: master, w1600: w1600, w800: w800)
        }.value
    }
}
