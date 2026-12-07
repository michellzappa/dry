import CoreGraphics
import DryCore
import Foundation

/// Exports curated Specimens to a self-contained Web Archive Bundle matching spec/bundle.schema.json.
@MainActor
public final class WebBundleExporter {
    public struct ExportProgress: Sendable {
        public let completed: Int
        public let total: Int
        public let currentSlug: String

        public init(completed: Int, total: Int, currentSlug: String) {
            self.completed = completed
            self.total = total
            self.currentSlug = currentSlug
        }
    }

    public struct WebExportResult: Sendable {
        public let outputDirectory: URL
        public let manifestURL: URL
        public let exportedCount: Int
        public let skippedMissingCount: Int
        public let belowFloorCount: Int

        public init(
            outputDirectory: URL,
            manifestURL: URL,
            exportedCount: Int,
            skippedMissingCount: Int,
            belowFloorCount: Int
        ) {
            self.outputDirectory = outputDirectory
            self.manifestURL = manifestURL
            self.exportedCount = exportedCount
            self.skippedMissingCount = skippedMissingCount
            self.belowFloorCount = belowFloorCount
        }
    }

    private struct ExportJob: Sendable {
        let id: UUID
        let slug: String
        let capturedAt: Date
        let curatedAt: Date
        let heroLocalIdentifier: String
        let framing: FramingState
        let orientedWidth: Int
        let orientedHeight: Int
        let digitalZoomRatio: Double?
        let buurtCode: String?
        let buurtName: String?
        let wijkName: String?
        let stadsdeelName: String?
        let outsideAmsterdam: Bool
        let coarsenedLocation: GPSCoarsener.Coordinates?
        let bikeBrand: String?
        let bagOrigin: String?
        let bagType: String?
        let bagColor: String?
        let integrityRaw: String?
        let cameraProfile: CameraProfile
        let cameraModel: String?
        let lensModel: String?
        let focalLength35mm: Int?
        let captureCount: Int
        let notes: String?
        let belowResolutionFloor: Bool
        let effectiveLongEdgePx: Int
    }

    public init() {}

    public func export(
        specimens: [Specimen],
        taxonomy: TaxonomyCatalog,
        geoResolver: AmsterdamGeoResolver?,
        imageLoader: PhotoImageLoader,
        destinationDirectory: URL,
        gpsPolicy: GPSPolicy,
        resolutionFloorPx: Int,
        allowNetworkDownload: Bool,
        onProgress: @MainActor (ExportProgress) -> Void
    ) async throws -> WebExportResult {
        let curated = specimens
            .filter { $0.status == .curated }
            .sorted { lhs, rhs in
                let ls = lhs.slug ?? "zzzz"
                let rs = rhs.slug ?? "zzzz"
                return ls == rs ? lhs.capturedAt < rhs.capturedAt : ls < rs
            }

        var existingSlugs = Set(specimens.compactMap(\.slug))
        var jobs: [ExportJob] = []
        var skippedMissing = 0

        for specimen in curated {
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
            let effectiveLongEdge = assessment?.effectiveOpticalLongEdgePx ?? max(hero.orientedPixelWidth, hero.orientedPixelHeight)
            let belowFloor = assessment?.belowResolutionFloor ?? false

            let safeBuurtName = specimen.neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBuurtName = (safeBuurtName?.isEmpty == false) ? safeBuurtName : specimen.buurtName
            let sanitizedFocal = hero.focalLength35mm.flatMap { $0 >= 1 ? $0 : nil }

            jobs.append(
                ExportJob(
                    id: specimen.id,
                    slug: slug,
                    capturedAt: specimen.capturedAt,
                    curatedAt: specimen.curatedAt ?? Date(),
                    heroLocalIdentifier: hero.localIdentifier,
                    framing: specimen.framing,
                    orientedWidth: hero.orientedPixelWidth,
                    orientedHeight: hero.orientedPixelHeight,
                    digitalZoomRatio: hero.digitalZoomRatio,
                    buurtCode: specimen.buurtCode,
                    buurtName: resolvedBuurtName,
                    wijkName: specimen.wijkName,
                    stadsdeelName: specimen.stadsdeelName,
                    outsideAmsterdam: specimen.geoStatus == .outsideAmsterdam,
                    coarsenedLocation: coords,
                    bikeBrand: specimen.bikeBrand,
                    bagOrigin: specimen.bagOrigin,
                    bagType: specimen.bagType,
                    bagColor: specimen.bagColor,
                    integrityRaw: specimen.integrityRaw,
                    cameraProfile: hero.cameraProfile,
                    cameraModel: hero.cameraModel,
                    lensModel: hero.lensModel,
                    focalLength35mm: sanitizedFocal,
                    captureCount: max(specimen.captures.count, 1),
                    notes: specimen.notes,
                    belowResolutionFloor: belowFloor,
                    effectiveLongEdgePx: max(effectiveLongEdge, 1)
                )
            )
        }

        let imagesRoot = destinationDirectory.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesRoot, withIntermediateDirectories: true)

        var exportedSpecimens: [BundleSpecimen] = []
        exportedSpecimens.reserveCapacity(jobs.count)
        var belowFloorCount = 0

        for (index, job) in jobs.enumerated() {
            onProgress(ExportProgress(completed: index, total: jobs.count, currentSlug: job.slug))

            guard let fullImage = await imageLoader.loadFullResolutionCGImage(
                localIdentifier: job.heroLocalIdentifier,
                allowNetworkAccess: allowNetworkDownload
            ) else {
                skippedMissing += 1
                continue
            }

            let rendered = try await Self.renderVariants(
                image: fullImage,
                framing: job.framing
            )

            let specimenDir = imagesRoot.appendingPathComponent(job.slug, isDirectory: true)
            try FileManager.default.createDirectory(at: specimenDir, withIntermediateDirectories: true)

            let masterRel = "images/\(job.slug)/master.jpg"
            let w1600Rel = "images/\(job.slug)/1600.jpg"
            let w800Rel = "images/\(job.slug)/800.jpg"

            try rendered.master.data.write(to: destinationDirectory.appendingPathComponent(masterRel), options: .atomic)
            try rendered.w1600.data.write(to: destinationDirectory.appendingPathComponent(w1600Rel), options: .atomic)
            try rendered.w800.data.write(to: destinationDirectory.appendingPathComponent(w800Rel), options: .atomic)

            if job.belowResolutionFloor {
                belowFloorCount += 1
            }

            let bundleItem = BundleSpecimen(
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
                    integrity: job.integrityRaw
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
                    master: masterRel,
                    w1600: w1600Rel,
                    w800: w800Rel,
                    width: rendered.master.width,
                    height: rendered.master.height
                ),
                captureCount: job.captureCount,
                notes: job.notes
            )
            exportedSpecimens.append(bundleItem)
        }

        onProgress(ExportProgress(completed: jobs.count, total: jobs.count, currentSlug: ""))

        let manifest = WebBundleDocument(
            schemaVersion: 1,
            exportedAt: Date(),
            taxonomyVersion: taxonomy.version,
            gpsPolicy: gpsPolicy,
            specimens: exportedSpecimens
        )
        let manifestURL = destinationDirectory.appendingPathComponent("specimens.json")
        let manifestData = try WebBundleCodec.encode(manifest)
        try manifestData.write(to: manifestURL, options: .atomic)

        return WebExportResult(
            outputDirectory: destinationDirectory,
            manifestURL: manifestURL,
            exportedCount: exportedSpecimens.count,
            skippedMissingCount: skippedMissing,
            belowFloorCount: belowFloorCount
        )
    }

    private struct RenderedVariants: Sendable {
        let master: CropRenderResult
        let w1600: CropRenderResult
        let w800: CropRenderResult
    }

    private nonisolated static func renderVariants(
        image: CGImage,
        framing: FramingState
    ) async throws -> RenderedVariants {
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
            return RenderedVariants(master: master, w1600: w1600, w800: w800)
        }.value
    }
}
