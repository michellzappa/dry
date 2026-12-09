@testable import DryCore
import Foundation
import XCTest

final class BackupCodecTests: XCTestCase {
    func testLibraryBackupRoundTrip() throws {
        let specimenId = UUID()
        let presetId = UUID()
        let now = Date(timeIntervalSince1970: 1_765_100_000)

        let backup = LibraryBackup(
            backupVersion: 1,
            exportedAt: now,
            albumTitle: "BikeBags",
            specimens: [
                SpecimenBackup(
                    id: specimenId,
                    slug: "dry-0001",
                    status: .curated,
                    capturedAt: now,
                    curatedAt: now,
                    heroCaptureId: "cap-1",
                    clusterLocked: true,
                    buurtCode: "KE01",
                    buurtName: "Frans Halsbuurt",
                    wijkCode: "KE",
                    wijkName: "Oude Pijp",
                    stadsdeelCode: "K",
                    stadsdeelName: "Zuid",
                    neighborhoodOverride: nil,
                    geoStatus: .resolved,
                    bikeBrand: "vanmoof",
                    bagOrigin: "albert-heijn",
                    bagType: "grocery",
                    bagColor: "blue",
                    integrity: .intact,
                    notes: "Test note",
                    cropX: 0.1,
                    cropY: 0.1,
                    cropWidth: 0.8,
                    cropHeight: 0.75,
                    rotationDegrees: 1.5,
                    aspectRatio: .fourByFive
                )
            ],
            captures: [
                CaptureBackup(
                    localIdentifier: "cap-1",
                    cloudIdentifier: "cloud-1",
                    originalFilename: "IMG_1987.HEIC",
                    creationDate: now,
                    latitude: 52.356962,
                    longitude: 4.888580,
                    horizontalAccuracy: 5.0,
                    orientedPixelWidth: 3024,
                    orientedPixelHeight: 4032,
                    exifStatus: .extracted,
                    missingFromPhotos: false,
                    cameraModel: "iPhone Air",
                    lensModel: "iPhone Air back camera 5.96mm f/1.6",
                    focalLengthMm: 5.96,
                    focalLength35mm: 52,
                    digitalZoomRatio: nil,
                    exposureTime: 0.002,
                    fNumber: 1.6,
                    iso: 80,
                    colorProfileName: "Display P3",
                    cameraProfile: .iphoneAir2x,
                    specimenId: specimenId
                )
            ],
            presets: [
                ExportPresetBackup(
                    id: presetId,
                    name: "Web Archive Default",
                    target: .web,
                    aspectRatio: .fourByFive,
                    longEdgePx: 1600,
                    bleedMm: 0,
                    dpi: 72,
                    colorSpace: .srgb,
                    format: .jpeg,
                    gpsPolicy: .coarsen150m
                )
            ]
        )

        let data = try LibraryBackupCodec.encode(backup)
        let decoded = try LibraryBackupCodec.decode(data)
        XCTAssertEqual(decoded, backup)
    }

    func testBackupWithLegacyPendingSuggestionStillDecodes() throws {
        let backup = LibraryBackup(
            backupVersion: 1,
            exportedAt: Date(timeIntervalSince1970: 1_765_100_000),
            albumTitle: "BikeBags",
            specimens: [
                SpecimenBackup(
                    id: UUID(),
                    slug: nil,
                    status: .inbox,
                    capturedAt: Date(timeIntervalSince1970: 1_765_100_000),
                    curatedAt: nil,
                    heroCaptureId: nil,
                    clusterLocked: false,
                    buurtCode: nil,
                    buurtName: nil,
                    wijkCode: nil,
                    wijkName: nil,
                    stadsdeelCode: nil,
                    stadsdeelName: nil,
                    neighborhoodOverride: nil,
                    geoStatus: .missingCoordinates,
                    bikeBrand: nil,
                    bagOrigin: nil,
                    bagType: nil,
                    bagColor: nil,
                    integrity: nil,
                    notes: nil,
                    cropX: 0,
                    cropY: 0,
                    cropWidth: 1,
                    cropHeight: 1,
                    rotationDegrees: 0,
                    aspectRatio: .fourByFive
                )
            ],
            captures: [],
            presets: []
        )

        // Backups written before the cloud AI path was removed carry a pendingSuggestion key.
        let encoded = try LibraryBackupCodec.encode(backup)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var specimens = try XCTUnwrap(object["specimens"] as? [[String: Any]])
        specimens[0]["pendingSuggestion"] = ["modelId": "legacy", "confidenceByField": [String: Double]()]
        object["specimens"] = specimens
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        XCTAssertEqual(try LibraryBackupCodec.decode(legacyData), backup)
    }
}
