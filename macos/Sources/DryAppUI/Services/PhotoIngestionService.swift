import CoreLocation
import DryCore
import Foundation
import Observation
import os
import Photos
import SwiftData

/// Live diagnostic status snapshot written for local inspection and CLI monitoring.
public struct DryAppStatusSnapshot: Codable, Equatable, Sendable {
    public let updatedAt: Date
    public let pid: Int32
    public let isAuthorized: Bool
    public let albumTitle: String
    public let totalSpecimens: Int
    public let liveSpecimens: Int
    public let excludedSpecimens: Int
    public let scannedMLCount: Int
    public let unscannedMLCount: Int
    public let isScanningBagML: Bool
    public let bagMLProgressCompleted: Int
    public let bagMLProgressTotal: Int
    public let handLabeledOriginCount: Int
    public let distinctBrandsTrained: Int
    public let modelClassifiedOriginCount: Int
    public let isSyncing: Bool
    public let lastSyncSummary: String?
    public let livePublishStatus: String
    public let lastPublishedAt: Date?
    public let errorMessage: String?
    public let bagMLError: String?
    public let livePublishError: String?

    public init(
        updatedAt: Date,
        pid: Int32,
        isAuthorized: Bool,
        albumTitle: String,
        totalSpecimens: Int,
        liveSpecimens: Int,
        excludedSpecimens: Int,
        scannedMLCount: Int,
        unscannedMLCount: Int,
        isScanningBagML: Bool,
        bagMLProgressCompleted: Int,
        bagMLProgressTotal: Int,
        handLabeledOriginCount: Int,
        distinctBrandsTrained: Int,
        modelClassifiedOriginCount: Int,
        isSyncing: Bool,
        lastSyncSummary: String?,
        livePublishStatus: String,
        lastPublishedAt: Date?,
        errorMessage: String?,
        bagMLError: String?,
        livePublishError: String?
    ) {
        self.updatedAt = updatedAt
        self.pid = pid
        self.isAuthorized = isAuthorized
        self.albumTitle = albumTitle
        self.totalSpecimens = totalSpecimens
        self.liveSpecimens = liveSpecimens
        self.excludedSpecimens = excludedSpecimens
        self.scannedMLCount = scannedMLCount
        self.unscannedMLCount = unscannedMLCount
        self.isScanningBagML = isScanningBagML
        self.bagMLProgressCompleted = bagMLProgressCompleted
        self.bagMLProgressTotal = bagMLProgressTotal
        self.handLabeledOriginCount = handLabeledOriginCount
        self.distinctBrandsTrained = distinctBrandsTrained
        self.modelClassifiedOriginCount = modelClassifiedOriginCount
        self.isSyncing = isSyncing
        self.lastSyncSummary = lastSyncSummary
        self.livePublishStatus = livePublishStatus
        self.lastPublishedAt = lastPublishedAt
        self.errorMessage = errorMessage
        self.bagMLError = bagMLError
        self.livePublishError = livePublishError
    }
}

/// Non-actor observer bridge forwarding PhotoKit library notifications safely.
private final class PhotoLibraryChangeBridge: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private let onLibraryChange: @Sendable () -> Void

    init(onLibraryChange: @escaping @Sendable () -> Void) {
        self.onLibraryChange = onLibraryChange
        super.init()
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onLibraryChange()
    }
}

private struct IngestAssetSnapshot: Sendable {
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

private struct UndoSnapshot {
    let specimenID: UUID
    let statusRaw: String
    let heroCaptureId: String?
    let slug: String?
    let curatedAt: Date?
    let cropX: Double
    let cropY: Double
    let cropWidth: Double
    let cropHeight: Double
    let rotationDegrees: Double
    let aspectRatioRaw: String
    let bikeBrand: String?
    let bagOrigin: String?
    let bagType: String?
    let bagColor: String?
    let integrityRaw: String?
    let bikeStateRaw: String?
    let saddleFacingRaw: String?
    let pendingSuggestionJSON: Data?
    let wasAutoAcceptedBagOrigin: Bool
}

private struct UndoBatch {
    let description: String
    let snapshots: [UndoSnapshot]
}

private struct BagMLRecomputeInput: Sendable {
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

private struct BagMLRecomputeOutput: Sendable {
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

/// Coordinates PhotoKit sync, clustering, GeoJSON lookup, Triage mutations, and backups.
@MainActor
@Observable
public final class PhotoIngestionService {
    private enum DefaultsKey {
        static let albumTitle = "dry.albumTitle"
        static let maxTimeDelta = "dry.maxTimeDelta"
        static let maxDistanceMeters = "dry.maxDistanceMeters"
        static let missingGPSTimeDelta = "dry.missingGPSTimeDelta"
        static let resolutionFloorPx = "dry.resolutionFloorPx"
        static let allowNetworkDownload = "dry.allowNetworkDownload"
        static let aiProvider = "dry.aiProvider"
        static let aiModelId = "dry.aiModelId"
        static let livePublishEnabled = "dry.livePublishEnabled"
        static let livePublishEndpoint = "dry.livePublishEndpoint"
        static let livePublishGPSPolicy = "dry.livePublishGPSPolicy"
        static let bagMLAutoAcceptThreshold = "dry.bagMLAutoAcceptThreshold"
        static let bagMLAutoAcceptedIDs = "dry.bagMLAutoAcceptedIDs"
        static let dismissedDuplicatePairs = "dry.dismissedDuplicatePairs"
    }

    public static let defaultLiveEndpoint = "https://dry.michellzappa.com"
    private static let maxConcurrentExif = 4
    private static let logger = Logger(subsystem: "com.centaurlabs.dry", category: "app")

    public static func defaultStatusSnapshotURL() -> URL {
        DryModelContainer.appSupportDirectory()
            .appendingPathComponent("app-status.json")
    }

    private static var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    public let modelContext: ModelContext
    public let geoResolver: AmsterdamGeoResolver?
    public let taxonomy: TaxonomyCatalog
    public let backupService: LibraryBackupService
    public let imageLoader: PhotoImageLoader
    public let visionService: VisionSuggestionService
    public let livePublishService: LivePublishService
    public let bagMLService: OnDeviceBagMLService
    private let enableLivePublish: Bool
    private let enableBagML: Bool
    private let defaults: UserDefaults
    private let livePublishDebounceDuration: Duration
    private let recomputeDebounceDuration: Duration
    private let backupDebounceDuration: Duration
    private let publishTokenProvider: () -> String?
    private let statusSnapshotURL: URL?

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
    public var aiProvider: AIProviderKind {
        didSet { defaults.set(aiProvider.rawValue, forKey: DefaultsKey.aiProvider) }
    }
    public var aiModelId: String {
        didSet { defaults.set(aiModelId, forKey: DefaultsKey.aiModelId) }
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
    public var isRequestingSuggestion: Bool = false
    public var progressCompleted: Int = 0
    public var progressTotal: Int = 0
    public var lastSyncSummary: String?
    public var errorMessage: String?
    public var suggestionError: String?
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
    public private(set) var bagMLVersion: Int = 0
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
    public private(set) var autoAcceptedBagOriginIDs: Set<UUID> = [] {
        didSet {
            defaults.set(autoAcceptedBagOriginIDs.map(\.uuidString).sorted(), forKey: DefaultsKey.bagMLAutoAcceptedIDs)
        }
    }
    public private(set) var dismissedDuplicatePairKeys: Set<String> = [] {
        didSet {
            defaults.set(Array(dismissedDuplicatePairKeys).sorted(), forKey: DefaultsKey.dismissedDuplicatePairs)
        }
    }
    /// The previous Bag Origin of every Specimen in the last auto-accept, for one-step undo.
    public private(set) var lastAutoAcceptBatch: [UUID: String?] = [:]

    private var undoStack: [UndoBatch] = []
    private var redoStack: [UndoBatch] = []
    private var observerBridge: PhotoLibraryChangeBridge?
    private var livePublishDebounceTask: Task<Void, Never>?
    private var bagMLRecomputeTask: Task<Void, Never>?
    private var bagMLRecomputeGeneration: Int = 0
    private var backupDebounceTask: Task<Void, Never>?
    private var lastEmbeddingRecordsKey: String = ""
    private var lastDuplicatesKey: String = ""
    private var bagMLScanTask: Task<Void, Never>?
    private var needsFollowUpLivePublish: Bool = false
    private var pendingForceFullLivePublish: Bool = false

    public init(
        modelContext: ModelContext,
        backupService: LibraryBackupService = LibraryBackupService(),
        imageLoader: PhotoImageLoader = PhotoImageLoader(),
        visionService: VisionSuggestionService = VisionSuggestionService(),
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
        self.visionService = visionService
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

        let savedProvider = defaults.string(forKey: DefaultsKey.aiProvider).flatMap(AIProviderKind.init(rawValue:)) ?? .anthropic
        self.aiProvider = savedProvider
        let savedModel = defaults.string(forKey: DefaultsKey.aiModelId)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.aiModelId = (savedModel?.isEmpty == false) ? savedModel! : savedProvider.defaultModel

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

    public func stopObserving() {
        if let bridge = observerBridge {
            PHPhotoLibrary.shared().unregisterChangeObserver(bridge)
            observerBridge = nil
        }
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

    public func requestAccessAndSync() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        guard isAuthorized else {
            errorMessage = "Photo Library access is required to read the \(albumTitle) album."
            Self.logger.error("Photos authorization denied (status=\(status.rawValue, privacy: .public))")
            writeStatusSnapshot()
            return
        }
        Self.logger.info("Photos authorization granted")
        refreshAvailableAlbums()
        await syncAlbum(retryPendingExif: true)
        if enableBagML && !isScanningBagML {
            scanAllForBagML(publishOnCompletion: true)
        }
        writeStatusSnapshot()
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
                    assetCount: count,
                    isSmartRecents: false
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

    // MARK: - Triage Mutations & Undo

    public func selectHero(captureId: String, for specimen: Specimen) {
        guard specimen.heroCaptureId != captureId else { return }
        recordUndo("Pick Hero Capture", for: specimen)
        specimen.heroCaptureId = captureId
        if let hero = specimen.heroCapture {
            let centered = NormalizedRect.centeredAspectCrop(
                imageWidth: Double(max(hero.orientedPixelWidth, 1)),
                imageHeight: Double(max(hero.orientedPixelHeight, 1)),
                aspectRatio: .fourByFive
            )
            specimen.framing = FramingState(
                crop: centered,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: .fourByFive
            )
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func updateFraming(_ framing: FramingState, for specimen: Specimen, recordUndoEntry: Bool = true) {
        let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
        let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
        let lockedCrop = framing.crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
        let locked = FramingState(
            crop: lockedCrop,
            rotationDegrees: framing.rotationDegrees,
            aspectRatio: .fourByFive
        )
        guard specimen.framing != locked else { return }
        if recordUndoEntry {
            recordUndo("Adjust Framing", for: specimen)
        }
        specimen.framing = locked
        persistAndBackup()
        syncGeneration += 1
    }

    public func resetFraming(for specimen: Specimen) {
        guard let hero = specimen.heroCapture else { return }
        recordUndo("Reset Framing", for: specimen)
        let centered = NormalizedRect.centeredAspectCrop(
            imageWidth: Double(max(hero.orientedPixelWidth, 1)),
            imageHeight: Double(max(hero.orientedPixelHeight, 1)),
            aspectRatio: .fourByFive
        )
        specimen.framing = FramingState(
            crop: centered,
            rotationDegrees: 0.0,
            aspectRatio: .fourByFive
        )
        persistAndBackup()
        syncGeneration += 1
    }

    public func effectiveTags(for specimen: Specimen) -> EffectiveSpecimenTags {
        WebPlateBuilder.resolveEffectiveTags(
            specimen: specimen,
            prediction: bagMLPredictions[specimen.id],
            colorPrediction: bagMLColorPredictions[specimen.id],
            bikeBrandPrediction: bagMLBikeBrandPredictions[specimen.id],
            bikeBrandConfidence: bagMLBikeBrandDetails[specimen.id]?.confidence,
            ocrTokens: bagMLOCRTokens[specimen.id] ?? [],
            isAutoAcceptedOrigin: autoAcceptedBagOriginIDs.contains(specimen.id)
        )
    }

    public func setStatus(_ status: SpecimenStatus, for specimen: Specimen) {
        setStatus(status, for: [specimen])
    }

    public func setStatus(_ status: SpecimenStatus, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter { $0.status != status }
        guard !targets.isEmpty else { return }

        recordUndo("Set Status \(status.displayLabel)", for: targets)
        let now = Date()
        var existingSlugs = (status == .curated) ? Set(fetchAllSpecimens().compactMap(\.slug)) : []
        for specimen in targets {
            specimen.status = status
            if status == .curated {
                if specimen.slug == nil {
                    let allocated = SlugAllocator.nextSlug(existingSlugs: existingSlugs)
                    existingSlugs.insert(allocated)
                    specimen.slug = allocated
                }
                if specimen.curatedAt == nil {
                    specimen.curatedAt = now
                }
            }
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func setBagOrigin(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagOrigin) != normalized || autoAcceptedBagOriginIDs.contains($0.id)
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Origin" : "Set Bag Origin", for: targets)
        for specimen in targets {
            specimen.bagOrigin = normalized
            autoAcceptedBagOriginIDs.remove(specimen.id)
        }
        persistAndBackup()
        syncGeneration += 1
        guard enableBagML else { return }

        scheduleBagMLRecompute()
        if targets.count == 1, let single = targets.first {
            Task { @MainActor [weak self] in
                await self?.ensureBagMLPrediction(for: single)
            }
        }
    }

    public func setBagColor(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagColor) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Color" : "Set Bag Color", for: targets)
        for specimen in targets {
            specimen.bagColor = normalized
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func setBagType(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagType) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Type" : "Set Bag Type", for: targets)
        for specimen in targets {
            specimen.bagType = normalized
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setIntegrity(_ value: BagIntegrity?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.integrity != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Integrity" : "Set Integrity", for: targets)
        for specimen in targets {
            specimen.integrity = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setBikeState(_ value: BikeState?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.bikeState != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Bike State" : "Set Bike State", for: targets)
        for specimen in targets {
            specimen.bikeState = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setSaddleFacing(_ value: SaddleFacing?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.saddleFacing != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Saddle Facing" : "Set Saddle Facing", for: targets)
        for specimen in targets {
            specimen.saddleFacing = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setBikeBrand(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bikeBrand) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bike Brand" : "Set Bike Brand", for: targets)
        for specimen in targets {
            specimen.bikeBrand = normalized
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    @discardableResult
    public func confirmModelTags(for specimens: [Specimen], fields: ConfirmMLFields = .all) -> Int {
        var planned: [(
            specimen: Specimen,
            tags: EffectiveSpecimenTags,
            confirmOrigin: Bool,
            confirmColor: Bool,
            confirmBrand: Bool
        )] = []

        for specimen in uniqueSpecimens(specimens) {
            let tags = effectiveTags(for: specimen)
            let confirmOrigin = fields.contains(.bagOrigin)
                && tags.bagOriginSource == .model
                && normalizedOptional(tags.bagOrigin) != nil
            let confirmColor = fields.contains(.bagColor)
                && tags.bagColorSource == .model
                && normalizedOptional(tags.bagColor) != nil
            let confirmBrand = fields.contains(.bikeBrand)
                && tags.bikeBrandSource == .model
                && normalizedOptional(tags.bikeBrand) != nil

            if confirmOrigin || confirmColor || confirmBrand {
                planned.append((specimen, tags, confirmOrigin, confirmColor, confirmBrand))
            }
        }

        guard !planned.isEmpty else { return 0 }

        recordUndo("Confirm ML Tags", for: planned.map(\.specimen))
        for item in planned {
            if item.confirmOrigin, let origin = normalizedOptional(item.tags.bagOrigin) {
                item.specimen.bagOrigin = origin
                autoAcceptedBagOriginIDs.remove(item.specimen.id)
            }
            if item.confirmColor, let color = normalizedOptional(item.tags.bagColor) {
                item.specimen.bagColor = color
            }
            if item.confirmBrand, let brand = normalizedOptional(item.tags.bikeBrand) {
                item.specimen.bikeBrand = brand
            }
        }

        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
        return planned.count
    }

    private func normalizedOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func uniqueSpecimens(_ specimens: [Specimen]) -> [Specimen] {
        var seen = Set<UUID>()
        var result: [Specimen] = []
        result.reserveCapacity(specimens.count)
        for specimen in specimens {
            if seen.insert(specimen.id).inserted {
                result.append(specimen)
            }
        }
        return result
    }

    public func setNeighborhoodOverride(_ value: String?, for specimen: Specimen) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        specimen.neighborhoodOverride = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if specimen.neighborhoodOverride != nil {
            specimen.geoStatus = .manualOverride
        } else if let anchor = specimen.anchorCapture,
                  let geo = geoResolver?.resolve(latitude: anchor.latitude, longitude: anchor.longitude) {
            specimen.applyGeoResolution(geo)
        }
        persistAndBackup()
        syncGeneration += 1
    }

    @discardableResult
    public func splitCapture(_ capture: Capture, from specimen: Specimen) -> Specimen? {
        guard specimen.captures.count > 1 else { return nil }

        specimen.captures.removeAll { $0.localIdentifier == capture.localIdentifier }
        specimen.clusterLocked = true
        if specimen.heroCaptureId == capture.localIdentifier {
            specimen.heroCaptureId = specimen.sortedCaptures.first?.localIdentifier
        }
        if let earliest = specimen.sortedCaptures.first?.creationDate {
            specimen.capturedAt = earliest
        }

        let initialCrop = NormalizedRect.centeredAspectCrop(
            imageWidth: Double(max(capture.orientedPixelWidth, 1)),
            imageHeight: Double(max(capture.orientedPixelHeight, 1)),
            aspectRatio: .fourByFive
        )
        let splitSpecimen = Specimen(
            status: .inbox,
            capturedAt: capture.creationDate,
            heroCaptureId: capture.localIdentifier,
            clusterLocked: true,
            cropX: initialCrop.x,
            cropY: initialCrop.y,
            cropWidth: initialCrop.width,
            cropHeight: initialCrop.height,
            rotationDegrees: 0.0,
            aspectRatio: .fourByFive
        )
        if let geo = geoResolver?.resolve(latitude: capture.latitude, longitude: capture.longitude) {
            splitSpecimen.applyGeoResolution(geo)
        }

        modelContext.insert(splitSpecimen)
        capture.specimen = splitSpecimen
        splitSpecimen.captures.append(capture)

        // Clear undo snapshots tied to mutated cluster topology.
        undoStack.removeAll()
        redoStack.removeAll()

        persistAndBackup()
        syncGeneration += 1
        return splitSpecimen
    }

    public func mergeSpecimen(_ source: Specimen, into target: Specimen) {
        guard source.id != target.id else { return }

        let movingCaptures = source.captures
        source.captures.removeAll()

        for capture in movingCaptures {
            capture.specimen = target
            if !target.captures.contains(where: { $0.localIdentifier == capture.localIdentifier }) {
                target.captures.append(capture)
            }
        }

        target.clusterLocked = true
        if let earliest = target.sortedCaptures.first?.creationDate {
            target.capturedAt = earliest
        }
        if target.heroCaptureId == nil {
            target.heroCaptureId = target.sortedCaptures.first?.localIdentifier
        }

        // Persist capture reassignment before deleting empty source (.nullify safe).
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Merge save failed: \(error.localizedDescription)"
            return
        }

        modelContext.delete(source)
        undoStack.removeAll()
        redoStack.removeAll()

        persistAndBackup()
        syncGeneration += 1
    }

    public func undo() {
        guard let batch = undoStack.popLast() else { return }
        var redoSnapshots: [UndoSnapshot] = []
        redoSnapshots.reserveCapacity(batch.snapshots.count)
        for snapshot in batch.snapshots {
            guard let specimen = fetchSpecimen(id: snapshot.specimenID) else { continue }
            redoSnapshots.append(makeSnapshot(from: specimen))
            applySnapshot(snapshot, to: specimen)
        }
        if !redoSnapshots.isEmpty {
            redoStack.append(UndoBatch(description: batch.description, snapshots: redoSnapshots))
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func redo() {
        guard let batch = redoStack.popLast() else { return }
        var undoSnapshots: [UndoSnapshot] = []
        undoSnapshots.reserveCapacity(batch.snapshots.count)
        for snapshot in batch.snapshots {
            guard let specimen = fetchSpecimen(id: snapshot.specimenID) else { continue }
            undoSnapshots.append(makeSnapshot(from: specimen))
            applySnapshot(snapshot, to: specimen)
        }
        if !undoSnapshots.isEmpty {
            undoStack.append(UndoBatch(description: batch.description, snapshots: undoSnapshots))
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func saveAndBackup() {
        backupDebounceTask?.cancel()
        backupDebounceTask = nil
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
        writeBackupAndStatusNow()
        scheduleLivePublish()
    }

    public func customValues(for keyPath: KeyPath<Specimen, String?>) -> [String] {
        let specimens = fetchAllSpecimens()
        return specimens.compactMap { $0[keyPath: keyPath] }
    }

    public func refreshGeoForAllSpecimens() {
        guard let geoResolver else { return }
        let specimens = fetchAllSpecimens()
        for specimen in specimens where specimen.geoStatus != .manualOverride {
            if let anchor = specimen.anchorCapture {
                specimen.applyGeoResolution(
                    geoResolver.resolve(latitude: anchor.latitude, longitude: anchor.longitude)
                )
            }
        }
        persistAndBackup()
        syncGeneration += 1
    }

    // MARK: - Optional On-Demand AI Suggestions

    public func pendingSuggestion(for specimen: Specimen) -> TriageSuggestion? {
        guard let data = specimen.pendingSuggestionJSON else { return nil }
        return try? JSONDecoder().decode(TriageSuggestion.self, from: data)
    }

    public func requestSuggestion(for specimen: Specimen) async {
        guard !isRequestingSuggestion else { return }
        suggestionError = nil

        guard let apiKey = KeychainStore.loadAPIKey(for: aiProvider) else {
            suggestionError = VisionSuggestionError.missingAPIKey(aiProvider).localizedDescription
            return
        }
        guard let heroID = specimen.heroCapture?.localIdentifier else {
            suggestionError = VisionSuggestionError.missingHeroImage.localizedDescription
            return
        }

        isRequestingSuggestion = true
        defer { isRequestingSuggestion = false }

        guard let image = await imageLoader.loadImage(
            localIdentifier: heroID,
            targetLongEdge: 1024,
            allowNetworkAccess: allowNetworkDownload
        ) else {
            suggestionError = VisionSuggestionError.missingHeroImage.localizedDescription
            return
        }

        do {
            let suggestion = try await visionService.suggest(
                sourceImage: image,
                taxonomy: taxonomy,
                provider: aiProvider,
                modelId: aiModelId,
                apiKey: apiKey
            )
            specimen.pendingSuggestionJSON = try JSONEncoder().encode(suggestion)
            persistAndBackup()
            syncGeneration += 1
        } catch {
            suggestionError = error.localizedDescription
        }
    }

    public func acceptAllSuggestions(for specimen: Specimen) {
        guard let suggestion = pendingSuggestion(for: specimen) else { return }
        recordUndo("Accept AI Suggestions", for: specimen)

        if let crop = suggestion.crop {
            let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
            let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
            let lockedCrop = crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
            specimen.framing = FramingState(
                crop: lockedCrop,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: .fourByFive
            )
        }
        if isBlank(specimen.bikeBrand), let value = suggestion.bikeBrand {
            specimen.bikeBrand = value
        }
        if isBlank(specimen.bagOrigin), let value = suggestion.bagOrigin {
            specimen.bagOrigin = value
        }
        if isBlank(specimen.bagType), let value = suggestion.bagType {
            specimen.bagType = value
        }
        if isBlank(specimen.bagColor), let value = suggestion.bagColor {
            specimen.bagColor = value
        }
        if specimen.integrity == nil, let value = suggestion.integrity {
            specimen.integrity = value
        }

        specimen.pendingSuggestionJSON = nil
        persistAndBackup()
        if enableBagML && specimen.bagOrigin != nil {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func acceptSuggestedCrop(for specimen: Specimen) {
        guard let suggestion = pendingSuggestion(for: specimen), let crop = suggestion.crop else { return }
        recordUndo("Accept AI Crop", for: specimen)
        let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
        let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
        let lockedCrop = crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
        specimen.framing = FramingState(
            crop: lockedCrop,
            rotationDegrees: specimen.rotationDegrees,
            aspectRatio: .fourByFive
        )
        let updated = TriageSuggestion(
            crop: nil,
            bikeBrand: suggestion.bikeBrand,
            bagOrigin: suggestion.bagOrigin,
            bagType: suggestion.bagType,
            bagColor: suggestion.bagColor,
            integrity: suggestion.integrity,
            confidenceByField: suggestion.confidenceByField,
            modelId: suggestion.modelId,
            generatedAt: suggestion.generatedAt
        )
        specimen.pendingSuggestionJSON = try? JSONEncoder().encode(updated)
        persistAndBackup()
        syncGeneration += 1
    }

    public func acceptSuggestedTag(_ field: String, for specimen: Specimen) {
        guard let suggestion = pendingSuggestion(for: specimen) else { return }
        recordUndo("Accept AI Tag", for: specimen)

        switch field {
        case "bikeBrand":
            if isBlank(specimen.bikeBrand) { specimen.bikeBrand = suggestion.bikeBrand }
        case "bagOrigin":
            if isBlank(specimen.bagOrigin) { specimen.bagOrigin = suggestion.bagOrigin }
        case "bagType":
            if isBlank(specimen.bagType) { specimen.bagType = suggestion.bagType }
        case "bagColor":
            if isBlank(specimen.bagColor) { specimen.bagColor = suggestion.bagColor }
        case "integrity":
            if specimen.integrity == nil { specimen.integrity = suggestion.integrity }
        default:
            break
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func dismissSuggestion(for specimen: Specimen) {
        guard specimen.pendingSuggestionJSON != nil else { return }
        recordUndo("Dismiss AI Suggestion", for: specimen)
        specimen.pendingSuggestionJSON = nil
        suggestionError = nil
        persistAndBackup()
        syncGeneration += 1
    }

    private func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    // MARK: - Helpers

    private func extractBatch(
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

    private func applyOutcome(_ outcome: ExifExtractionOutcome, to capture: Capture) {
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

    private func findMatchingUnlockedSpecimen(
        for capture: Capture,
        in specimens: [Specimen]
    ) -> Specimen? {
        for specimen in specimens.reversed() {
            guard !specimen.clusterLocked else { continue }
            guard let anchor = specimen.anchorCapture else { continue }

            let timeDelta = abs(capture.creationDate.timeIntervalSince(anchor.creationDate))
            if timeDelta > maxTimeDelta {
                continue
            }

            if let capLoc = capture.clLocation, let ancLoc = anchor.clLocation {
                if capLoc.distance(from: ancLoc) <= maxDistanceMeters {
                    return specimen
                }
            } else if timeDelta <= missingGPSTimeDelta {
                return specimen
            }
        }
        return nil
    }

    private func fetchAlbum(named title: String) -> PHAssetCollection? {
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

    private func fetchAllSpecimens() -> [Specimen] {
        let descriptor = FetchDescriptor<Specimen>(
            sortBy: [SortDescriptor(\.capturedAt, order: .forward)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func fetchSpecimen(id: UUID) -> Specimen? {
        let descriptor = FetchDescriptor<Specimen>(
            predicate: #Predicate<Specimen> { $0.id == id }
        )
        return (try? modelContext.fetch(descriptor))?.first
    }

    private func recordUndo(_ description: String, for specimen: Specimen) {
        recordUndo(description, for: [specimen])
    }

    private func recordUndo(_ description: String, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens)
        guard !targets.isEmpty else { return }
        let snapshots = targets.map { makeSnapshot(from: $0) }
        undoStack.append(UndoBatch(description: description, snapshots: snapshots))
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func makeSnapshot(from specimen: Specimen) -> UndoSnapshot {
        UndoSnapshot(
            specimenID: specimen.id,
            statusRaw: specimen.statusRaw,
            heroCaptureId: specimen.heroCaptureId,
            slug: specimen.slug,
            curatedAt: specimen.curatedAt,
            cropX: specimen.cropX,
            cropY: specimen.cropY,
            cropWidth: specimen.cropWidth,
            cropHeight: specimen.cropHeight,
            rotationDegrees: specimen.rotationDegrees,
            aspectRatioRaw: specimen.aspectRatioRaw,
            bikeBrand: specimen.bikeBrand,
            bagOrigin: specimen.bagOrigin,
            bagType: specimen.bagType,
            bagColor: specimen.bagColor,
            integrityRaw: specimen.integrityRaw,
            bikeStateRaw: specimen.bikeStateRaw,
            saddleFacingRaw: specimen.saddleFacingRaw,
            pendingSuggestionJSON: specimen.pendingSuggestionJSON,
            wasAutoAcceptedBagOrigin: autoAcceptedBagOriginIDs.contains(specimen.id)
        )
    }

    private func applySnapshot(_ snapshot: UndoSnapshot, to specimen: Specimen) {
        specimen.statusRaw = snapshot.statusRaw
        specimen.heroCaptureId = snapshot.heroCaptureId
        specimen.slug = snapshot.slug
        specimen.curatedAt = snapshot.curatedAt
        specimen.cropX = snapshot.cropX
        specimen.cropY = snapshot.cropY
        specimen.cropWidth = snapshot.cropWidth
        specimen.cropHeight = snapshot.cropHeight
        specimen.rotationDegrees = snapshot.rotationDegrees
        specimen.aspectRatioRaw = snapshot.aspectRatioRaw
        specimen.bikeBrand = snapshot.bikeBrand
        specimen.bagOrigin = snapshot.bagOrigin
        specimen.bagType = snapshot.bagType
        specimen.bagColor = snapshot.bagColor
        specimen.integrityRaw = snapshot.integrityRaw
        specimen.bikeStateRaw = snapshot.bikeStateRaw
        specimen.saddleFacingRaw = snapshot.saddleFacingRaw
        specimen.pendingSuggestionJSON = snapshot.pendingSuggestionJSON
        if snapshot.wasAutoAcceptedBagOrigin {
            autoAcceptedBagOriginIDs.insert(specimen.id)
        } else {
            autoAcceptedBagOriginIDs.remove(specimen.id)
        }
    }

    // MARK: - Live Web Archive Publishing

    public func refreshLivePublishStatus() {
        guard enableLivePublish else {
            livePublishStatus = .disabled
            return
        }
        guard livePublishEnabled else {
            livePublishStatus = .disabled
            return
        }
        guard publishTokenProvider() != nil else {
            livePublishStatus = .missingToken
            return
        }
        if isLivePublishing {
            return
        }
        let state = livePublishService.loadState()
        lastLivePublishAt = state?.lastPublishedAt
        livePublishStatus = .idle(
            syncedCount: state?.uploadedBySlug.count ?? 0,
            lastPublishedAt: state?.lastPublishedAt
        )
    }

    public func scheduleLivePublish() {
        guard enableLivePublish, livePublishEnabled else { return }
        if isLivePublishing {
            needsFollowUpLivePublish = true
            return
        }
        livePublishDebounceTask?.cancel()
        let delay = livePublishDebounceDuration
        livePublishDebounceTask = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            self.livePublishDebounceTask = nil
            await self.runLivePublish(forceFullUpload: false)
        }
    }

    public func publishLiveNow(forceFullUpload: Bool = false) async {
        guard enableLivePublish else {
            livePublishStatus = .disabled
            return
        }
        if isLivePublishing {
            needsFollowUpLivePublish = true
            if forceFullUpload {
                pendingForceFullLivePublish = true
            }
            return
        }

        livePublishDebounceTask?.cancel()
        livePublishDebounceTask = nil

        await runLivePublish(forceFullUpload: forceFullUpload)
    }

    private func runLivePublish(forceFullUpload: Bool) async {
        guard enableLivePublish else {
            livePublishStatus = .disabled
            writeStatusSnapshot()
            return
        }
        if isLivePublishing {
            needsFollowUpLivePublish = true
            if forceFullUpload {
                pendingForceFullLivePublish = true
            }
            return
        }

        guard livePublishEnabled || forceFullUpload else {
            livePublishStatus = .disabled
            writeStatusSnapshot()
            return
        }
        guard let token = publishTokenProvider(), !token.isEmpty else {
            livePublishStatus = .missingToken
            if forceFullUpload {
                livePublishError = LivePublishError.missingToken.localizedDescription
            }
            writeStatusSnapshot()
            return
        }

        isLivePublishing = true
        livePublishError = nil
        livePublishStatus = .syncing(detail: "Checking changes...")
        Self.logger.info("Starting live publish (forceFull=\(forceFullUpload, privacy: .public))")
        writeStatusSnapshot()

        let allSpecimens = fetchAllSpecimens()
        let mlContext = enableBagML ? makeWebPlateMLContext(specimens: allSpecimens) : nil

        do {
            let result = try await livePublishService.publish(
                specimens: allSpecimens,
                taxonomy: taxonomy,
                geoResolver: geoResolver,
                imageLoader: imageLoader,
                endpointURL: livePublishEndpoint,
                token: token,
                gpsPolicy: livePublishGPSPolicy,
                resolutionFloorPx: resolutionFloorPx,
                allowNetworkDownload: allowNetworkDownload,
                forceFullUpload: forceFullUpload,
                includeAuto: true,
                mlContext: mlContext,
                onBeforeUpload: { [weak self] in
                    try? self?.modelContext.save()
                }
            ) { [weak self] detail in
                self?.livePublishStatus = .syncing(detail: detail)
            }

            if !result.skippedNoChanges {
                lastLivePublishAt = result.publishedAt
                // WebPlateBuilder may have allocated immutable slugs/curatedAt timestamps.
                try? modelContext.save()
            }
            livePublishStatus = .idle(
                syncedCount: result.publishedCount,
                lastPublishedAt: lastLivePublishAt ?? result.publishedAt
            )
            Self.logger.info("Live publish finished (count=\(result.publishedCount, privacy: .public), skipped=\(result.skippedNoChanges, privacy: .public))")
        } catch {
            livePublishError = error.localizedDescription
            livePublishStatus = .error(error.localizedDescription)
            Self.logger.error("Live publish failed: \(error.localizedDescription, privacy: .public)")
        }

        isLivePublishing = false
        writeStatusSnapshot()
        if needsFollowUpLivePublish {
            let followUpForce = pendingForceFullLivePublish
            needsFollowUpLivePublish = false
            pendingForceFullLivePublish = false
            await runLivePublish(forceFullUpload: followUpForce)
        }
    }

    public func testLiveConnection() async -> String {
        guard let token = publishTokenProvider(), !token.isEmpty else {
            return LivePublishError.missingToken.localizedDescription
        }
        do {
            let status = try await livePublishService.testConnection(
                endpointURL: livePublishEndpoint,
                token: token
            )
            let stamp = status.exportedAt ?? "none"
            return "Connected: \(status.count) live plates (exportedAt: \(stamp))."
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - On-Device Trainable Bag ML

    public func recomputeBagMLPredictions() {
        recomputeBagMLPredictions(includeHeavyGeometry: true)
    }

    private func recomputeBagMLPredictions(includeHeavyGeometry: Bool) {
        guard enableBagML else { return }
        let specimens = fetchAllSpecimens()
        let cached = bagMLService.allCachedRecords()
        let built = buildBagMLRecomputeInput(
            specimens: specimens,
            cached: cached,
            includeHeavyGeometry: includeHeavyGeometry
        )
        let output = Self.computeBagMLSnapshot(built.input)
        applyBagMLRecomputeOutput(
            output,
            embeddingsKey: built.embeddingsKey,
            duplicatesKey: built.duplicatesKey
        )
    }

    private func scheduleBagMLRecompute(immediate: Bool = false) {
        guard enableBagML else { return }
        if recomputeDebounceDuration == .zero {
            recomputeBagMLPredictions(includeHeavyGeometry: true)
            return
        }

        bagMLRecomputeGeneration += 1
        let gen = bagMLRecomputeGeneration
        bagMLRecomputeTask?.cancel()
        let delay = immediate ? .zero : recomputeDebounceDuration

        bagMLRecomputeTask = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self, self.bagMLRecomputeGeneration == gen else { return }
            self.bagMLRecomputeTask = nil

            let specimens = self.fetchAllSpecimens()
            let cached = self.bagMLService.allCachedRecords()
            let built = self.buildBagMLRecomputeInput(
                specimens: specimens,
                cached: cached,
                includeHeavyGeometry: true
            )
            let input = built.input
            let output = await Task.detached(priority: .userInitiated) {
                Self.computeBagMLSnapshot(input)
            }.value

            guard !Task.isCancelled, self.bagMLRecomputeGeneration == gen else { return }
            self.applyBagMLRecomputeOutput(
                output,
                embeddingsKey: built.embeddingsKey,
                duplicatesKey: built.duplicatesKey
            )
        }
    }

    private func buildBagMLRecomputeInput(
        specimens: [Specimen],
        cached: [UUID: BagMLFeatureRecord],
        includeHeavyGeometry: Bool
    ) -> (input: BagMLRecomputeInput, embeddingsKey: String, duplicatesKey: String) {
        var labeled: [(label: String, record: BagMLFeatureRecord)] = []
        var labeledBagColors: [(label: String, record: BagMLFeatureRecord)] = []
        var labeledBikeBrands: [(label: String, record: BagMLFeatureRecord)] = []
        var customLabelsSet = Set<String>()
        var dupCandidates: [BagMLDuplicateCandidate] = []
        var candidateSignatureParts: [String] = []

        for specimen in specimens {
            if let record = cached[specimen.id] {
                if let color = specimen.bagColor?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !color.isEmpty {
                    labeledBagColors.append((color, record))
                }
                if let brand = specimen.bikeBrand?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !brand.isEmpty {
                    labeledBikeBrands.append((brand, record))
                }
            }
            if specimen.status != .archived && !(specimen.heroCapture?.missingFromPhotos ?? true) {
                dupCandidates.append(
                    BagMLDuplicateCandidate(
                        id: specimen.id,
                        capturedAt: specimen.capturedAt,
                        latitude: specimen.anchorLatitude,
                        longitude: specimen.anchorLongitude,
                        bagColor: specimen.bagColor,
                        bikeBrand: specimen.bikeBrand,
                        bagOrigin: specimen.bagOrigin
                    )
                )
                let latStr = specimen.anchorLatitude.map { String(format: "%.5f", $0) } ?? ""
                let lonStr = specimen.anchorLongitude.map { String(format: "%.5f", $0) } ?? ""
                candidateSignatureParts.append(
                    "\(specimen.id.uuidString):\(specimen.bagColor ?? ""):\(specimen.bikeBrand ?? ""):\(specimen.bagOrigin ?? ""):\(latStr):\(lonStr)"
                )
            }
            guard let raw = specimen.bagOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                continue
            }
            customLabelsSet.insert(raw)
            if autoAcceptedBagOriginIDs.contains(specimen.id) { continue }
            if let record = cached[specimen.id] {
                labeled.append((raw, record))
            }
        }

        let customLabels = Array(customLabelsSet).sorted()
        let embeddingsKey = cached
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map { "\($0.key.uuidString):\($0.value.imageFingerprint):\($0.value.fullFeatureVector.count)" }
            .joined(separator: "|")
        let activeIDsKey = candidateSignatureParts
            .sorted()
            .joined(separator: "|")
        let dismissedKey = dismissedDuplicatePairKeys.sorted().joined(separator: ",")
        let duplicatesKey = "\(embeddingsKey)#\(activeIDsKey)#\(dismissedKey)"

        let needEmbeddings = includeHeavyGeometry && !cached.isEmpty
            && (embeddingsKey != lastEmbeddingRecordsKey || bagMLEmbeddings2D.isEmpty)
        let needDuplicates = includeHeavyGeometry
            && (duplicatesKey != lastDuplicatesKey)

        let input = BagMLRecomputeInput(
            recordsByID: cached,
            labeled: labeled,
            labeledBagColors: labeledBagColors,
            labeledBikeBrands: labeledBikeBrands,
            customLabels: customLabels,
            dupCandidates: dupCandidates,
            dismissedPairKeys: dismissedDuplicatePairKeys,
            needEmbeddings: needEmbeddings,
            needDuplicates: needDuplicates
        )
        return (input, embeddingsKey, duplicatesKey)
    }

    nonisolated private static func computeBagMLSnapshot(_ input: BagMLRecomputeInput) -> BagMLRecomputeOutput {
        let evaluation = BagMLClassifier.evaluateLeaveOneOut(
            labeled: input.labeled,
            customLabels: input.customLabels
        )

        var nextPredictions: [UUID: BagMLPrediction] = [:]
        var nextColorPredictions: [UUID: BagMLColorPrediction] = [:]
        var nextBikeBrandPredictions: [UUID: String] = [:]
        var nextBikeBrandDetails: [UUID: BagMLBikeBrandPrediction] = [:]
        var nextOCRTokens: [UUID: [String]] = [:]
        nextPredictions.reserveCapacity(input.recordsByID.count)
        nextOCRTokens.reserveCapacity(input.recordsByID.count)

        for (specimenID, record) in input.recordsByID {
            nextOCRTokens[specimenID] = record.ocrTokens
            nextPredictions[specimenID] = BagMLClassifier.predict(
                target: record,
                trainingSet: input.labeled,
                customLabels: input.customLabels,
                excludeSpecimenID: specimenID
            )
            if let colorPred = BagMLClassifier.predictBagColor(
                from: record.colorHistogram,
                labeledBagColors: input.labeledBagColors,
                excludeSpecimenID: specimenID
            ) {
                nextColorPredictions[specimenID] = colorPred
            }
            if let brandDetail = BagMLClassifier.predictBikeBrandWithConfidence(
                target: record,
                labeledBikeBrands: input.labeledBikeBrands,
                excludeSpecimenID: specimenID
            ) {
                nextBikeBrandDetails[specimenID] = brandDetail
                if brandDetail.meetsPublishThreshold {
                    nextBikeBrandPredictions[specimenID] = brandDetail.brandID
                }
            }
        }

        let embeddings2D: [UUID: (x: Double, y: Double)]? = input.needEmbeddings
            ? BagMLClassifier.projectEmbeddings2D(records: Array(input.recordsByID.values))
            : nil
        let duplicateSuspects: [BagMLDuplicatePair]?
        let duplicateGroups: [BagMLDuplicateGroup]?
        if input.needDuplicates {
            let rawPairs = BagMLClassifier.findDuplicatePairs(
                candidates: input.dupCandidates,
                records: input.recordsByID,
                dismissedPairKeys: input.dismissedPairKeys,
                limit: 250
            )
            var capturedAtByID: [UUID: Date] = [:]
            capturedAtByID.reserveCapacity(input.dupCandidates.count)
            for candidate in input.dupCandidates {
                capturedAtByID[candidate.id] = candidate.capturedAt
            }
            duplicateGroups = BagMLClassifier.groupDuplicatePairs(
                pairs: rawPairs,
                capturedAtByID: capturedAtByID,
                limit: 80
            )
            duplicateSuspects = Array(rawPairs.prefix(80))
        } else {
            duplicateSuspects = nil
            duplicateGroups = nil
        }

        return BagMLRecomputeOutput(
            evaluation: evaluation,
            predictions: nextPredictions,
            colorPredictions: nextColorPredictions,
            bikeBrandPredictions: nextBikeBrandPredictions,
            bikeBrandDetails: nextBikeBrandDetails,
            ocrTokens: nextOCRTokens,
            embeddings2D: embeddings2D,
            duplicateSuspects: duplicateSuspects,
            duplicateGroups: duplicateGroups,
            cachedCount: input.recordsByID.count
        )
    }

    private func applyBagMLRecomputeOutput(
        _ output: BagMLRecomputeOutput,
        embeddingsKey: String,
        duplicatesKey: String
    ) {
        bagMLEvaluation = output.evaluation
        bagMLPredictions = output.predictions
        bagMLColorPredictions = output.colorPredictions
        bagMLBikeBrandPredictions = output.bikeBrandPredictions
        bagMLBikeBrandDetails = output.bikeBrandDetails
        bagMLOCRTokens = output.ocrTokens
        if let embeddings2D = output.embeddings2D {
            bagMLEmbeddings2D = embeddings2D
            lastEmbeddingRecordsKey = embeddingsKey
        }
        if let duplicateSuspects = output.duplicateSuspects {
            self.duplicateSuspects = duplicateSuspects
            lastDuplicatesKey = duplicatesKey
        }
        if let duplicateGroups = output.duplicateGroups {
            self.duplicateGroups = duplicateGroups
        }
        bagMLCachedCount = output.cachedCount
        bagMLVersion += 1
        Self.logger.info("Recomputed Bag ML (trained=\(self.bagMLEvaluation.labeledCount, privacy: .public), brands=\(self.bagMLEvaluation.distinctBrands, privacy: .public), cached=\(self.bagMLCachedCount, privacy: .public))")
        writeStatusSnapshot()
    }

    public func dismissDuplicatePair(_ pair: BagMLDuplicatePair) {
        dismissedDuplicatePairKeys.insert(pair.id)
        duplicateSuspects.removeAll { $0.id == pair.id }
        duplicateGroups.removeAll { $0.pairs.contains { $0.id == pair.id } }
        bagMLVersion += 1
        scheduleBagMLRecompute()
    }

    public func dismissDuplicateGroup(_ group: BagMLDuplicateGroup) {
        for pair in group.pairs {
            dismissedDuplicatePairKeys.insert(pair.id)
        }
        if group.memberIDs.count >= 2 {
            for i in 0..<(group.memberIDs.count - 1) {
                for j in (i + 1)..<group.memberIDs.count {
                    let parts = [group.memberIDs[i].uuidString, group.memberIDs[j].uuidString].sorted()
                    dismissedDuplicatePairKeys.insert("\(parts[0])|\(parts[1])")
                }
            }
        }
        let memberSet = Set(group.memberIDs)
        duplicateGroups.removeAll { $0.id == group.id }
        duplicateSuspects.removeAll { memberSet.contains($0.firstID) && memberSet.contains($0.secondID) }
        bagMLVersion += 1
        scheduleBagMLRecompute()
    }

    public func keepSpecimen(_ targetID: UUID, mergingGroup group: BagMLDuplicateGroup) {
        guard let target = fetchSpecimen(id: targetID) else {
            duplicateGroups.removeAll { $0.id == group.id }
            bagMLVersion += 1
            return
        }

        let sourceIDs = group.memberIDs.filter { $0 != targetID }
        for sourceID in sourceIDs {
            guard let source = fetchSpecimen(id: sourceID) else { continue }
            if isBlank(target.bikeBrand) { target.bikeBrand = source.bikeBrand }
            if isBlank(target.bagOrigin) { target.bagOrigin = source.bagOrigin }
            if isBlank(target.bagType) { target.bagType = source.bagType }
            if isBlank(target.bagColor) { target.bagColor = source.bagColor }
            if target.integrityRaw == nil { target.integrityRaw = source.integrityRaw }
            if target.bikeStateRaw == nil { target.bikeStateRaw = source.bikeStateRaw }
            if target.saddleFacingRaw == nil { target.saddleFacingRaw = source.saddleFacingRaw }
            if isBlank(target.notes) { target.notes = source.notes }
            if isBlank(target.neighborhoodOverride) && !isBlank(source.neighborhoodOverride) {
                target.neighborhoodOverride = source.neighborhoodOverride
                target.geoStatus = source.geoStatus
            }
            mergeSpecimen(source, into: target)
        }

        let mergedSet = Set(sourceIDs)
        duplicateGroups.removeAll { $0.id == group.id }
        duplicateSuspects.removeAll { mergedSet.contains($0.firstID) || mergedSet.contains($0.secondID) }
        bagMLVersion += 1
        if enableBagML {
            scheduleBagMLRecompute()
        }
    }

    public func mergeDuplicatePair(_ pair: BagMLDuplicatePair) {
        guard let first = fetchSpecimen(id: pair.firstID),
              let second = fetchSpecimen(id: pair.secondID) else {
            duplicateSuspects.removeAll { $0.id == pair.id }
            duplicateGroups.removeAll { $0.pairs.contains { $0.id == pair.id } }
            bagMLVersion += 1
            return
        }

        let target: Specimen
        let source: Specimen
        if first.status == .curated && second.status != .curated {
            target = first
            source = second
        } else if second.status == .curated && first.status != .curated {
            target = second
            source = first
        } else if first.capturedAt <= second.capturedAt {
            target = first
            source = second
        } else {
            target = second
            source = first
        }

        if isBlank(target.bikeBrand) { target.bikeBrand = source.bikeBrand }
        if isBlank(target.bagOrigin) { target.bagOrigin = source.bagOrigin }
        if isBlank(target.bagType) { target.bagType = source.bagType }
        if isBlank(target.bagColor) { target.bagColor = source.bagColor }
        if target.integrityRaw == nil { target.integrityRaw = source.integrityRaw }
        if target.bikeStateRaw == nil { target.bikeStateRaw = source.bikeStateRaw }
        if target.saddleFacingRaw == nil { target.saddleFacingRaw = source.saddleFacingRaw }
        if isBlank(target.notes) { target.notes = source.notes }
        if isBlank(target.neighborhoodOverride) && !isBlank(source.neighborhoodOverride) {
            target.neighborhoodOverride = source.neighborhoodOverride
            target.geoStatus = source.geoStatus
        }

        mergeSpecimen(source, into: target)

        if target.captures.count > 1,
           let best = Self.selectBestOpticalCapture(in: target, floorPx: resolutionFloorPx) {
            target.heroCaptureId = best.localIdentifier
            persistAndBackup()
        }

        duplicateSuspects.removeAll { $0.id == pair.id }
        duplicateGroups.removeAll { $0.memberIDs.contains(source.id) }
        bagMLVersion += 1
        if enableBagML {
            scheduleBagMLRecompute()
        }
    }

    public func makeWebPlateMLContext(specimens: [Specimen]) -> WebPlateMLContext {
        let cached = bagMLService.allCachedRecords()
        var trainingRecords: [(label: String, record: BagMLFeatureRecord)] = []
        for specimen in specimens {
            guard !autoAcceptedBagOriginIDs.contains(specimen.id),
                  let origin = specimen.bagOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !origin.isEmpty,
                  let record = cached[specimen.id] else {
                continue
            }
            trainingRecords.append((origin, record))
        }
        let embeddings2D = (bagMLEmbeddings2D.isEmpty && !cached.isEmpty)
            ? BagMLClassifier.projectEmbeddings2D(records: Array(cached.values))
            : bagMLEmbeddings2D
        return WebPlateMLContext(
            predictions: bagMLPredictions,
            records: cached,
            colorPredictions: bagMLColorPredictions,
            bikeBrandPredictions: bagMLBikeBrandPredictions,
            embeddings2D: embeddings2D,
            autoAcceptedBagOriginIDs: autoAcceptedBagOriginIDs,
            evaluation: bagMLEvaluation,
            trainingRecords: trainingRecords,
            scannedCount: cached.count
        )
    }

    private static func selectBestOpticalCapture(in specimen: Specimen, floorPx: Int) -> Capture? {
        let candidates = specimen.sortedCaptures.filter { !$0.missingFromPhotos }
        guard !candidates.isEmpty else { return specimen.sortedCaptures.first }
        return candidates.max { lhs, rhs in
            let lhsZoom = lhs.digitalZoomRatio ?? 1.0
            let rhsZoom = rhs.digitalZoomRatio ?? 1.0
            let lhsOptical = lhsZoom <= 1.05
            let rhsOptical = rhsZoom <= 1.05
            if lhsOptical != rhsOptical {
                return !lhsOptical && rhsOptical
            }
            let lhsEff = Double(max(lhs.orientedPixelWidth, lhs.orientedPixelHeight)) / max(lhsZoom, 1.0)
            let rhsEff = Double(max(rhs.orientedPixelWidth, rhs.orientedPixelHeight)) / max(rhsZoom, 1.0)
            if abs(lhsEff - rhsEff) > 50.0 {
                return lhsEff < rhsEff
            }
            return lhs.creationDate > rhs.creationDate
        }
    }

    public func ensureBagMLPrediction(for specimen: Specimen) async {
        guard enableBagML else { return }
        guard let hero = specimen.heroCapture, !hero.missingFromPhotos else { return }

        let framing = lockedFourByFiveFraming(for: specimen)
        let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: hero.localIdentifier, framing: framing)

        if bagMLService.cachedRecord(for: specimen.id, matchingFingerprint: fp) != nil {
            if bagMLPredictions[specimen.id] == nil {
                scheduleBagMLRecompute(immediate: true)
            }
            return
        }

        isPredictingSingleBagML = true
        defer { isPredictingSingleBagML = false }

        guard let image = await imageLoader.loadImage(
            localIdentifier: hero.localIdentifier,
            targetLongEdge: 1024,
            allowNetworkAccess: allowNetworkDownload
        ) else {
            return
        }

        do {
            let record = try await bagMLService.extractFeatures(
                from: image,
                framing: framing,
                specimenID: specimen.id,
                imageFingerprint: fp
            )
            bagMLService.store(record)
            try? bagMLService.saveCache()
            bagMLError = nil
            scheduleBagMLRecompute(immediate: true)
        } catch {
            bagMLError = error.localizedDescription
        }
    }

    public func notifyBagOriginChanged(for specimen: Specimen) {
        // A label mz set or confirmed by hand is trusted training data.
        if autoAcceptedBagOriginIDs.contains(specimen.id) {
            autoAcceptedBagOriginIDs.remove(specimen.id)
        }
        persistAndBackup()
        syncGeneration += 1
        guard enableBagML else { return }

        scheduleBagMLRecompute()
        Task { @MainActor [weak self] in
            await self?.ensureBagMLPrediction(for: specimen)
        }
    }

    public func acceptBagMLOrigin(_ label: String, for specimen: Specimen) {
        setBagOrigin(label, for: [specimen])
    }

    /// Untagged, non-missing Specimens whose top guess passes the auto-accept threshold.
    public func bagMLAutoAcceptPlan() -> [BagMLAutoAcceptCandidate] {
        let untagged = Set(
            fetchAllSpecimens()
                .filter { !($0.heroCapture?.missingFromPhotos ?? true) && isBlank($0.bagOrigin) }
                .map(\.id)
        )
        return BagMLClassifier.autoAcceptPlan(
            predictions: bagMLPredictions,
            untaggedSpecimenIDs: untagged,
            threshold: bagMLAutoAcceptThreshold
        )
    }

    /// Sets Bag Origin on every Specimen in the plan in one step. Returns how many changed.
    @discardableResult
    public func autoAcceptBagMLOrigins() -> Int {
        let plan = bagMLAutoAcceptPlan()
        guard !plan.isEmpty else { return 0 }
        var batch: [UUID: String?] = [:]
        var accepted: Set<UUID> = []
        for candidate in plan {
            guard let specimen = fetchSpecimen(id: candidate.specimenID) else { continue }
            batch[specimen.id] = specimen.bagOrigin
            specimen.bagOrigin = candidate.label
            accepted.insert(specimen.id)
        }
        lastAutoAcceptBatch = batch
        autoAcceptedBagOriginIDs.formUnion(accepted)
        persistAndBackup()
        syncGeneration += 1
        scheduleBagMLRecompute()
        return accepted.count
    }

    /// Restores every Specimen of the last auto-accept to its previous Bag Origin.
    public func undoLastAutoAccept() {
        guard !lastAutoAcceptBatch.isEmpty else { return }
        for (id, previous) in lastAutoAcceptBatch {
            guard let specimen = fetchSpecimen(id: id) else { continue }
            specimen.bagOrigin = previous
            autoAcceptedBagOriginIDs.remove(id)
        }
        lastAutoAcceptBatch = [:]
        persistAndBackup()
        syncGeneration += 1
        scheduleBagMLRecompute()
    }

    /// Marks an auto-accepted label as checked by mz, so it becomes training data.
    public func confirmAutoAcceptedOrigin(for specimen: Specimen) {
        confirmModelTags(for: [specimen], fields: .bagOrigin)
    }

    public func acceptBagMLBikeBrand(_ label: String, for specimen: Specimen) {
        setBikeBrand(label, for: [specimen])
    }

    public func scanAllForBagML(publishOnCompletion: Bool = true) {
        guard enableBagML, !isScanningBagML else { return }
        bagMLError = nil
        isScanningBagML = true
        bagMLProgressCompleted = 0

        let allSpecimens = fetchAllSpecimens()
        // Prioritize already-labeled specimens first, then newest unscanned captures at the top of the grid.
        let ordered = allSpecimens.sorted { lhs, rhs in
            let lhsLabeled = !(lhs.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let rhsLabeled = !(rhs.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if lhsLabeled != rhsLabeled {
                return lhsLabeled && !rhsLabeled
            }
            return lhs.capturedAt > rhs.capturedAt
        }

        struct ScanJob: Sendable {
            let specimenID: UUID
            let heroLocalIdentifier: String
            let framing: FramingState
            let fingerprint: String
        }

        var jobs: [ScanJob] = []
        jobs.reserveCapacity(ordered.count)
        for specimen in ordered {
            guard let hero = specimen.heroCapture, !hero.missingFromPhotos else { continue }
            let framing = lockedFourByFiveFraming(for: specimen)
            let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: hero.localIdentifier, framing: framing)
            if bagMLService.cachedRecord(for: specimen.id, matchingFingerprint: fp) == nil {
                jobs.append(ScanJob(
                    specimenID: specimen.id,
                    heroLocalIdentifier: hero.localIdentifier,
                    framing: framing,
                    fingerprint: fp
                ))
            }
        }

        bagMLProgressTotal = jobs.count
        if jobs.isEmpty {
            isScanningBagML = false
            scheduleBagMLRecompute(immediate: true)
            return
        }
        Self.logger.info("Starting Bag ML scan (jobs=\(jobs.count, privacy: .public))")
        writeStatusSnapshot()

        let serviceRef = bagMLService
        let loader = imageLoader
        let allowNet = allowNetworkDownload

        bagMLScanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isScanningBagML = false
                self.bagMLScanTask = nil
            }

            let batchSize = 4
            var idx = 0
            var extractedCount = 0
            while idx < jobs.count {
                if Task.isCancelled { break }
                let end = min(idx + batchSize, jobs.count)
                let slice = Array(jobs[idx..<end])

                var loadedPairs: [(ScanJob, CGImage)] = []
                for job in slice {
                    if Task.isCancelled { break }
                    if let img = await loader.loadImage(
                        localIdentifier: job.heroLocalIdentifier,
                        targetLongEdge: 1024,
                        allowNetworkAccess: allowNet
                    ) {
                        loadedPairs.append((job, img))
                    }
                }

                await withTaskGroup(of: BagMLFeatureRecord?.self) { group in
                    for (job, img) in loadedPairs {
                        group.addTask {
                            try? await serviceRef.extractFeatures(
                                from: img,
                                framing: job.framing,
                                specimenID: job.specimenID,
                                imageFingerprint: job.fingerprint
                            )
                        }
                    }
                    for await record in group {
                        if let record {
                            serviceRef.store(record)
                            extractedCount += 1
                        }
                    }
                }

                idx = end
                self.bagMLProgressCompleted = idx
                if idx % 8 == 0 && idx < jobs.count {
                    Self.logger.info("Bag ML scan progress \(idx, privacy: .public)/\(jobs.count, privacy: .public)")
                    try? serviceRef.saveCache()
                    self.recomputeBagMLPredictions(includeHeavyGeometry: false)
                }
            }

            try? serviceRef.saveCache()
            self.isScanningBagML = false
            self.bagMLScanTask = nil
            self.scheduleBagMLRecompute(immediate: true)
            Self.logger.info("Bag ML scan completed (extracted=\(extractedCount, privacy: .public), jobs=\(jobs.count, privacy: .public))")
            if !Task.isCancelled && publishOnCompletion && extractedCount > 0 {
                self.scheduleLivePublish()
            }
        }
    }

    public func cancelBagMLScan() {
        bagMLScanTask?.cancel()
        bagMLScanTask = nil
        isScanningBagML = false
        try? bagMLService.saveCache()
        scheduleBagMLRecompute(immediate: true)
    }

    public func exportCreateMLDataset(to folderURL: URL) async throws -> Int {
        let specimens = fetchAllSpecimens()
        return try await bagMLService.exportCreateMLDataset(
            specimens: specimens,
            imageLoader: imageLoader,
            destinationFolder: folderURL,
            allowNetworkDownload: allowNetworkDownload
        ) { [weak self] completed, total in
            self?.bagMLProgressCompleted = completed
            self?.bagMLProgressTotal = total
        }
    }

    private func lockedFourByFiveFraming(for specimen: Specimen) -> FramingState {
        let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
        let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
        let current = specimen.framing
        let lockedCrop = current.crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
        return FramingState(
            crop: lockedCrop,
            rotationDegrees: current.rotationDegrees,
            aspectRatio: .fourByFive
        )
    }

    private func persistAndBackup() {
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
        scheduleLivePublish()
        if backupDebounceDuration == .zero {
            writeBackupAndStatusNow()
        } else {
            scheduleBackupAndStatusWrite()
        }
    }

    private func scheduleBackupAndStatusWrite() {
        backupDebounceTask?.cancel()
        let delay = backupDebounceDuration
        if delay == .zero {
            backupDebounceTask = Task { @MainActor [weak self] in
                guard !Task.isCancelled, let self else { return }
                self.backupDebounceTask = nil
                self.writeBackupAndStatusNow()
            }
            return
        }
        backupDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.backupDebounceTask = nil
            await self.writeBackupAndStatusOffMain()
        }
    }

    private func writeBackupAndStatusOffMain() async {
        let shouldBackup = backupService.customBackupURL != nil
            || (defaults === UserDefaults.standard && !Self.isRunningUnderXCTest)
        var preparedBackup: LibraryBackup?
        var preparedTargetURL: URL?
        if shouldBackup {
            do {
                let targetURL = backupService.customBackupURL ?? LibraryBackupService.defaultBackupURL()
                preparedBackup = try backupService.snapshot(context: modelContext, albumTitle: albumTitle)
                preparedTargetURL = targetURL
            } catch {
                errorMessage = "Save or backup failed: \(error.localizedDescription)"
            }
        }
        let backupSnapshot = preparedBackup
        let targetURLSnapshot = preparedTargetURL
        let statusPayload = buildStatusSnapshot()
        let statusURL = statusSnapshotURL

        let outcome: (savedPath: String?, errorMessage: String?) = await Task.detached(priority: .utility) {
            if let statusPayload, let statusURL {
                Self.writeStatusSnapshotFile(statusPayload, to: statusURL)
            }
            guard let backupSnapshot, let targetURLSnapshot else {
                return (nil, nil)
            }
            do {
                try LibraryBackupService.encodeAndWrite(backupSnapshot, to: targetURLSnapshot)
                return (targetURLSnapshot.path, nil)
            } catch {
                return (nil, "Save or backup failed: \(error.localizedDescription)")
            }
        }.value

        if let err = outcome.errorMessage {
            errorMessage = err
        } else if let path = outcome.savedPath {
            lastBackupPath = path
        }
    }

    private func writeBackupAndStatusNow() {
        if backupService.customBackupURL != nil || (defaults === UserDefaults.standard && !Self.isRunningUnderXCTest) {
            do {
                let backupURL = try backupService.writeBackup(
                    context: modelContext,
                    albumTitle: albumTitle
                )
                lastBackupPath = backupURL.path
            } catch {
                errorMessage = "Save or backup failed: \(error.localizedDescription)"
            }
        }
        writeStatusSnapshot()
    }

    private var livePublishStatusDescription: String {
        switch livePublishStatus {
        case .disabled: return "disabled"
        case .missingToken: return "missing_token"
        case .idle(let syncedCount, _): return "idle:\(syncedCount)"
        case .syncing(let detail): return "syncing:\(detail)"
        case .error(let msg): return "error:\(msg)"
        }
    }

    private func buildStatusSnapshot() -> DryAppStatusSnapshot? {
        guard statusSnapshotURL != nil else { return nil }
        let specimens = fetchAllSpecimens()
        let liveCount = specimens.filter { $0.status != .archived }.count
        let excludedCount = specimens.count - liveCount
        let cachedKeys = Set(bagMLService.allCachedRecords().keys)
        let unscannedCount = specimens.filter {
            $0.status != .archived
                && !($0.heroCapture?.missingFromPhotos ?? true)
                && !cachedKeys.contains($0.id)
        }.count
        let modelOriginCount = specimens.filter {
            effectiveTags(for: $0).bagOriginSource == .model
        }.count

        return DryAppStatusSnapshot(
            updatedAt: Date(),
            pid: ProcessInfo.processInfo.processIdentifier,
            isAuthorized: isAuthorized,
            albumTitle: albumTitle,
            totalSpecimens: specimens.count,
            liveSpecimens: liveCount,
            excludedSpecimens: excludedCount,
            scannedMLCount: cachedKeys.count,
            unscannedMLCount: unscannedCount,
            isScanningBagML: isScanningBagML,
            bagMLProgressCompleted: bagMLProgressCompleted,
            bagMLProgressTotal: bagMLProgressTotal,
            handLabeledOriginCount: bagMLEvaluation.labeledCount,
            distinctBrandsTrained: bagMLEvaluation.distinctBrands,
            modelClassifiedOriginCount: modelOriginCount,
            isSyncing: isSyncing,
            lastSyncSummary: lastSyncSummary,
            livePublishStatus: livePublishStatusDescription,
            lastPublishedAt: lastLivePublishAt,
            errorMessage: errorMessage,
            bagMLError: bagMLError,
            livePublishError: livePublishError
        )
    }

    public func writeStatusSnapshot() {
        guard let statusSnapshotURL,
              let snapshot = buildStatusSnapshot() else { return }
        if backupDebounceDuration == .zero {
            Self.writeStatusSnapshotFile(snapshot, to: statusSnapshotURL)
            return
        }
        Task.detached(priority: .utility) {
            Self.writeStatusSnapshotFile(snapshot, to: statusSnapshotURL)
        }
    }

    nonisolated private static func writeStatusSnapshotFile(_ snapshot: DryAppStatusSnapshot, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}
