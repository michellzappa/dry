import CoreLocation
import DryCore
import Foundation
import Observation
import os
import Photos
import SwiftData

// Live publishing to dry.michellzappa.com through LivePublishService.
extension PhotoIngestionService {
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

    func runLivePublish(forceFullUpload: Bool) async {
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
}
