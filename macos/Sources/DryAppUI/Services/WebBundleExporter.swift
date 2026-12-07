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
        mlContext: WebPlateMLContext? = nil,
        onProgress: @MainActor (ExportProgress) -> Void
    ) async throws -> WebExportResult {
        let built = WebPlateBuilder.buildJobs(
            specimens: specimens,
            geoResolver: geoResolver,
            gpsPolicy: gpsPolicy,
            resolutionFloorPx: resolutionFloorPx,
            includeAuto: true,
            mlContext: mlContext
        )
        let jobs = built.jobs
        var skippedMissing = built.skippedMissingCount

        let imagesRoot = destinationDirectory.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesRoot, withIntermediateDirectories: true)

        var exportedSpecimens: [BundleSpecimen] = []
        var exportedJobs: [WebPlateJob] = []
        exportedSpecimens.reserveCapacity(jobs.count)
        exportedJobs.reserveCapacity(jobs.count)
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

            let rendered = try await WebPlateBuilder.renderVariants(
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

            exportedJobs.append(job)
            exportedSpecimens.append(
                WebPlateBuilder.makeBundleSpecimen(
                    job: job,
                    width: rendered.master.width,
                    height: rendered.master.height
                )
            )
        }

        onProgress(ExportProgress(completed: jobs.count, total: jobs.count, currentSlug: ""))

        let manifest = WebBundleDocument(
            schemaVersion: 1,
            exportedAt: Date(),
            taxonomyVersion: taxonomy.version,
            gpsPolicy: gpsPolicy,
            specimens: exportedSpecimens,
            mlSummary: mlContext.map { WebPlateBuilder.buildMLSummary(jobs: exportedJobs, mlContext: $0) }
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
}
