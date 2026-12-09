import CoreLocation
import DryCore
import Foundation
import Observation
import os
import Photos
import SwiftData

/// Non-actor observer bridge forwarding PhotoKit library notifications safely.
final class PhotoLibraryChangeBridge: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    let onLibraryChange: @Sendable () -> Void

    init(onLibraryChange: @escaping @Sendable () -> Void) {
        self.onLibraryChange = onLibraryChange
        super.init()
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onLibraryChange()
    }
}

struct IngestAssetSnapshot: Sendable {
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

/// One regular Apple Photos album offered in Settings.
public struct AlbumOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let assetCount: Int

    public init(id: String, title: String, assetCount: Int) {
        self.id = id
        self.title = title
        self.assetCount = assetCount
    }
}

/// Field mask selecting which model-inferred tags confirmModelTags promotes to hand-verified.
public struct ConfirmMLFields: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let bagOrigin = ConfirmMLFields(rawValue: 1 << 0)
    public static let bagColor = ConfirmMLFields(rawValue: 1 << 1)
    public static let bikeBrand = ConfirmMLFields(rawValue: 1 << 2)
    public static let all: ConfirmMLFields = [.bagOrigin, .bagColor, .bikeBrand]
}

struct BagMLRecomputeInput: Sendable {
    let recordsByID: [UUID: BagMLFeatureRecord]
    let labeled: [(label: String, record: BagMLFeatureRecord)]
    let labeledBagColors: [(label: String, record: BagMLFeatureRecord)]
    let labeledBikeBrands: [(label: String, record: BagMLFeatureRecord)]
    let customLabels: [String]
    let dupCandidates: [BagMLDuplicateCandidate]
    let dismissedPairKeys: Set<String>
    let needEmbeddings: Bool
    let needDuplicates: Bool
}

struct BagMLRecomputeOutput: Sendable {
    let evaluation: BagMLEvaluationSummary
    let predictions: [UUID: BagMLPrediction]
    let colorPredictions: [UUID: BagMLColorPrediction]
    let bikeBrandPredictions: [UUID: String]
    let bikeBrandDetails: [UUID: BagMLBikeBrandPrediction]
    let ocrTokens: [UUID: [String]]
    let embeddings2D: [UUID: (x: Double, y: Double)]?
    let duplicateSuspects: [BagMLDuplicatePair]?
    let duplicateGroups: [BagMLDuplicateGroup]?
    let cachedCount: Int
}

/// The app coordinator: PhotoKit sync, clustering and geo lookup (this file), curation edits and undo (+Curation), live publishing (+LivePublish), on-device Bag ML (+BagML), and saves, backup and status (+Backup).
@MainActor
@Observable
public final class PhotoIngestionService {
    enum DefaultsKey {
        static let albumTitle = "dry.albumTitle"
        static let maxTimeDelta = "dry.maxTimeDelta"
        static let maxDistanceMeters = "dry.maxDistanceMeters"
        static let missingGPSTimeDelta = "dry.missingGPSTimeDelta"
        static let resolutionFloorPx = "dry.resolutionFloorPx"
        static let allowNetworkDownload = "dry.allowNetworkDownload"
        static let livePublishEnabled = "dry.livePublishEnabled"
        static let livePublishEndpoint = "dry.livePublishEndpoint"
        static let livePublishGPSPolicy = "dry.livePublishGPSPolicy"
        static let bagMLAutoAcceptThreshold = "dry.bagMLAutoAcceptThreshold"
        static let bagMLAutoAcceptedIDs = "dry.bagMLAutoAcceptedIDs"
        static let dismissedDuplicatePairs = "dry.dismissedDuplicatePairs"
    }

    public static let defaultLiveEndpoint = "https://dry.michellzappa.com"
    static let maxConcurrentExif = 4
    static let logger = Logger(subsystem: "com.centaurlabs.dry", category: "app")

    public static func defaultStatusSnapshotURL() -> URL {
        DryModelContainer.appSupportDirectory()
            .appendingPathComponent("app-status.json")
    }

    static var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    public let modelContext: ModelContext
    public let geoResolver: AmsterdamGeoResolver?
    public let taxonomy: TaxonomyCatalog
    public let backupService: LibraryBackupService
    public let imageLoader: PhotoImageLoader
    public let livePublishService: LivePublishService
    public let bagMLService: OnDeviceBagMLService
    let enableLivePublish: Bool
    let enableBagML: Bool
    let defaults: UserDefaults
    let livePublishDebounceDuration: Duration
    let recomputeDebounceDuration: Duration
    let backupDebounceDuration: Duration
    let publishTokenProvider: () -> String?
    let statusSnapshotURL: URL?

    public var albumTitle: String {
        didSet { defaults.set(albumTitle, forKey: DefaultsKey.albumTitle) }
    }
    public var maxTimeDelta: Double {
        didSet { defaults.set(maxTimeDelta, forKey: DefaultsKey.maxTimeDelta) }
    }
    public var maxDistanceMeters: Double {
        didSet { defaults.set(maxDistanceMeters, forKey: DefaultsKey.maxDistanceMeters) }
    }
    public var missingGPSTimeDelta: Double {
        didSet { defaults.set(missingGPSTimeDelta, forKey: DefaultsKey.missingGPSTimeDelta) }
    }
    public var resolutionFloorPx: Int {
        didSet { defaults.set(resolutionFloorPx, forKey: DefaultsKey.resolutionFloorPx) }
    }
    public var allowNetworkDownload: Bool {
        didSet { defaults.set(allowNetworkDownload, forKey: DefaultsKey.allowNetworkDownload) }
    }
    public var livePublishEnabled: Bool {
        didSet {
            defaults.set(livePublishEnabled, forKey: DefaultsKey.livePublishEnabled)
            refreshLivePublishStatus()
            if livePublishEnabled {
                scheduleLivePublish()
            }
        }
    }
    public var livePublishEndpoint: String {
        didSet {
            defaults.set(livePublishEndpoint, forKey: DefaultsKey.livePublishEndpoint)
            refreshLivePublishStatus()
        }
    }
    public var livePublishGPSPolicy: GPSPolicy {
        didSet {
            defaults.set(livePublishGPSPolicy.rawValue, forKey: DefaultsKey.livePublishGPSPolicy)
            scheduleLivePublish()
        }
    }

    public var authorizationStatus: PHAuthorizationStatus = .notDetermined
    public var availableAlbums: [AlbumOption] = []
    public var isSyncing: Bool = false
    public var progressCompleted: Int = 0
    public var progressTotal: Int = 0
    public var lastSyncSummary: String?
    public var errorMessage: String?
    public var lastBackupPath: String?
    public var syncGeneration: Int = 0
    public var livePublishStatus: LivePublishStatus = .idle(syncedCount: 0, lastPublishedAt: nil)
    public var lastLivePublishAt: Date?
    public var livePublishError: String?
    public var isLivePublishing: Bool = false
    public var bagMLPredictions: [UUID: BagMLPrediction] = [:]
    public var bagMLColorPredictions: [UUID: BagMLColorPrediction] = [:]
    public var bagMLBikeBrandPredictions: [UUID: String] = [:]
    public var bagMLBikeBrandDetails: [UUID: BagMLBikeBrandPrediction] = [:]
    public var bagMLOCRTokens: [UUID: [String]] = [:]
    public var bagMLEmbeddings2D: [UUID: (x: Double, y: Double)] = [:]
    public var duplicateSuspects: [BagMLDuplicatePair] = []
    public var duplicateGroups: [BagMLDuplicateGroup] = []
    public internal(set) var bagMLVersion: Int = 0
    public var bagMLEvaluation: BagMLEvaluationSummary = .empty
    public var bagMLCachedCount: Int = 0
    public var isScanningBagML: Bool = false
    public var isPredictingSingleBagML: Bool = false
    public var bagMLProgressCompleted: Int = 0
    public var bagMLProgressTotal: Int = 0
    public var bagMLError: String?

    /// Top-guess confidence at or above which Bag ML labels are accepted without review.
    public var bagMLAutoAcceptThreshold: Double = 0.90 {
        didSet { defaults.set(bagMLAutoAcceptThreshold, forKey: DefaultsKey.bagMLAutoAcceptThreshold) }
    }
    /// Specimens whose Bag Origin came from an auto-accept and that mz has not confirmed yet.
    /// They stay out of the training set, so the model never trains on its own guesses.
    public internal(set) var autoAcceptedBagOriginIDs: Set<UUID> = [] {
        didSet {
            defaults.set(autoAcceptedBagOriginIDs.map(\.uuidString).sorted(), forKey: DefaultsKey.bagMLAutoAcceptedIDs)
        }
    }
    public internal(set) var dismissedDuplicatePairKeys: Set<String> = [] {
        didSet {
            defaults.set(Array(dismissedDuplicatePairKeys).sorted(), forKey: DefaultsKey.dismissedDuplicatePairs)
        }
    }
    /// The previous Bag Origin of every Specimen in the last auto-accept, for one-step undo.
    public internal(set) var lastAutoAcceptBatch: [UUID: String?] = [:]

    var undoStack: [UndoBatch] = []
    var redoStack: [UndoBatch] = []
    var observerBridge: PhotoLibraryChangeBridge?
    var livePublishDebounceTask: Task<Void, Never>?
    var bagMLRecomputeTask: Task<Void, Never>?
    var bagMLRecomputeGeneration: Int = 0
    var backupDebounceTask: Task<Void, Never>?
    var lastEmbeddingRecordsKey: String = ""
    var lastDuplicatesKey: String = ""
    var bagMLScanTask: Task<Void, Never>?
    var needsFollowUpLivePublish: Bool = false
    var pendingForceFullLivePublish: Bool = false

    public init(
        modelContext: ModelContext,
        backupService: LibraryBackupService = LibraryBackupService(),
        imageLoader: PhotoImageLoader = PhotoImageLoader(),
        livePublishService: LivePublishService = LivePublishService(),
        bagMLService: OnDeviceBagMLService = OnDeviceBagMLService(),
        observeLibraryChanges: Bool = true,
        enableLivePublish: Bool = true,
        enableBagML: Bool = true,
        defaults: UserDefaults = .standard,
        livePublishDebounceDuration: Duration = .milliseconds(1200),
        publishTokenProvider: @escaping () -> String? = { KeychainStore.loadPublishToken() },
        statusSnapshotURL: URL? = nil,
        recomputeDebounceDuration: Duration? = nil,
        backupDebounceDuration: Duration? = nil
    ) {
        self.modelContext = modelContext
        self.backupService = backupService
        self.imageLoader = imageLoader
        self.livePublishService = livePublishService
        self.bagMLService = bagMLService
        self.enableLivePublish = enableLivePublish
        self.enableBagML = enableBagML
        self.defaults = defaults
        self.livePublishDebounceDuration = livePublishDebounceDuration
        self.recomputeDebounceDuration = recomputeDebounceDuration
            ?? (defaults === UserDefaults.standard ? .milliseconds(350) : .zero)
        self.backupDebounceDuration = backupDebounceDuration
            ?? (defaults === UserDefaults.standard ? .milliseconds(1000) : .zero)
        self.publishTokenProvider = publishTokenProvider
        self.statusSnapshotURL = statusSnapshotURL
            ?? ((defaults === UserDefaults.standard && !Self.isRunningUnderXCTest) ? Self.defaultStatusSnapshotURL() : nil)

        self.albumTitle = defaults.string(forKey: DefaultsKey.albumTitle) ?? "BikeBags"
        self.maxTimeDelta = defaults.object(forKey: DefaultsKey.maxTimeDelta) as? Double ?? 90.0
        self.maxDistanceMeters = defaults.object(forKey: DefaultsKey.maxDistanceMeters) as? Double ?? 15.0
        self.missingGPSTimeDelta = defaults.object(forKey: DefaultsKey.missingGPSTimeDelta) as? Double ?? 15.0
        let savedFloor = defaults.integer(forKey: DefaultsKey.resolutionFloorPx)
        self.resolutionFloorPx = savedFloor > 0 ? savedFloor : 1600
        self.allowNetworkDownload = defaults.object(forKey: DefaultsKey.allowNetworkDownload) as? Bool ?? true

        self.livePublishEnabled = defaults.object(forKey: DefaultsKey.livePublishEnabled) as? Bool ?? true
        let savedEndpoint = defaults.string(forKey: DefaultsKey.livePublishEndpoint)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.livePublishEndpoint = (savedEndpoint?.isEmpty == false) ? savedEndpoint! : Self.defaultLiveEndpoint
        let savedGPSPolicy = defaults.string(forKey: DefaultsKey.livePublishGPSPolicy).flatMap(GPSPolicy.init(rawValue:)) ?? .coarsen150m
        self.livePublishGPSPolicy = savedGPSPolicy
        let savedThreshold = defaults.double(forKey: DefaultsKey.bagMLAutoAcceptThreshold)
        self.bagMLAutoAcceptThreshold = savedThreshold > 0 ? savedThreshold : 0.90
        self.autoAcceptedBagOriginIDs = Set(
            (defaults.stringArray(forKey: DefaultsKey.bagMLAutoAcceptedIDs) ?? []).compactMap(UUID.init(uuidString:))
        )
        self.dismissedDuplicatePairKeys = Set(
            defaults.stringArray(forKey: DefaultsKey.dismissedDuplicatePairs) ?? []
        )

        self.geoResolver = try? AmsterdamGeoResolver.loadBundled()
        self.taxonomy = (try? TaxonomyCatalog.loadBundled()) ?? TaxonomyCatalog(
            version: 1,
            bagOrigin: [],
            bagType: [],
            bagColor: [],
            bikeBrand: [],
            integrity: [],
            cameraProfile: [],
            aspectRatios: []
        )
        self.authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

        if observeLibraryChanges {
            let bridge = PhotoLibraryChangeBridge { [weak self] in
                Task { @MainActor [weak self] in
                    await self?.syncAlbum(retryPendingExif: false)
                }
            }
            self.observerBridge = bridge
            PHPhotoLibrary.shared().register(bridge)
        }

        refreshLivePublishStatus()
        if enableBagML {
            _ = bagMLService.loadCache()
            recomputeBagMLPredictions(includeHeavyGeometry: self.recomputeDebounceDuration == .zero)
            if self.recomputeDebounceDuration > .zero {
                scheduleBagMLRecompute(immediate: true)
            }
        }
        Self.logger.info("Initialized Dry service (authorized=\(self.isAuthorized, privacy: .public), cachedML=\(self.bagMLCachedCount, privacy: .public))")
        writeStatusSnapshot()
    }

    public var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !redoStack.isEmpty
    }

    public func startUp() async {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if authorizationStatus == .notDetermined {
            authorizationStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        if isAuthorized {
            refreshAvailableAlbums()
            await syncAlbum(retryPendingExif: false)
            if enableBagML && !isScanningBagML && hasUnscannedBagMLSpecimens() {
                scanAllForBagML(publishOnCompletion: true)
            }
        }
        scheduleLivePublish()
        writeStatusSnapshot()
    }

    public func hasUnscannedBagMLSpecimens() -> Bool {
        for specimen in fetchAllSpecimens() {
            guard let hero = specimen.heroCapture, !hero.missingFromPhotos else { continue }
            let framing = lockedFourByFiveFraming(for: specimen)
            let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: hero.localIdentifier, framing: framing)
            if bagMLService.cachedRecord(for: specimen.id, matchingFingerprint: fp) == nil {
                return true
            }
        }
        return false
    }

    public func refreshAuthorizationAndAlbums() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if isAuthorized {
            refreshAvailableAlbums()
        }
    }

    public func refreshAvailableAlbums() {
        guard isAuthorized else { return }

        let imageOpts = PHFetchOptions()
        imageOpts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)

        var options: [AlbumOption] = []
        let regularAlbums = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )
        regularAlbums.enumerateObjects { collection, _, _ in
            let title = collection.localizedTitle ?? "Untitled Album"
            let count = PHAsset.fetchAssets(in: collection, options: imageOpts).count
            options.append(
                AlbumOption(
                    id: collection.localIdentifier,
                    title: title,
                    assetCount: count
                )
            )
        }
        options.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        availableAlbums = options
    }

    public func syncAlbum(retryPendingExif: Bool = false) async {
        guard !isSyncing else { return }
        refreshAuthorizationAndAlbums()
        guard isAuthorized else { return }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        guard let collection = fetchAlbum(named: albumTitle) else {
            errorMessage = "Album '\(albumTitle)' was not found in Apple Photos."
            Self.logger.error("Photos album missing: \(self.albumTitle, privacy: .public)")
            writeStatusSnapshot()
            return
        }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        fetchOptions.predicate = NSPredicate(
            format: "mediaType == %d",
            PHAssetMediaType.image.rawValue
        )

        let assetsResult = PHAsset.fetchAssets(in: collection, options: fetchOptions)
        var albumAssets: [PHAsset] = []
        albumAssets.reserveCapacity(assetsResult.count)
        var albumIDs = Set<String>()
        assetsResult.enumerateObjects { asset, _, _ in
            albumAssets.append(asset)
            albumIDs.insert(asset.localIdentifier)
        }

        let storedCaptures = (try? modelContext.fetch(FetchDescriptor<Capture>())) ?? []
        var existingByID: [String: Capture] = [:]
        for capture in storedCaptures {
            existingByID[capture.localIdentifier] = capture
            let isMissing = !albumIDs.contains(capture.localIdentifier)
            if capture.missingFromPhotos != isMissing {
                capture.missingFromPhotos = isMissing
            }
        }

        let unseenAssets = albumAssets.filter { existingByID[$0.localIdentifier] == nil }
        let allowNetwork = allowNetworkDownload

        var retryTargets: [Capture] = []
        if retryPendingExif {
            retryTargets = storedCaptures.filter {
                !$0.missingFromPhotos && $0.exifStatus != .extracted
            }
        }

        let totalWork = unseenAssets.count + retryTargets.count
        progressCompleted = 0
        progressTotal = totalWork

        if !retryTargets.isEmpty {
            let retrySnapshots = retryTargets.map { capture in
                IngestAssetSnapshot(
                    localIdentifier: capture.localIdentifier,
                    cloudIdentifier: capture.cloudIdentifier,
                    originalFilename: capture.originalFilename,
                    creationDate: capture.creationDate,
                    latitude: capture.latitude,
                    longitude: capture.longitude,
                    horizontalAccuracy: capture.horizontalAccuracy,
                    rawPixelWidth: capture.orientedPixelWidth,
                    rawPixelHeight: capture.orientedPixelHeight
                )
            }
            let retryOutcomes = await extractBatch(
                snapshots: retrySnapshots,
                allowNetworkAccess: allowNetwork
            )
            for (index, capture) in retryTargets.enumerated() {
                if let outcome = retryOutcomes[index] {
                    applyOutcome(outcome, to: capture)
                }
            }
        }

        if !unseenAssets.isEmpty {
            let localIds = unseenAssets.map(\.localIdentifier)
            let cloudMappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: localIds)

            let snapshots: [IngestAssetSnapshot] = unseenAssets.map { asset in
                let cloudId: String?
                if case .success(let mapped) = cloudMappings[asset.localIdentifier] {
                    cloudId = mapped.stringValue
                } else {
                    cloudId = nil
                }
                let filename = PHAssetResource.assetResources(for: asset).first?.originalFilename
                return IngestAssetSnapshot(
                    localIdentifier: asset.localIdentifier,
                    cloudIdentifier: cloudId,
                    originalFilename: filename,
                    creationDate: asset.creationDate ?? Date(),
                    latitude: asset.location?.coordinate.latitude,
                    longitude: asset.location?.coordinate.longitude,
                    horizontalAccuracy: asset.location?.horizontalAccuracy,
                    rawPixelWidth: asset.pixelWidth,
                    rawPixelHeight: asset.pixelHeight
                )
            }

            let outcomes = await extractBatch(
                snapshots: snapshots,
                allowNetworkAccess: allowNetwork
            )

            var allSpecimens = fetchAllSpecimens()
            var expandedSpecimenIDs = Set<UUID>()
            var newlyCreatedSpecimens: [Specimen] = []

            for (index, snapshot) in snapshots.enumerated() {
                let outcome = outcomes[index]
                let orientedW = outcome?.exif?.orientedPixelWidth ?? snapshot.rawPixelWidth
                let orientedH = outcome?.exif?.orientedPixelHeight ?? snapshot.rawPixelHeight

                let capture = Capture(
                    localIdentifier: snapshot.localIdentifier,
                    cloudIdentifier: snapshot.cloudIdentifier,
                    originalFilename: snapshot.originalFilename,
                    creationDate: snapshot.creationDate,
                    latitude: snapshot.latitude,
                    longitude: snapshot.longitude,
                    horizontalAccuracy: snapshot.horizontalAccuracy,
                    orientedPixelWidth: orientedW,
                    orientedPixelHeight: orientedH,
                    exifStatus: outcome?.status ?? .pending,
                    missingFromPhotos: false,
                    cameraModel: outcome?.exif?.cameraModel,
                    lensModel: outcome?.exif?.lensModel,
                    focalLengthMm: outcome?.exif?.focalLengthMm,
                    focalLength35mm: outcome?.exif?.focalLength35mm,
                    digitalZoomRatio: outcome?.exif?.digitalZoomRatio,
                    exposureTime: outcome?.exif?.exposureTime,
                    fNumber: outcome?.exif?.fNumber,
                    iso: outcome?.exif?.iso,
                    colorProfileName: outcome?.exif?.colorProfileName,
                    cameraProfile: outcome?.exif?.profile ?? .other
                )
                modelContext.insert(capture)

                if let targetSpecimen = findMatchingUnlockedSpecimen(
                    for: capture,
                    in: allSpecimens
                ) {
                    capture.specimen = targetSpecimen
                    targetSpecimen.captures.append(capture)
                    if targetSpecimen.heroCaptureId == nil {
                        targetSpecimen.heroCaptureId = capture.localIdentifier
                    }
                    expandedSpecimenIDs.insert(targetSpecimen.id)
                } else {
                    let initialCrop = NormalizedRect.centeredAspectCrop(
                        imageWidth: Double(max(orientedW, 1)),
                        imageHeight: Double(max(orientedH, 1)),
                        aspectRatio: .fourByFive
                    )
                    let newSpecimen = Specimen(
                        status: .inbox,
                        capturedAt: capture.creationDate,
                        heroCaptureId: capture.localIdentifier,
                        cropX: initialCrop.x,
                        cropY: initialCrop.y,
                        cropWidth: initialCrop.width,
                        cropHeight: initialCrop.height,
                        rotationDegrees: 0.0,
                        aspectRatio: .fourByFive
                    )
                    if let geo = geoResolver?.resolve(
                        latitude: capture.latitude,
                        longitude: capture.longitude
                    ) {
                        newSpecimen.applyGeoResolution(geo)
                    }
                    modelContext.insert(newSpecimen)
                    capture.specimen = newSpecimen
                    newSpecimen.captures.append(capture)
                    allSpecimens.append(newSpecimen)
                    newlyCreatedSpecimens.append(newSpecimen)
                }
            }

            // Pick best optical hero in bursts when unlocked specimens received multiple captures.
            for id in expandedSpecimenIDs {
                if let specimen = allSpecimens.first(where: { $0.id == id }),
                   !specimen.clusterLocked,
                   specimen.captures.count > 1,
                   let best = Self.selectBestOpticalCapture(in: specimen, floorPx: resolutionFloorPx),
                   specimen.heroCaptureId != best.localIdentifier {
                    specimen.heroCaptureId = best.localIdentifier
                    let centered = NormalizedRect.centeredAspectCrop(
                        imageWidth: Double(max(best.orientedPixelWidth, 1)),
                        imageHeight: Double(max(best.orientedPixelHeight, 1)),
                        aspectRatio: .fourByFive
                    )
                    specimen.framing = FramingState(
                        crop: centered,
                        rotationDegrees: 0.0,
                        aspectRatio: .fourByFive
                    )
                    newlyCreatedSpecimens.append(specimen)
                }
            }

            // Run fast Vision saliency auto-crop on new local arrivals so unique bikes publish framed.
            if !newlyCreatedSpecimens.isEmpty && newlyCreatedSpecimens.count <= 25 {
                for specimen in newlyCreatedSpecimens {
                    guard let hero = specimen.heroCapture,
                          !hero.missingFromPhotos,
                          let img = await imageLoader.loadImage(
                              localIdentifier: hero.localIdentifier,
                              targetLongEdge: 512,
                              allowNetworkAccess: false
                          ),
                          let saliencyCrop = OnDeviceBagMLService.suggestSaliencyCrop(for: img) else {
                        continue
                    }
                    specimen.framing = FramingState(
                        crop: saliencyCrop,
                        rotationDegrees: specimen.rotationDegrees,
                        aspectRatio: .fourByFive
                    )
                }
            }
        }

        persistAndBackup()
        lastSyncSummary = "Synced \(albumAssets.count) photos (\(unseenAssets.count) new, \(retryTargets.count) retried)."
        syncGeneration += 1
        Self.logger.info("Album sync completed: \(self.lastSyncSummary ?? "", privacy: .public)")
        writeStatusSnapshot()
        if enableBagML && !isScanningBagML && (!unseenAssets.isEmpty || hasUnscannedBagMLSpecimens()) {
            scanAllForBagML(publishOnCompletion: true)
        }
    }

    // MARK: - Helpers

    func extractBatch(
        snapshots: [IngestAssetSnapshot],
        allowNetworkAccess: Bool
    ) async -> [Int: ExifExtractionOutcome] {
        var results: [Int: ExifExtractionOutcome] = [:]
        await withTaskGroup(of: (Int, ExifExtractionOutcome).self) { group in
            var nextIndex = 0
            for _ in 0..<min(Self.maxConcurrentExif, snapshots.count) {
                let idx = nextIndex
                nextIndex += 1
                let item = snapshots[idx]
                group.addTask {
                    let outcome = await ExifExtractor.extract(
                        localIdentifier: item.localIdentifier,
                        fallbackPixelWidth: item.rawPixelWidth,
                        fallbackPixelHeight: item.rawPixelHeight,
                        allowNetworkAccess: allowNetworkAccess
                    )
                    return (idx, outcome)
                }
            }

            while let (idx, outcome) = await group.next() {
                results[idx] = outcome
                progressCompleted += 1

                if nextIndex < snapshots.count {
                    let nextItem = snapshots[nextIndex]
                    let assignedIdx = nextIndex
                    nextIndex += 1
                    group.addTask {
                        let outcome = await ExifExtractor.extract(
                            localIdentifier: nextItem.localIdentifier,
                            fallbackPixelWidth: nextItem.rawPixelWidth,
                            fallbackPixelHeight: nextItem.rawPixelHeight,
                            allowNetworkAccess: allowNetworkAccess
                        )
                        return (assignedIdx, outcome)
                    }
                }
            }
        }
        return results
    }

    func applyOutcome(_ outcome: ExifExtractionOutcome, to capture: Capture) {
        capture.exifStatus = outcome.status
        if let exif = outcome.exif {
            capture.orientedPixelWidth = exif.orientedPixelWidth
            capture.orientedPixelHeight = exif.orientedPixelHeight
            capture.cameraModel = exif.cameraModel
            capture.lensModel = exif.lensModel
            capture.focalLengthMm = exif.focalLengthMm
            capture.focalLength35mm = exif.focalLength35mm
            capture.digitalZoomRatio = exif.digitalZoomRatio
            capture.exposureTime = exif.exposureTime
            capture.fNumber = exif.fNumber
            capture.iso = exif.iso
            capture.colorProfileName = exif.colorProfileName
            capture.cameraProfile = exif.profile
        }
    }

    func findMatchingUnlockedSpecimen(
        for capture: Capture,
        in specimens: [Specimen]
    ) -> Specimen? {
        let config = ClusterConfig(
            maxTimeDelta: maxTimeDelta,
            maxDistanceMeters: maxDistanceMeters,
            missingGPSTimeDelta: missingGPSTimeDelta
        )
        let anchors: [ClusterPoint?] = specimens.map { specimen in
            guard !specimen.clusterLocked, let anchor = specimen.anchorCapture else { return nil }
            return anchor.clusterPoint
        }
        return ClusterEngine.matchingAnchorIndex(
            for: capture.clusterPoint,
            anchors: anchors,
            config: config
        ).map { specimens[$0] }
    }

    func fetchAlbum(named title: String) -> PHAssetCollection? {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )
        var exactMatch: PHAssetCollection?
        var caseInsensitiveMatch: PHAssetCollection?
        collections.enumerateObjects { collection, _, stop in
            guard let albumName = collection.localizedTitle else { return }
            if albumName == title {
                exactMatch = collection
                stop.pointee = true
            } else if albumName.caseInsensitiveCompare(title) == .orderedSame {
                caseInsensitiveMatch = collection
            }
        }
        return exactMatch ?? caseInsensitiveMatch
    }

    func fetchAllSpecimens() -> [Specimen] {
        let descriptor = FetchDescriptor<Specimen>(
            sortBy: [SortDescriptor(\.capturedAt, order: .forward)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    func fetchSpecimen(id: UUID) -> Specimen? {
        let descriptor = FetchDescriptor<Specimen>(
            predicate: #Predicate<Specimen> { $0.id == id }
        )
        return (try? modelContext.fetch(descriptor))?.first
    }
}
