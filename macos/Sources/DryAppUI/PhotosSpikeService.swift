import DryCore
import Foundation
import Observation
import Photos

/// Selectable album entry in the spike picker.
public struct AlbumOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let assetCount: Int
    public let isSmartRecents: Bool

    public init(id: String, title: String, assetCount: Int, isSmartRecents: Bool) {
        self.id = id
        self.title = title
        self.assetCount = assetCount
        self.isSmartRecents = isSmartRecents
    }
}

private struct AssetSnapshot: Sendable {
    let index: Int
    let localIdentifier: String
    let cloudIdentifier: String?
    let originalFilename: String?
    let creationDate: Date
    let latitude: Double?
    let longitude: Double?
    let horizontalAccuracy: Double?
    let rawPixelWidth: Int
    let rawPixelHeight: Int
}

/// Manages PhotoKit authorization, album reading, EXIF extraction, clustering, and JSON export.
@MainActor
@Observable
public final class PhotosSpikeService {
    public static let defaultAlbumTitle = "BikeBags"
    public static let smartRecentsID = "__smart_recents__"
    private static let maxConcurrentExtractions = 4

    public var authorizationStatus: PHAuthorizationStatus = .notDetermined
    public var albums: [AlbumOption] = []
    public var selectedAlbumId: String?
    public var scanLimit: Int = 0
    public var allowNetworkDownload: Bool = true

    public var isScanning: Bool = false
    public var progressCompleted: Int = 0
    public var progressTotal: Int = 0

    public var assets: [SpikeAssetRecord] = []
    public var clusters: [SpikeClusterRecord] = []
    public var signatures: [CameraSignatureSummary] = []

    public var statusMessage: String?
    public var lastExportPath: String?

    private let geoResolver: AmsterdamGeoResolver?

    public init() {
        self.authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        do {
            self.geoResolver = try AmsterdamGeoResolver.loadBundled()
        } catch {
            self.geoResolver = nil
            self.statusMessage = "GeoJSON load warning: \(error.localizedDescription)"
        }
    }

    public var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    public var extractedCount: Int {
        assets.filter { $0.exifStatus == .extracted }.count
    }

    public var failedCount: Int {
        assets.filter { $0.exifStatus == .failed }.count
    }

    public var pendingCount: Int {
        assets.filter { $0.exifStatus == .pending }.count
    }

    public var inCloudCount: Int {
        assets.filter(\.inCloud).count
    }

    public var hasUnresolvedExif: Bool {
        assets.contains { $0.exifStatus != .extracted }
    }

    public func refreshAuthorizationStatus() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if isAuthorized && albums.isEmpty {
            refreshAlbums()
        }
    }

    public func requestAccessAndLoadAlbums() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        if isAuthorized {
            refreshAlbums()
        } else {
            statusMessage = "Photos permission is not granted."
        }
    }

    public func refreshAlbums() {
        guard isAuthorized else { return }

        let imageFetchOptions = PHFetchOptions()
        imageFetchOptions.predicate = NSPredicate(
            format: "mediaType == %d",
            PHAssetMediaType.image.rawValue
        )

        var options: [AlbumOption] = []
        let regularAlbums = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )

        regularAlbums.enumerateObjects { collection, _, _ in
            let title = collection.localizedTitle ?? "Untitled Album"
            let count = PHAsset.fetchAssets(in: collection, options: imageFetchOptions).count
            options.append(
                AlbumOption(
                    id: collection.localIdentifier,
                    title: title,
                    assetCount: count,
                    isSmartRecents: false
                )
            )
        }

        options.sort {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        if let recents = fetchSmartRecentsCollection() {
            let count = PHAsset.fetchAssets(in: recents, options: imageFetchOptions).count
            options.append(
                AlbumOption(
                    id: Self.smartRecentsID,
                    title: "Recents (Smart Album)",
                    assetCount: count,
                    isSmartRecents: true
                )
            )
        }

        albums = options

        if let current = selectedAlbumId, options.contains(where: { $0.id == current }) {
            return
        }

        if let preferredAlbum = options.first(where: {
            $0.title.caseInsensitiveCompare(Self.defaultAlbumTitle) == .orderedSame
        }) {
            selectedAlbumId = preferredAlbum.id
            scanLimit = 0
        } else if let firstNonEmpty = options.first(where: { !$0.isSmartRecents && $0.assetCount > 0 }) {
            selectedAlbumId = firstNonEmpty.id
            scanLimit = 0
        } else if options.contains(where: { $0.id == Self.smartRecentsID }) {
            selectedAlbumId = Self.smartRecentsID
            scanLimit = 50
        } else {
            selectedAlbumId = options.first?.id
            scanLimit = 0
        }
    }

    public func scanSelectedAlbum() async {
        guard !isScanning else { return }
        guard isAuthorized else {
            statusMessage = "Photos permission is required."
            return
        }
        guard let selectedAlbumId, let collection = resolveCollection(id: selectedAlbumId) else {
            statusMessage = "Selected album was not found."
            return
        }

        isScanning = true
        statusMessage = "Reading album assets..."
        lastExportPath = nil
        defer { isScanning = false }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        fetchOptions.predicate = NSPredicate(
            format: "mediaType == %d",
            PHAssetMediaType.image.rawValue
        )

        let fetchResult = PHAsset.fetchAssets(in: collection, options: fetchOptions)
        let totalInAlbum = fetchResult.count
        guard totalInAlbum > 0 else {
            assets = []
            clusters = []
            signatures = []
            progressCompleted = 0
            progressTotal = 0
            statusMessage = "Selected album contains no image assets."
            return
        }

        let startIndex = (scanLimit > 0 && totalInAlbum > scanLimit) ? (totalInAlbum - scanLimit) : 0
        var selectedAssets: [PHAsset] = []
        selectedAssets.reserveCapacity(totalInAlbum - startIndex)
        for index in startIndex..<totalInAlbum {
            selectedAssets.append(fetchResult.object(at: index))
        }

        let localIds = selectedAssets.map(\.localIdentifier)
        let cloudMappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: localIds)

        var snapshots: [AssetSnapshot] = []
        snapshots.reserveCapacity(selectedAssets.count)
        var initialRecords: [SpikeAssetRecord] = []
        initialRecords.reserveCapacity(selectedAssets.count)

        for (index, asset) in selectedAssets.enumerated() {
            let cloudId: String?
            if case .success(let mapped) = cloudMappings[asset.localIdentifier] {
                cloudId = mapped.stringValue
            } else {
                cloudId = nil
            }

            let originalFilename = PHAssetResource.assetResources(for: asset).first?.originalFilename
            let creationDate = asset.creationDate ?? Date.distantPast
            let lat = asset.location?.coordinate.latitude
            let lon = asset.location?.coordinate.longitude
            let accuracy = asset.location?.horizontalAccuracy

            snapshots.append(
                AssetSnapshot(
                    index: index,
                    localIdentifier: asset.localIdentifier,
                    cloudIdentifier: cloudId,
                    originalFilename: originalFilename,
                    creationDate: creationDate,
                    latitude: lat,
                    longitude: lon,
                    horizontalAccuracy: accuracy,
                    rawPixelWidth: asset.pixelWidth,
                    rawPixelHeight: asset.pixelHeight
                )
            )

            initialRecords.append(
                SpikeAssetRecord(
                    localIdentifier: asset.localIdentifier,
                    cloudIdentifier: cloudId,
                    originalFilename: originalFilename,
                    creationDate: creationDate,
                    latitude: lat,
                    longitude: lon,
                    horizontalAccuracy: accuracy,
                    rawPixelWidth: asset.pixelWidth,
                    rawPixelHeight: asset.pixelHeight,
                    exifStatus: .pending
                )
            )
        }

        assets = initialRecords
        progressCompleted = 0
        progressTotal = snapshots.count
        statusMessage = "Extracting EXIF from \(snapshots.count) assets..."

        let allowNetwork = allowNetworkDownload
        await runBoundedExtraction(snapshots: snapshots, allowNetworkAccess: allowNetwork)

        rebuildDerivedCollections()
        statusMessage = "Scanned \(assets.count) assets into \(clusters.count) clusters."
    }

    public func retryFailedExif() async {
        guard !isScanning else { return }

        let targets: [AssetSnapshot] = assets.enumerated().compactMap { index, record in
            guard record.exifStatus != .extracted else { return nil }
            return AssetSnapshot(
                index: index,
                localIdentifier: record.localIdentifier,
                cloudIdentifier: record.cloudIdentifier,
                originalFilename: record.originalFilename,
                creationDate: record.creationDate,
                latitude: record.latitude,
                longitude: record.longitude,
                horizontalAccuracy: record.horizontalAccuracy,
                rawPixelWidth: record.rawPixelWidth,
                rawPixelHeight: record.rawPixelHeight
            )
        }

        guard !targets.isEmpty else {
            statusMessage = "All scanned assets already have extracted EXIF."
            return
        }

        isScanning = true
        progressCompleted = 0
        progressTotal = targets.count
        statusMessage = "Retrying EXIF for \(targets.count) assets..."
        defer { isScanning = false }

        let allowNetwork = allowNetworkDownload
        await runBoundedExtraction(snapshots: targets, allowNetworkAccess: allowNetwork)

        rebuildDerivedCollections()
        statusMessage = "Retry complete. Extracted: \(extractedCount), Failed: \(failedCount), Pending: \(pendingCount)."
    }

    public func exportReport(to destinationURL: URL? = nil) -> Result<URL, Error> {
        let url = destinationURL ?? Self.defaultExportURL()
        let albumTitle = albums.first(where: { $0.id == selectedAlbumId })?.title ?? "Unknown"

        let report = SpikeReport(
            generatedAt: Date(),
            albumTitle: albumTitle,
            totalAssets: assets.count,
            clusterCount: clusters.count,
            extractedCount: extractedCount,
            failedCount: failedCount,
            inCloudCount: inCloudCount,
            cameraSignatures: signatures,
            clusters: clusters
        )

        do {
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601

            let data = try encoder.encode(report)
            try data.write(to: url, options: .atomic)

            lastExportPath = url.path
            statusMessage = "Saved spike report to \(url.path)"
            return .success(url)
        } catch {
            statusMessage = "Failed to export report: \(error.localizedDescription)"
            return .failure(error)
        }
    }

    public static func defaultExportURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Dev/dry/exports/phase0-spike-report.json")
    }

    private func runBoundedExtraction(snapshots: [AssetSnapshot], allowNetworkAccess: Bool) async {
        await withTaskGroup(of: (Int, ExifExtractionOutcome).self) { group in
            var iterator = snapshots.makeIterator()

            for _ in 0..<min(Self.maxConcurrentExtractions, snapshots.count) {
                if let next = iterator.next() {
                    group.addTask {
                        let outcome = await ExifExtractor.extract(
                            localIdentifier: next.localIdentifier,
                            fallbackPixelWidth: next.rawPixelWidth,
                            fallbackPixelHeight: next.rawPixelHeight,
                            allowNetworkAccess: allowNetworkAccess
                        )
                        return (next.index, outcome)
                    }
                }
            }

            while let (index, outcome) = await group.next() {
                if index < assets.count {
                    assets[index].exifStatus = outcome.status
                    assets[index].exif = outcome.exif
                    assets[index].inCloud = outcome.inCloud
                    assets[index].exifError = outcome.errorMessage
                }
                progressCompleted += 1

                if let next = iterator.next() {
                    group.addTask {
                        let nextOutcome = await ExifExtractor.extract(
                            localIdentifier: next.localIdentifier,
                            fallbackPixelWidth: next.rawPixelWidth,
                            fallbackPixelHeight: next.rawPixelHeight,
                            allowNetworkAccess: allowNetworkAccess
                        )
                        return (next.index, nextOutcome)
                    }
                }
            }
        }
    }

    private func rebuildDerivedCollections() {
        clusters = ClusterEngine.cluster(assets, geoResolver: geoResolver)
        signatures = ClusterEngine.summarizeSignatures(assets)
    }

    private func resolveCollection(id: String) -> PHAssetCollection? {
        if id == Self.smartRecentsID {
            return fetchSmartRecentsCollection()
        }
        return PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [id],
            options: nil
        ).firstObject
    }

    private func fetchSmartRecentsCollection() -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumUserLibrary,
            options: nil
        ).firstObject
    }
}
