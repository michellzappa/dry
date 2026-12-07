import CryptoKit
import Foundation

/// Per-slug media fingerprint and rendered dimensions stored in live-sync-state.json.
public struct LiveSyncSpecimenRecord: Codable, Equatable, Sendable {
    public let slug: String
    public let imageFingerprint: String
    public let width: Int
    public let height: Int

    public init(slug: String, imageFingerprint: String, width: Int, height: Int) {
        self.slug = slug
        self.imageFingerprint = imageFingerprint
        self.width = width
        self.height = height
    }
}

/// Persistent incremental publish state stored outside SwiftData.
public struct LiveSyncState: Codable, Equatable, Sendable {
    public var endpointURL: String
    public var uploadedBySlug: [String: LiveSyncSpecimenRecord]
    public var lastManifestHash: String?
    public var lastPublishedAt: Date?

    public init(
        endpointURL: String,
        uploadedBySlug: [String: LiveSyncSpecimenRecord] = [:],
        lastManifestHash: String? = nil,
        lastPublishedAt: Date? = nil
    ) {
        self.endpointURL = endpointURL
        self.uploadedBySlug = uploadedBySlug
        self.lastManifestHash = lastManifestHash
        self.lastPublishedAt = lastPublishedAt
    }
}

/// Candidate curated Specimen input for planning an incremental live publish.
public struct LiveSpecimenSyncInput: Equatable, Sendable {
    public let slug: String
    public let imageFingerprint: String
    public let specimenPayload: BundleSpecimen

    public init(slug: String, imageFingerprint: String, specimenPayload: BundleSpecimen) {
        self.slug = slug
        self.imageFingerprint = imageFingerprint
        self.specimenPayload = specimenPayload
    }
}

/// Computed delta of media uploads, media deletions, and manifest publish.
public struct LiveSyncPlan: Equatable, Sendable {
    public let slugsNeedingMediaUpload: [String]
    public let slugsNeedingMediaDelete: [String]
    public let needsManifestUpload: Bool
    public let manifestHash: String

    public init(
        slugsNeedingMediaUpload: [String],
        slugsNeedingMediaDelete: [String],
        needsManifestUpload: Bool,
        manifestHash: String
    ) {
        self.slugsNeedingMediaUpload = slugsNeedingMediaUpload
        self.slugsNeedingMediaDelete = slugsNeedingMediaDelete
        self.needsManifestUpload = needsManifestUpload
        self.manifestHash = manifestHash
    }

    public var isEmpty: Bool {
        slugsNeedingMediaUpload.isEmpty && slugsNeedingMediaDelete.isEmpty && !needsManifestUpload
    }
}

/// Pure incremental live-publish planning and deterministic fingerprinting.
public enum LiveSyncEngine {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func imageFingerprint(
        heroLocalIdentifier: String,
        framing: FramingState
    ) -> String {
        let cx = String(format: "%.6f", locale: posixLocale, framing.crop.x)
        let cy = String(format: "%.6f", locale: posixLocale, framing.crop.y)
        let cw = String(format: "%.6f", locale: posixLocale, framing.crop.width)
        let ch = String(format: "%.6f", locale: posixLocale, framing.crop.height)
        let rot = String(format: "%.3f", locale: posixLocale, framing.rotationDegrees)
        return "\(heroLocalIdentifier)|\(framing.aspectRatio.rawValue)|\(rot)|\(cx),\(cy),\(cw),\(ch)"
    }

    public static func manifestHash(
        taxonomyVersion: Int,
        gpsPolicy: GPSPolicy,
        specimens: [BundleSpecimen],
        mlSummary: BundleMLSummary? = nil
    ) throws -> String {
        let sorted = specimens.sorted { $0.slug < $1.slug }
        let canonicalDoc = WebBundleDocument(
            schemaVersion: 1,
            exportedAt: Date(timeIntervalSince1970: 0),
            taxonomyVersion: taxonomyVersion,
            gpsPolicy: gpsPolicy,
            specimens: sorted,
            mlSummary: mlSummary
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(canonicalDoc)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func plan(
        endpointURL: String,
        taxonomyVersion: Int,
        gpsPolicy: GPSPolicy,
        inputs: [LiveSpecimenSyncInput],
        previousState: LiveSyncState?,
        forceFullUpload: Bool = false,
        mlSummary: BundleMLSummary? = nil
    ) throws -> LiveSyncPlan {
        let sortedInputs = inputs.sorted { $0.slug < $1.slug }
        let currentBySlug = Dictionary(
            sortedInputs.map { ($0.slug, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let priorRecords = previousState?.uploadedBySlug ?? [:]
        let endpointChanged = previousState == nil || previousState?.endpointURL != endpointURL

        var toUpload: [String] = []
        if endpointChanged || forceFullUpload {
            toUpload = sortedInputs.map(\.slug)
        } else {
            for input in sortedInputs {
                guard let prev = priorRecords[input.slug],
                      prev.imageFingerprint == input.imageFingerprint,
                      prev.width > 0,
                      prev.height > 0 else {
                    toUpload.append(input.slug)
                    continue
                }
            }
        }

        let toDelete = priorRecords.keys
            .filter { currentBySlug[$0] == nil }
            .sorted()

        let hash = try manifestHash(
            taxonomyVersion: taxonomyVersion,
            gpsPolicy: gpsPolicy,
            specimens: sortedInputs.map(\.specimenPayload),
            mlSummary: mlSummary
        )

        let needsManifest: Bool
        if sortedInputs.isEmpty && priorRecords.isEmpty && !forceFullUpload {
            needsManifest = false
        } else {
            needsManifest = forceFullUpload ||
                !toUpload.isEmpty ||
                !toDelete.isEmpty ||
                endpointChanged ||
                previousState?.lastManifestHash != hash
        }

        return LiveSyncPlan(
            slugsNeedingMediaUpload: toUpload,
            slugsNeedingMediaDelete: toDelete,
            needsManifestUpload: needsManifest,
            manifestHash: hash
        )
    }
}
