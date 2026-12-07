import CoreGraphics
import DryCore
import Foundation

/// Immutable normalized snapshot of a curated Specimen ready for plate rendering and manifest assembly.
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
    public let cameraProfile: CameraProfile
    public let cameraModel: String?
    public let lensModel: String?
    public let focalLength35mm: Int?
    public let captureCount: Int
    public let notes: String?
    public let belowResolutionFloor: Bool
    public let effectiveLongEdgePx: Int
}

/// Three sRGB JPEG variants generated for a single Web Specimen plate.
public struct RenderedWebVariants: Sendable {
    public let master: CropRenderResult
    public let w1600: CropRenderResult
    public let w800: CropRenderResult
}

/// Shared job builder, manifest mapper, and CoreGraphics plate renderer for WebBundleExporter and LivePublishService.
public enum WebPlateBuilder {
    @MainActor
    public static func buildJobs(
        specimens: [Specimen],
        geoResolver: AmsterdamGeoResolver?,
        gpsPolicy: GPSPolicy,
        resolutionFloorPx: Int
    ) -> (jobs: [WebPlateJob], skippedMissingCount: Int) {
        let curated = specimens
            .filter { $0.status == .curated }
            .sorted { lhs, rhs in
                let ls = lhs.slug ?? "zzzz"
                let rs = rhs.slug ?? "zzzz"
                return ls == rs ? lhs.capturedAt < rhs.capturedAt : ls < rs
            }

        var existingSlugs = Set(specimens.compactMap(\.slug))
        var jobs: [WebPlateJob] = []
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
            let effectiveLongEdge = assessment?.effectiveOpticalLongEdgePx
                ?? max(hero.orientedPixelWidth, hero.orientedPixelHeight)
            let belowFloor = assessment?.belowResolutionFloor ?? false

            let safeBuurtName = specimen.neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBuurtName = (safeBuurtName?.isEmpty == false) ? safeBuurtName : specimen.buurtName
            let sanitizedFocal = hero.focalLength35mm.flatMap { $0 >= 1 ? $0 : nil }
            let framing = specimen.framing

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
                master: "images/\(job.slug)/master.jpg",
                w1600: "images/\(job.slug)/1600.jpg",
                w800: "images/\(job.slug)/800.jpg",
                width: max(width, 1),
                height: max(height, 1)
            ),
            captureCount: job.captureCount,
            notes: job.notes
        )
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
