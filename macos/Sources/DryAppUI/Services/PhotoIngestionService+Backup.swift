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

// SwiftData saves, dry-library-backup.json, and the app-status.json snapshot.
extension PhotoIngestionService {
    func persistAndBackup() {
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

    func scheduleBackupAndStatusWrite() {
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

    func writeBackupAndStatusOffMain() async {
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

    func writeBackupAndStatusNow() {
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

    var livePublishStatusDescription: String {
        switch livePublishStatus {
        case .disabled: return "disabled"
        case .missingToken: return "missing_token"
        case .idle(let syncedCount, _): return "idle:\(syncedCount)"
        case .syncing(let detail): return "syncing:\(detail)"
        case .error(let msg): return "error:\(msg)"
        }
    }

    func buildStatusSnapshot() -> DryAppStatusSnapshot? {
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

    nonisolated static func writeStatusSnapshotFile(_ snapshot: DryAppStatusSnapshot, to url: URL) {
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
