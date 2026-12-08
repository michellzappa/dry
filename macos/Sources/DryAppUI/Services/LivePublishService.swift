import CoreGraphics
import DryCore
import Foundation

/// Network transport abstraction for publishing plates and manifests to the Cloudflare Worker.
public protocol LivePublishTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Default URLSession transport.
public struct URLSessionLivePublishTransport: LivePublishTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LivePublishError.invalidResponse
        }
        return (data, httpResponse)
    }
}

/// UI status summary for live web publishing.
public enum LivePublishStatus: Equatable, Sendable {
    case disabled
    case missingToken
    case idle(syncedCount: Int, lastPublishedAt: Date?)
    case syncing(detail: String)
    case error(String)
}

/// Outcome returned by a live publish run.
public struct LivePublishResult: Equatable, Sendable {
    public let uploadedMediaSlugs: [String]
    public let deletedMediaSlugs: [String]
    public let publishedCount: Int
    public let skippedNoChanges: Bool
    public let publishedAt: Date

    public init(
        uploadedMediaSlugs: [String],
        deletedMediaSlugs: [String],
        publishedCount: Int,
        skippedNoChanges: Bool,
        publishedAt: Date
    ) {
        self.uploadedMediaSlugs = uploadedMediaSlugs
        self.deletedMediaSlugs = deletedMediaSlugs
        self.publishedCount = publishedCount
        self.skippedNoChanges = skippedNoChanges
        self.publishedAt = publishedAt
    }
}

/// Errors raised while validating config or calling the live Worker publish API.
public enum LivePublishError: Error, LocalizedError {
    case invalidEndpoint(String)
    case missingToken
    case invalidResponse
    case missingFullResolutionImage(slug: String)
    case httpError(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let value):
            return "Invalid live endpoint URL: \(value)"
        case .missingToken:
            return "Live publish token is missing from Keychain."
        case .invalidResponse:
            return "Live endpoint returned a non-HTTP response."
        case .missingFullResolutionImage(let slug):
            return "Could not load full-resolution image for \(slug) from Apple Photos."
        case .httpError(let status, let message):
            return "Live publish HTTP \(status): \(message)"
        }
    }
}

/// Incrementally renders and publishes curated plates and specimens.json to the live Cloudflare Worker.
public final class LivePublishService: Sendable {
    private struct PublishStatusPayload: Decodable {
        let ok: Bool
        let count: Int
        let exportedAt: String?
    }

    private struct ErrorMessagePayload: Decodable {
        let error: String?
    }

    public let stateURL: URL
    private let transport: LivePublishTransport

    public init(
        stateURL: URL? = nil,
        transport: LivePublishTransport = URLSessionLivePublishTransport()
    ) {
        self.stateURL = stateURL ?? Self.defaultStateURL()
        self.transport = transport
    }

    public static func defaultStateURL() -> URL {
        DryModelContainer.appSupportDirectory().appendingPathComponent("live-sync-state.json")
    }

    public func loadState() -> LiveSyncState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LiveSyncState.self, from: data)
    }

    public func saveState(_ state: LiveSyncState) throws {
        let folder = stateURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    @MainActor
    public func publish(
        specimens: [Specimen],
        taxonomy: TaxonomyCatalog,
        geoResolver: AmsterdamGeoResolver?,
        imageLoader: PhotoImageLoader,
        endpointURL: String,
        token: String,
        gpsPolicy: GPSPolicy,
        resolutionFloorPx: Int,
        allowNetworkDownload: Bool,
        forceFullUpload: Bool = false,
        includeAuto: Bool = true,
        mlContext: WebPlateMLContext? = nil,
        onBeforeUpload: (@MainActor () -> Void)? = nil,
        onStatus: (@MainActor (String) -> Void)? = nil
    ) async throws -> LivePublishResult {
        try await publish(
            specimens: specimens,
            taxonomy: taxonomy,
            geoResolver: geoResolver,
            endpointURL: endpointURL,
            token: token,
            gpsPolicy: gpsPolicy,
            resolutionFloorPx: resolutionFloorPx,
            allowNetworkDownload: allowNetworkDownload,
            forceFullUpload: forceFullUpload,
            includeAuto: includeAuto,
            mlContext: mlContext,
            onBeforeUpload: onBeforeUpload,
            loadFullResolutionImage: { localIdentifier, allowNetwork in
                await imageLoader.loadFullResolutionCGImage(
                    localIdentifier: localIdentifier,
                    allowNetworkAccess: allowNetwork
                )
            },
            onStatus: onStatus
        )
    }

    @MainActor
    public func publish(
        specimens: [Specimen],
        taxonomy: TaxonomyCatalog,
        geoResolver: AmsterdamGeoResolver?,
        endpointURL: String,
        token: String,
        gpsPolicy: GPSPolicy,
        resolutionFloorPx: Int,
        allowNetworkDownload: Bool,
        forceFullUpload: Bool = false,
        includeAuto: Bool = true,
        mlContext: WebPlateMLContext? = nil,
        onBeforeUpload: (@MainActor () -> Void)? = nil,
        loadFullResolutionImage: @MainActor (String, Bool) async -> CGImage?,
        onStatus: (@MainActor (String) -> Void)? = nil
    ) async throws -> LivePublishResult {
        let baseURL = try validatedBaseURL(endpointURL)
        let normalizedEndpoint = baseURL.absoluteString
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw LivePublishError.missingToken
        }

        let previousState = await Task.detached(priority: .utility) {
            self.loadState()
        }.value
        let priorRecords = previousState?.uploadedBySlug ?? [:]

        let built = WebPlateBuilder.buildJobs(
            specimens: specimens,
            geoResolver: geoResolver,
            gpsPolicy: gpsPolicy,
            resolutionFloorPx: resolutionFloorPx,
            includeAuto: includeAuto,
            mlContext: mlContext
        )
        onBeforeUpload?()

        let jobsSnapshot = built.jobs
        let taxonomyVersion = taxonomy.version
        let planBundle = try await Task.detached(priority: .utility) {
            let fullMLSummary = mlContext.map { WebPlateBuilder.buildMLSummary(jobs: jobsSnapshot, mlContext: $0) }

            var syncInputs: [LiveSpecimenSyncInput] = []
            syncInputs.reserveCapacity(jobsSnapshot.count)
            for job in jobsSnapshot {
                let cachedRecord = priorRecords[job.slug]
                let width = cachedRecord?.width ?? 1
                let height = cachedRecord?.height ?? 1
                let payload = WebPlateBuilder.makeBundleSpecimen(job: job, width: width, height: height)
                syncInputs.append(
                    LiveSpecimenSyncInput(
                        slug: job.slug,
                        imageFingerprint: job.imageFingerprint,
                        specimenPayload: payload
                    )
                )
            }

            let plan = try LiveSyncEngine.plan(
                endpointURL: normalizedEndpoint,
                taxonomyVersion: taxonomyVersion,
                gpsPolicy: gpsPolicy,
                inputs: syncInputs,
                previousState: previousState,
                forceFullUpload: forceFullUpload,
                mlSummary: fullMLSummary
            )
            return plan
        }.value
        let plan = planBundle

        if plan.isEmpty {
            return LivePublishResult(
                uploadedMediaSlugs: [],
                deletedMediaSlugs: [],
                publishedCount: built.jobs.count,
                skippedNoChanges: true,
                publishedAt: previousState?.lastPublishedAt ?? Date()
            )
        }

        var updatedRecords = priorRecords
        var finalDimensionsBySlug: [String: (width: Int, height: Int)] = [:]
        for job in built.jobs {
            if let existing = priorRecords[job.slug] {
                finalDimensionsBySlug[job.slug] = (existing.width, existing.height)
            }
        }

        let jobsBySlug = Dictionary(built.jobs.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        let totalToUpload = plan.slugsNeedingMediaUpload.count
        var uploadedSlugs: [String] = []
        var skippedMediaSlugs = Set<String>()

        let checkpointSize = 20
        let concurrencyLimit = 4
        var checkpointStart = 0
        var lastPublishedAt = Date()

        while checkpointStart < totalToUpload {
            try Task.checkCancellation()
            let checkpointEnd = min(checkpointStart + checkpointSize, totalToUpload)
            let checkpointSlice = Array(plan.slugsNeedingMediaUpload[checkpointStart..<checkpointEnd])
            var subStart = 0

            while subStart < checkpointSlice.count {
                try Task.checkCancellation()
                let subEnd = min(subStart + concurrencyLimit, checkpointSlice.count)
                let miniBatch = Array(checkpointSlice[subStart..<subEnd])

                var loadedBatch: [(job: WebPlateJob, image: CGImage)] = []
                for slug in miniBatch {
                    guard let job = jobsBySlug[slug] else { continue }
                    let globalIdx = checkpointStart + subStart + loadedBatch.count + 1
                    onStatus?("Uploading \(slug) (\(min(globalIdx, totalToUpload))/\(totalToUpload))")

                    guard let fullImage = await loadFullResolutionImage(
                        job.heroLocalIdentifier,
                        allowNetworkDownload
                    ) else {
                        if totalToUpload == 1 {
                            throw LivePublishError.missingFullResolutionImage(slug: slug)
                        }
                        skippedMediaSlugs.insert(slug)
                        continue
                    }
                    loadedBatch.append((job, fullImage))
                }

                let results = try await withThrowingTaskGroup(
                    of: (slug: String, width: Int, height: Int, fingerprint: String)?.self
                ) { group in
                    for (job, fullImage) in loadedBatch {
                        group.addTask {
                            try Task.checkCancellation()
                            let variants = try await WebPlateBuilder.renderVariants(
                                image: fullImage,
                                framing: job.framing
                            )
                            try await self.uploadJPEG(variants.master.data, slug: job.slug, variant: "master.jpg", baseURL: baseURL, token: trimmedToken)
                            try await self.uploadJPEG(variants.w1600.data, slug: job.slug, variant: "1600.jpg", baseURL: baseURL, token: trimmedToken)
                            try await self.uploadJPEG(variants.w800.data, slug: job.slug, variant: "800.jpg", baseURL: baseURL, token: trimmedToken)
                            return (job.slug, variants.master.width, variants.master.height, job.imageFingerprint)
                        }
                    }

                    var completed: [(slug: String, width: Int, height: Int, fingerprint: String)] = []
                    while let next = try await group.next() {
                        if let next {
                            completed.append(next)
                        }
                    }
                    return completed
                }

                for item in results {
                    uploadedSlugs.append(item.slug)
                    finalDimensionsBySlug[item.slug] = (item.width, item.height)
                    updatedRecords[item.slug] = LiveSyncSpecimenRecord(
                        slug: item.slug,
                        imageFingerprint: item.fingerprint,
                        width: item.width,
                        height: item.height
                    )
                }

                subStart = subEnd
            }

            // Persist a live checkpoint manifest every 20 uploaded plates so long batches show up immediately.
            let isFinalCheckpoint = checkpointEnd >= totalToUpload
            if !isFinalCheckpoint && !uploadedSlugs.isEmpty {
                lastPublishedAt = Date()
                let checkpointRecords = updatedRecords
                let checkpointDims = finalDimensionsBySlug
                let checkpointSkipped = skippedMediaSlugs
                let checkpointPublishDate = lastPublishedAt
                let (checkpointCount, manifestData, checkpointState) = try await Task.detached(priority: .utility) {
                    let checkpointJobs = jobsSnapshot.filter {
                        checkpointRecords[$0.slug] != nil && !checkpointSkipped.contains($0.slug)
                    }
                    let checkpointBundleSpecimens = checkpointJobs.map { job in
                        let dims = checkpointDims[job.slug] ?? (1, 1)
                        return WebPlateBuilder.makeBundleSpecimen(job: job, width: dims.width, height: dims.height)
                    }
                    let checkpointSummary = mlContext.map {
                        WebPlateBuilder.buildMLSummary(jobs: checkpointJobs, mlContext: $0)
                    }
                    let checkpointDoc = WebBundleDocument(
                        schemaVersion: 1,
                        exportedAt: checkpointPublishDate,
                        taxonomyVersion: taxonomyVersion,
                        gpsPolicy: gpsPolicy,
                        specimens: checkpointBundleSpecimens,
                        mlSummary: checkpointSummary
                    )
                    let data = try WebBundleCodec.encode(checkpointDoc)
                    let state = LiveSyncState(
                        endpointURL: normalizedEndpoint,
                        uploadedBySlug: checkpointRecords,
                        lastManifestHash: nil,
                        lastPublishedAt: checkpointPublishDate
                    )
                    return (checkpointBundleSpecimens.count, data, state)
                }.value
                onStatus?("Checkpoint manifest (\(checkpointCount) plates)")
                try await uploadManifest(manifestData, baseURL: baseURL, token: trimmedToken)
                try await Task.detached(priority: .utility) {
                    try self.saveState(checkpointState)
                }.value
            }

            checkpointStart = checkpointEnd
        }

        let publishableJobsSnapshot = jobsSnapshot.filter {
            !skippedMediaSlugs.contains($0.slug) && (updatedRecords[$0.slug] != nil || forceFullUpload)
        }
        let publishedAt = Date()
        let finalDimsSnapshot = finalDimensionsBySlug
        let needsUploadManifest = plan.needsManifestUpload || !uploadedSlugs.isEmpty
        let finalSkippedSnapshot = skippedMediaSlugs

        let finalBundle = try await Task.detached(priority: .utility) {
            let finalBundleSpecimens: [BundleSpecimen] = publishableJobsSnapshot.map { job in
                let dims = finalDimsSnapshot[job.slug] ?? (1, 1)
                return WebPlateBuilder.makeBundleSpecimen(job: job, width: dims.width, height: dims.height)
            }
            let finalMLSummary = mlContext.map {
                WebPlateBuilder.buildMLSummary(jobs: publishableJobsSnapshot, mlContext: $0)
            }
            let finalManifestHash = try LiveSyncEngine.manifestHash(
                taxonomyVersion: taxonomyVersion,
                gpsPolicy: gpsPolicy,
                specimens: finalBundleSpecimens,
                mlSummary: finalMLSummary
            )
            let manifestData: Data?
            if needsUploadManifest {
                let doc = WebBundleDocument(
                    schemaVersion: 1,
                    exportedAt: publishedAt,
                    taxonomyVersion: taxonomyVersion,
                    gpsPolicy: gpsPolicy,
                    specimens: finalBundleSpecimens,
                    mlSummary: finalMLSummary
                )
                manifestData = try WebBundleCodec.encode(doc)
            } else {
                manifestData = nil
            }
            return (finalBundleSpecimens.count, finalManifestHash, manifestData)
        }.value

        if let manifestData = finalBundle.2 {
            onStatus?("Publishing manifest (\(finalBundle.0) plates)")
            try await uploadManifest(manifestData, baseURL: baseURL, token: trimmedToken)
        }

        // Delete removed R2 plates only after manifest no longer references them.
        for slug in plan.slugsNeedingMediaDelete {
            onStatus?("Removing \(slug)")
            try await deleteMedia(slug: slug, baseURL: baseURL, token: trimmedToken)
            updatedRecords.removeValue(forKey: slug)
        }

        // Clear any stale entries on endpoint change.
        if previousState?.endpointURL != normalizedEndpoint {
            let activeSet = Set(publishableJobsSnapshot.map(\.slug))
            updatedRecords = updatedRecords.filter { activeSet.contains($0.key) }
        }

        let nextState = LiveSyncState(
            endpointURL: normalizedEndpoint,
            uploadedBySlug: updatedRecords,
            lastManifestHash: finalSkippedSnapshot.isEmpty ? finalBundle.1 : nil,
            lastPublishedAt: publishedAt
        )
        try await Task.detached(priority: .utility) {
            try self.saveState(nextState)
        }.value

        return LivePublishResult(
            uploadedMediaSlugs: uploadedSlugs,
            deletedMediaSlugs: plan.slugsNeedingMediaDelete,
            publishedCount: finalBundle.0,
            skippedNoChanges: false,
            publishedAt: publishedAt
        )
    }

    public func testConnection(endpointURL: String, token: String) async throws -> (count: Int, exportedAt: String?) {
        let baseURL = try validatedBaseURL(endpointURL)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw LivePublishError.missingToken
        }

        let url = baseURL.appendingPathComponent("api/publish/status")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await transport.send(request)
        try ensureSuccess(response: response, data: data)

        let decoded = try JSONDecoder().decode(PublishStatusPayload.self, from: data)
        return (decoded.count, decoded.exportedAt)
    }

    private func validatedBaseURL(_ rawValue: String) throws -> URL {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = url.host,
              !host.isEmpty else {
            throw LivePublishError.invalidEndpoint(rawValue)
        }
        return url
    }

    private func uploadJPEG(
        _ data: Data,
        slug: String,
        variant: String,
        baseURL: URL,
        token: String
    ) async throws {
        let url = baseURL
            .appendingPathComponent("api/publish/media")
            .appendingPathComponent(slug)
            .appendingPathComponent(variant)
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.httpBody = data
        request.timeoutInterval = 60
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (resData, response) = try await transport.send(request)
        try ensureSuccess(response: response, data: resData)
    }

    private func uploadManifest(
        _ data: Data,
        baseURL: URL,
        token: String
    ) async throws {
        let url = baseURL.appendingPathComponent("api/publish/manifest")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.httpBody = data
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (resData, response) = try await transport.send(request)
        try ensureSuccess(response: response, data: resData)
    }

    private func deleteMedia(
        slug: String,
        baseURL: URL,
        token: String
    ) async throws {
        let url = baseURL
            .appendingPathComponent("api/publish/media")
            .appendingPathComponent(slug)
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (resData, response) = try await transport.send(request)
        try ensureSuccess(response: response, data: resData)
    }

    private func ensureSuccess(response: HTTPURLResponse, data: Data) throws {
        guard (200...299).contains(response.statusCode) else {
            let parsed = try? JSONDecoder().decode(ErrorMessagePayload.self, from: data)
            let msg = parsed?.error ?? String(data: data, encoding: .utf8) ?? "Request failed."
            throw LivePublishError.httpError(status: response.statusCode, message: msg)
        }
    }
}
