import CoreGraphics
import DryCore
import Foundation

/// Exports bleed-aware color-managed plates, indesign-merge.csv, and print-report.txt.
@MainActor
public final class PrintPackExporter {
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

    public struct PrintExportResult: Sendable {
        public let outputDirectory: URL
        public let csvURL: URL
        public let reportURL: URL
        public let summary: PrintExportSummary
        public let skippedMissingCount: Int

        public init(
            outputDirectory: URL,
            csvURL: URL,
            reportURL: URL,
            summary: PrintExportSummary,
            skippedMissingCount: Int
        ) {
            self.outputDirectory = outputDirectory
            self.csvURL = csvURL
            self.reportURL = reportURL
            self.summary = summary
            self.skippedMissingCount = skippedMissingCount
        }
    }

    private struct PrintJob: Sendable {
        let sequence: Int
        let slug: String
        let capturedAt: Date
        let heroLocalIdentifier: String
        let framing: FramingState
        let filename: String
        let buurt: String
        let wijk: String
        let stadsdeel: String
        let bikeBrandLabel: String
        let bagOriginLabel: String
        let bagTypeLabel: String
        let bagColorLabel: String
        let integrityLabel: String
        let bikeStateLabel: String
        let saddleFacingLabel: String
        let cameraProfileLabel: String
        let effectiveLongEdgePx: Int
        let belowResolutionFloor: Bool
    }

    public init() {}

    public func export(
        specimens: [Specimen],
        presetName: String,
        bleedMm: Double,
        dpi: Int,
        colorSpace: ExportColorSpace,
        format: ExportImageFormat,
        longEdgePx: Int,
        taxonomy: TaxonomyCatalog,
        imageLoader: PhotoImageLoader,
        destinationDirectory: URL,
        trimShortEdgeMm: Double = 148.0,
        resolutionFloorPx: Int = 1600,
        allowNetworkDownload: Bool,
        mlContext: WebPlateMLContext? = nil,
        onProgress: @MainActor (ExportProgress) -> Void
    ) async throws -> PrintExportResult {
        let curated = specimens
            .filter { $0.status != .archived }
            .sorted { lhs, rhs in
                let ls = lhs.slug ?? "zzzz"
                let rs = rhs.slug ?? "zzzz"
                return ls == rs ? lhs.capturedAt < rhs.capturedAt : ls < rs
            }

        var existingSlugs = Set(specimens.compactMap(\.slug))
        var jobs: [PrintJob] = []
        var skippedMissing = 0
        var sequence = 1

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

            let effective = mlContext.map { ctx in
                WebPlateBuilder.resolveEffectiveTags(
                    specimen: specimen,
                    prediction: ctx.predictions[specimen.id],
                    colorPrediction: ctx.colorPredictions[specimen.id],
                    bikeBrandPrediction: ctx.bikeBrandPredictions[specimen.id],
                    ocrTokens: ctx.records[specimen.id]?.ocrTokens ?? [],
                    isAutoAcceptedOrigin: ctx.autoAcceptedBagOriginIDs.contains(specimen.id),
                    reviewed: ctx.reviewedTags[specimen.id]
                )
            }

            let bikeLabel = taxonomy.label(for: effective?.bikeBrand ?? specimen.bikeBrand, in: taxonomy.bikeBrand) ?? "Unknown"
            let originLabel = taxonomy.label(for: effective?.bagOrigin ?? specimen.bagOrigin, in: taxonomy.bagOrigin) ?? "Unknown"
            let typeLabel = taxonomy.label(for: specimen.bagType, in: taxonomy.bagType) ?? "Unknown"
            let colorLabel = taxonomy.label(for: effective?.bagColor ?? specimen.bagColor, in: taxonomy.bagColor) ?? "Unknown"
            let integrityLabel = specimen.integrity?.displayLabel ?? "Unknown"
            let bikeStateLabel = specimen.bikeState?.displayLabel ?? "Unknown"
            let saddleFacingLabel = specimen.saddleFacing?.displayLabel ?? "Unknown"
            let buurt = specimen.neighborhoodOverride ?? specimen.buurtName ?? "Unknown"

            let filename = PrintPackFormatter.plateFilename(
                sequence: sequence,
                bikeBrand: bikeLabel,
                bagOrigin: originLabel,
                buurtName: buurt,
                format: format
            )

            let assessment = specimen.resolutionAssessment(floorPx: resolutionFloorPx)
            let effectiveLongEdge = assessment?.effectiveOpticalLongEdgePx ?? max(hero.orientedPixelWidth, hero.orientedPixelHeight)
            let belowFloor = assessment?.belowResolutionFloor ?? false

            jobs.append(
                PrintJob(
                    sequence: sequence,
                    slug: slug,
                    capturedAt: specimen.capturedAt,
                    heroLocalIdentifier: hero.localIdentifier,
                    framing: specimen.framing,
                    filename: filename,
                    buurt: buurt,
                    wijk: specimen.wijkName ?? "",
                    stadsdeel: specimen.stadsdeelName ?? "",
                    bikeBrandLabel: bikeLabel,
                    bagOriginLabel: originLabel,
                    bagTypeLabel: typeLabel,
                    bagColorLabel: colorLabel,
                    integrityLabel: integrityLabel,
                    bikeStateLabel: bikeStateLabel,
                    saddleFacingLabel: saddleFacingLabel,
                    cameraProfileLabel: hero.cameraProfile.displayLabel,
                    effectiveLongEdgePx: max(effectiveLongEdge, 1),
                    belowResolutionFloor: belowFloor
                )
            )
            sequence += 1
        }

        let platesRoot = destinationDirectory.appendingPathComponent("plates", isDirectory: true)
        try FileManager.default.createDirectory(at: platesRoot, withIntermediateDirectories: true)

        let isoDate = ISO8601DateFormatter()
        var rows: [PrintMergeRow] = []
        var warnings: [PrintPlateWarning] = []

        for (index, job) in jobs.enumerated() {
            onProgress(
                ExportProgress(
                    completed: index,
                    total: jobs.count,
                    currentSlug: job.slug
                )
            )

            guard let fullImage = await imageLoader.loadFullResolutionCGImage(
                localIdentifier: job.heroLocalIdentifier,
                allowNetworkAccess: allowNetworkDownload
            ) else {
                skippedMissing += 1
                continue
            }

            let ratio = job.framing.aspectRatio
            let trimW = ratio.widthRatio <= ratio.heightRatio
                ? trimShortEdgeMm
                : trimShortEdgeMm * ratio.numericRatio
            let trimH = ratio.widthRatio <= ratio.heightRatio
                ? trimShortEdgeMm / ratio.numericRatio
                : trimShortEdgeMm

            let bleedFracX = trimW > 0 ? bleedMm / trimW : 0
            let bleedFracY = trimH > 0 ? bleedMm / trimH : 0

            let request = CropRenderRequest(
                framing: job.framing,
                bleedFractionX: bleedFracX,
                bleedFractionY: bleedFracY,
                maxLongEdgePx: longEdgePx,
                colorSpace: colorSpace,
                format: format,
                jpegQuality: 1.0,
                dpi: dpi
            )

            let rendered = try await Self.renderPlate(image: fullImage, request: request)
            let relativePath = "plates/\(job.filename)"
            let plateURL = destinationDirectory.appendingPathComponent(relativePath)
            try rendered.data.write(to: plateURL, options: .atomic)

            rows.append(
                PrintMergeRow(
                    sequence: job.sequence,
                    slug: job.slug,
                    capturedDate: isoDate.string(from: job.capturedAt),
                    buurt: job.buurt,
                    wijk: job.wijk,
                    stadsdeel: job.stadsdeel,
                    bikeBrand: job.bikeBrandLabel,
                    bagOrigin: job.bagOriginLabel,
                    bagType: job.bagTypeLabel,
                    bagColor: job.bagColorLabel,
                    integrity: job.integrityLabel,
                    bikeState: job.bikeStateLabel,
                    saddleFacing: job.saddleFacingLabel,
                    cameraProfile: job.cameraProfileLabel,
                    imageRelativePath: relativePath
                )
            )

            if job.belowResolutionFloor || rendered.bleedClipped {
                warnings.append(
                    PrintPlateWarning(
                        sequence: job.sequence,
                        slug: job.slug,
                        effectiveLongEdgePx: job.effectiveLongEdgePx,
                        floorPx: resolutionFloorPx,
                        belowResolutionFloor: job.belowResolutionFloor,
                        bleedClipped: rendered.bleedClipped
                    )
                )
            }
        }

        onProgress(ExportProgress(completed: jobs.count, total: jobs.count, currentSlug: ""))

        let csvURL = destinationDirectory.appendingPathComponent("indesign-merge.csv")
        let csvContent = PrintPackFormatter.encodeInDesignCSV(rows: rows)
        try Data(csvContent.utf8).write(to: csvURL, options: .atomic)

        let summary = PrintExportSummary(
            exportedAt: Date(),
            presetName: presetName,
            plateCount: rows.count,
            bleedMm: bleedMm,
            dpi: dpi,
            colorSpace: colorSpace,
            format: format,
            warnings: warnings
        )
        let reportURL = destinationDirectory.appendingPathComponent("print-report.txt")
        let reportContent = PrintPackFormatter.formatPrintReport(summary)
        try Data(reportContent.utf8).write(to: reportURL, options: .atomic)

        return PrintExportResult(
            outputDirectory: destinationDirectory,
            csvURL: csvURL,
            reportURL: reportURL,
            summary: summary,
            skippedMissingCount: skippedMissing
        )
    }

    private nonisolated static func renderPlate(
        image: CGImage,
        request: CropRenderRequest
    ) async throws -> CropRenderResult {
        try await Task.detached(priority: .userInitiated) {
            try CropRenderer.render(sourceImage: image, request: request)
        }.value
    }
}
