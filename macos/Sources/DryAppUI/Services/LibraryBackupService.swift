import DryCore
import Foundation
import SwiftData

/// Automatically mirrors SwiftData Specimens, Captures, and ExportPresets to JSON.
@MainActor
public final class LibraryBackupService {
    public let customBackupURL: URL?

    public init(backupURL: URL? = nil) {
        self.customBackupURL = backupURL
    }

    public static func defaultBackupURL() -> URL {
        DryModelContainer.appSupportDirectory()
            .appendingPathComponent("dry-library-backup.json")
    }

    public func snapshot(context: ModelContext, albumTitle: String) throws -> LibraryBackup {
        let specimenRecords = try context.fetch(
            FetchDescriptor<Specimen>(sortBy: [SortDescriptor(\.capturedAt, order: .forward)])
        )
        let captureRecords = try context.fetch(
            FetchDescriptor<Capture>(sortBy: [SortDescriptor(\.creationDate, order: .forward)])
        )
        let presetRecords = try context.fetch(
            FetchDescriptor<ExportPreset>(sortBy: [SortDescriptor(\.name, order: .forward)])
        )

        let jsonDecoder = JSONDecoder()

        let specimens: [SpecimenBackup] = specimenRecords.map { item in
            let suggestion = item.pendingSuggestionJSON.flatMap {
                try? jsonDecoder.decode(TriageSuggestion.self, from: $0)
            }
            return SpecimenBackup(
                id: item.id,
                slug: item.slug,
                status: item.status,
                capturedAt: item.capturedAt,
                curatedAt: item.curatedAt,
                heroCaptureId: item.heroCaptureId,
                clusterLocked: item.clusterLocked,
                buurtCode: item.buurtCode,
                buurtName: item.buurtName,
                wijkCode: item.wijkCode,
                wijkName: item.wijkName,
                stadsdeelCode: item.stadsdeelCode,
                stadsdeelName: item.stadsdeelName,
                neighborhoodOverride: item.neighborhoodOverride,
                geoStatus: item.geoStatus,
                bikeBrand: item.bikeBrand,
                bagOrigin: item.bagOrigin,
                bagType: item.bagType,
                bagColor: item.bagColor,
                integrity: item.integrity,
                bikeState: item.bikeState,
                saddleFacing: item.saddleFacing,
                notes: item.notes,
                cropX: item.cropX,
                cropY: item.cropY,
                cropWidth: item.cropWidth,
                cropHeight: item.cropHeight,
                rotationDegrees: item.rotationDegrees,
                aspectRatio: item.aspectRatio,
                pendingSuggestion: suggestion
            )
        }

        let captures: [CaptureBackup] = captureRecords.map { item in
            CaptureBackup(
                localIdentifier: item.localIdentifier,
                cloudIdentifier: item.cloudIdentifier,
                originalFilename: item.originalFilename,
                creationDate: item.creationDate,
                latitude: item.latitude,
                longitude: item.longitude,
                horizontalAccuracy: item.horizontalAccuracy,
                orientedPixelWidth: item.orientedPixelWidth,
                orientedPixelHeight: item.orientedPixelHeight,
                exifStatus: item.exifStatus,
                missingFromPhotos: item.missingFromPhotos,
                cameraModel: item.cameraModel,
                lensModel: item.lensModel,
                focalLengthMm: item.focalLengthMm,
                focalLength35mm: item.focalLength35mm,
                digitalZoomRatio: item.digitalZoomRatio,
                exposureTime: item.exposureTime,
                fNumber: item.fNumber,
                iso: item.iso,
                colorProfileName: item.colorProfileName,
                cameraProfile: item.cameraProfile,
                specimenId: item.specimen?.id
            )
        }

        let presets: [ExportPresetBackup] = presetRecords.map { item in
            ExportPresetBackup(
                id: item.id,
                name: item.name,
                target: item.target,
                aspectRatio: item.aspectRatio,
                longEdgePx: item.longEdgePx,
                bleedMm: item.bleedMm,
                dpi: item.dpi,
                colorSpace: item.colorSpace,
                format: item.format,
                gpsPolicy: item.gpsPolicy
            )
        }

        return LibraryBackup(
            backupVersion: 1,
            exportedAt: Date(),
            albumTitle: albumTitle,
            specimens: specimens,
            captures: captures,
            presets: presets
        )
    }

    @discardableResult
    public func writeBackup(
        context: ModelContext,
        albumTitle: String,
        to url: URL? = nil
    ) throws -> URL {
        let targetURL = url ?? customBackupURL ?? Self.defaultBackupURL()
        let backup = try snapshot(context: context, albumTitle: albumTitle)
        try Self.encodeAndWrite(backup, to: targetURL)
        return targetURL
    }

    public nonisolated static func encodeAndWrite(_ backup: LibraryBackup, to targetURL: URL) throws {
        try FileManager.default.createDirectory(
            at: targetURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try LibraryBackupCodec.encode(backup)
        try data.write(to: targetURL, options: .atomic)
    }

    public func restoreBackup(_ backup: LibraryBackup, into context: ModelContext) throws {
        let existingCaptures = try context.fetch(FetchDescriptor<Capture>())
        for capture in existingCaptures {
            context.delete(capture)
        }
        let existingSpecimens = try context.fetch(FetchDescriptor<Specimen>())
        for specimen in existingSpecimens {
            context.delete(specimen)
        }
        let existingPresets = try context.fetch(FetchDescriptor<ExportPreset>())
        for preset in existingPresets {
            context.delete(preset)
        }
        try context.save()

        let jsonEncoder = JSONEncoder()
        var specimensById: [UUID: Specimen] = [:]

        for record in backup.specimens {
            let suggestionData = record.pendingSuggestion.flatMap {
                try? jsonEncoder.encode($0)
            }
            let specimen = Specimen(
                id: record.id,
                slug: record.slug,
                status: record.status,
                capturedAt: record.capturedAt,
                curatedAt: record.curatedAt,
                heroCaptureId: record.heroCaptureId,
                clusterLocked: record.clusterLocked,
                buurtCode: record.buurtCode,
                buurtName: record.buurtName,
                wijkCode: record.wijkCode,
                wijkName: record.wijkName,
                stadsdeelCode: record.stadsdeelCode,
                stadsdeelName: record.stadsdeelName,
                neighborhoodOverride: record.neighborhoodOverride,
                geoStatus: record.geoStatus,
                bikeBrand: record.bikeBrand,
                bagOrigin: record.bagOrigin,
                bagType: record.bagType,
                bagColor: record.bagColor,
                integrity: record.integrity,
                bikeState: record.bikeState,
                saddleFacing: record.saddleFacing,
                notes: record.notes,
                cropX: record.cropX,
                cropY: record.cropY,
                cropWidth: record.cropWidth,
                cropHeight: record.cropHeight,
                rotationDegrees: record.rotationDegrees,
                aspectRatio: record.aspectRatio,
                pendingSuggestionJSON: suggestionData
            )
            context.insert(specimen)
            specimensById[specimen.id] = specimen
        }

        for record in backup.captures {
            let capture = Capture(
                localIdentifier: record.localIdentifier,
                cloudIdentifier: record.cloudIdentifier,
                originalFilename: record.originalFilename,
                creationDate: record.creationDate,
                latitude: record.latitude,
                longitude: record.longitude,
                horizontalAccuracy: record.horizontalAccuracy,
                orientedPixelWidth: record.orientedPixelWidth,
                orientedPixelHeight: record.orientedPixelHeight,
                exifStatus: record.exifStatus,
                missingFromPhotos: record.missingFromPhotos,
                cameraModel: record.cameraModel,
                lensModel: record.lensModel,
                focalLengthMm: record.focalLengthMm,
                focalLength35mm: record.focalLength35mm,
                digitalZoomRatio: record.digitalZoomRatio,
                exposureTime: record.exposureTime,
                fNumber: record.fNumber,
                iso: record.iso,
                colorProfileName: record.colorProfileName,
                cameraProfile: record.cameraProfile
            )
            if let specimenId = record.specimenId, let parent = specimensById[specimenId] {
                capture.specimen = parent
                parent.captures.append(capture)
            }
            context.insert(capture)
        }

        for record in backup.presets {
            let preset = ExportPreset(
                id: record.id,
                name: record.name,
                target: record.target,
                aspectRatio: record.aspectRatio,
                longEdgePx: record.longEdgePx,
                bleedMm: record.bleedMm,
                dpi: record.dpi,
                colorSpace: record.colorSpace,
                format: record.format,
                gpsPolicy: record.gpsPolicy
            )
            context.insert(preset)
        }

        try context.save()
    }
}
