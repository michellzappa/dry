import CoreLocation
import DryCore
import Foundation
import Observation
import Photos
import SwiftData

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

private struct UndoSnapshot {
    let description: String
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
    let pendingSuggestionJSON: Data?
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
    }

    private static let maxConcurrentExif = 4

    public let modelContext: ModelContext
    public let geoResolver: AmsterdamGeoResolver?
    public let taxonomy: TaxonomyCatalog
    public let backupService: LibraryBackupService
    public let imageLoader: PhotoImageLoader
    public let visionService: VisionSuggestionService

    public var albumTitle: String {
        didSet { UserDefaults.standard.set(albumTitle, forKey: DefaultsKey.albumTitle) }
    }
    public var maxTimeDelta: Double {
        didSet { UserDefaults.standard.set(maxTimeDelta, forKey: DefaultsKey.maxTimeDelta) }
    }
    public var maxDistanceMeters: Double {
        didSet { UserDefaults.standard.set(maxDistanceMeters, forKey: DefaultsKey.maxDistanceMeters) }
    }
    public var missingGPSTimeDelta: Double {
        didSet { UserDefaults.standard.set(missingGPSTimeDelta, forKey: DefaultsKey.missingGPSTimeDelta) }
    }
    public var resolutionFloorPx: Int {
        didSet { UserDefaults.standard.set(resolutionFloorPx, forKey: DefaultsKey.resolutionFloorPx) }
    }
    public var allowNetworkDownload: Bool {
        didSet { UserDefaults.standard.set(allowNetworkDownload, forKey: DefaultsKey.allowNetworkDownload) }
    }
    public var aiProvider: AIProviderKind {
        didSet { UserDefaults.standard.set(aiProvider.rawValue, forKey: DefaultsKey.aiProvider) }
    }
    public var aiModelId: String {
        didSet { UserDefaults.standard.set(aiModelId, forKey: DefaultsKey.aiModelId) }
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

    private var undoStack: [UndoSnapshot] = []
    private var redoStack: [UndoSnapshot] = []
    private var observerBridge: PhotoLibraryChangeBridge?

    public init(
        modelContext: ModelContext,
        backupService: LibraryBackupService = LibraryBackupService(),
        imageLoader: PhotoImageLoader = PhotoImageLoader(),
        visionService: VisionSuggestionService = VisionSuggestionService(),
        observeLibraryChanges: Bool = true
    ) {
        self.modelContext = modelContext
        self.backupService = backupService
        self.imageLoader = imageLoader
        self.visionService = visionService

        let defaults = UserDefaults.standard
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
            return
        }
        refreshAvailableAlbums()
        await syncAlbum(retryPendingExif: true)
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
                }
            }
        }

        persistAndBackup()
        lastSyncSummary = "Synced \(albumAssets.count) photos (\(unseenAssets.count) new, \(retryTargets.count) retried)."
        syncGeneration += 1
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
                aspectRatio: specimen.aspectRatio
            )
            specimen.framing = FramingState(
                crop: centered,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: specimen.aspectRatio
            )
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func updateFraming(_ framing: FramingState, for specimen: Specimen, recordUndoEntry: Bool = true) {
        guard specimen.framing != framing else { return }
        if recordUndoEntry {
            recordUndo("Adjust Framing", for: specimen)
        }
        specimen.framing = framing
        persistAndBackup()
        syncGeneration += 1
    }

    public func resetFraming(for specimen: Specimen) {
        guard let hero = specimen.heroCapture else { return }
        recordUndo("Reset Framing", for: specimen)
        let centered = NormalizedRect.centeredAspectCrop(
            imageWidth: Double(max(hero.orientedPixelWidth, 1)),
            imageHeight: Double(max(hero.orientedPixelHeight, 1)),
            aspectRatio: specimen.aspectRatio
        )
        specimen.framing = FramingState(
            crop: centered,
            rotationDegrees: 0.0,
            aspectRatio: specimen.aspectRatio
        )
        persistAndBackup()
        syncGeneration += 1
    }

    public func setStatus(_ status: SpecimenStatus, for specimen: Specimen) {
        guard specimen.status != status else { return }
        recordUndo("Set Status \(status.displayLabel)", for: specimen)
        specimen.status = status
        if status == .curated {
            if specimen.slug == nil {
                specimen.slug = allocateNextSlug()
            }
            if specimen.curatedAt == nil {
                specimen.curatedAt = Date()
            }
        }
        persistAndBackup()
        syncGeneration += 1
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
            aspectRatio: specimen.aspectRatio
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
            aspectRatio: specimen.aspectRatio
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
        guard let snapshot = undoStack.popLast(),
              let specimen = fetchSpecimen(id: snapshot.specimenID) else { return }
        redoStack.append(makeSnapshot(description: snapshot.description, from: specimen))
        applySnapshot(snapshot, to: specimen)
        persistAndBackup()
        syncGeneration += 1
    }

    public func redo() {
        guard let snapshot = redoStack.popLast(),
              let specimen = fetchSpecimen(id: snapshot.specimenID) else { return }
        undoStack.append(makeSnapshot(description: snapshot.description, from: specimen))
        applySnapshot(snapshot, to: specimen)
        persistAndBackup()
        syncGeneration += 1
    }

    public func saveAndBackup() {
        persistAndBackup()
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
            specimen.framing = FramingState(
                crop: crop,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: specimen.aspectRatio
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
        syncGeneration += 1
    }

    public func acceptSuggestedCrop(for specimen: Specimen) {
        guard let suggestion = pendingSuggestion(for: specimen), let crop = suggestion.crop else { return }
        recordUndo("Accept AI Crop", for: specimen)
        specimen.framing = FramingState(
            crop: crop,
            rotationDegrees: specimen.rotationDegrees,
            aspectRatio: specimen.aspectRatio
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

    private func allocateNextSlug() -> String {
        let specimens = fetchAllSpecimens()
        let existing = Set(specimens.compactMap(\.slug))
        return SlugAllocator.nextSlug(existingSlugs: existing)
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
        undoStack.append(makeSnapshot(description: description, from: specimen))
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func makeSnapshot(description: String, from specimen: Specimen) -> UndoSnapshot {
        UndoSnapshot(
            description: description,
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
            pendingSuggestionJSON: specimen.pendingSuggestionJSON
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
        specimen.pendingSuggestionJSON = snapshot.pendingSuggestionJSON
    }

    private func persistAndBackup() {
        do {
            try modelContext.save()
            let backupURL = try backupService.writeBackup(
                context: modelContext,
                albumTitle: albumTitle
            )
            lastBackupPath = backupURL.path
        } catch {
            errorMessage = "Save or backup failed: \(error.localizedDescription)"
        }
    }
}
