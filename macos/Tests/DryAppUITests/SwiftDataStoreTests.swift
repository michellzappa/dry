@testable import DryAppUI
import DryCore
import Foundation
import SwiftData
import XCTest

@MainActor
final class SwiftDataStoreTests: XCTestCase {
    func testInMemoryContainerSeedsDefaultPresets() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let presets = try container.mainContext.fetch(
            FetchDescriptor<ExportPreset>(sortBy: [SortDescriptor(\.name)])
        )
        XCTAssertEqual(presets.count, 2)
        XCTAssertEqual(presets.map(\.name), ["A5 Zine 3mm Bleed", "Web Archive Default"])
    }

    func testSafeMergeWithNullifyAndSplitLock() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry.tests.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        let service = PhotoIngestionService(
            modelContext: context,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: false,
            defaults: isolatedDefaults
        )

        let now = Date()
        let cap1 = Capture(
            localIdentifier: "id-1",
            creationDate: now,
            orientedPixelWidth: 3024,
            orientedPixelHeight: 4032,
            exifStatus: .extracted,
            cameraProfile: .iphoneAir2x
        )
        let cap2 = Capture(
            localIdentifier: "id-2",
            creationDate: now.addingTimeInterval(30),
            orientedPixelWidth: 3024,
            orientedPixelHeight: 4032,
            exifStatus: .extracted,
            cameraProfile: .iphone15Pro5x
        )

        let spec1 = Specimen(capturedAt: now, heroCaptureId: "id-1")
        let spec2 = Specimen(capturedAt: now.addingTimeInterval(30), heroCaptureId: "id-2")

        context.insert(spec1)
        context.insert(spec2)
        context.insert(cap1)
        context.insert(cap2)
        cap1.specimen = spec1
        spec1.captures.append(cap1)
        cap2.specimen = spec2
        spec2.captures.append(cap2)
        try context.save()

        // Merge spec2 into spec1 (.nullify must preserve cap2 after deleting spec2).
        service.mergeSpecimen(spec2, into: spec1)

        let specimensAfterMerge = try context.fetch(FetchDescriptor<Specimen>())
        let capturesAfterMerge = try context.fetch(FetchDescriptor<Capture>())
        XCTAssertEqual(specimensAfterMerge.count, 1)
        XCTAssertEqual(capturesAfterMerge.count, 2)
        XCTAssertTrue(specimensAfterMerge[0].clusterLocked)
        XCTAssertEqual(specimensAfterMerge[0].captures.count, 2)

        // Split cap2 back out and verify both clusters are locked.
        let splitSpec = service.splitCapture(cap2, from: spec1)
        XCTAssertNotNil(splitSpec)

        let specimensAfterSplit = try context.fetch(FetchDescriptor<Specimen>())
        XCTAssertEqual(specimensAfterSplit.count, 2)
        XCTAssertTrue(specimensAfterSplit.allSatisfy(\.clusterLocked))
    }

    func testBackupWriteAndRestoreRoundTrip() throws {
        let sourceContainer = try DryModelContainer.makeContainer(inMemory: true)
        let sourceContext = sourceContainer.mainContext
        let backupService = LibraryBackupService()

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let specimen = Specimen(
            slug: "dry-0001",
            status: .curated,
            capturedAt: now,
            curatedAt: now,
            heroCaptureId: "cap-a",
            clusterLocked: true,
            buurtCode: "KE01",
            buurtName: "Frans Halsbuurt",
            wijkCode: "KE",
            wijkName: "Oude Pijp",
            stadsdeelCode: "K",
            stadsdeelName: "Zuid",
            geoStatus: .resolved,
            bikeBrand: "vanmoof",
            bagOrigin: "albert-heijn",
            bagType: "grocery",
            bagColor: "blue",
            integrity: .intact
        )
        let capture = Capture(
            localIdentifier: "cap-a",
            creationDate: now,
            latitude: 52.356962,
            longitude: 4.888580,
            orientedPixelWidth: 3024,
            orientedPixelHeight: 4032,
            exifStatus: .extracted,
            cameraModel: "iPhone Air",
            cameraProfile: .iphoneAir2x
        )
        sourceContext.insert(specimen)
        sourceContext.insert(capture)
        capture.specimen = specimen
        specimen.captures.append(capture)
        try sourceContext.save()

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-backup-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try backupService.writeBackup(context: sourceContext, albumTitle: "BikeBags", to: tempURL)
        let encoded = try Data(contentsOf: tempURL)
        let decoded = try LibraryBackupCodec.decode(encoded)

        let destContainer = try DryModelContainer.makeContainer(inMemory: true)
        let destContext = destContainer.mainContext
        try backupService.restoreBackup(decoded, into: destContext)

        let restoredSpecimens = try destContext.fetch(FetchDescriptor<Specimen>())
        let restoredCaptures = try destContext.fetch(FetchDescriptor<Capture>())
        XCTAssertEqual(restoredSpecimens.count, 1)
        XCTAssertEqual(restoredCaptures.count, 1)
        XCTAssertEqual(restoredSpecimens[0].slug, "dry-0001")
        XCTAssertEqual(restoredSpecimens[0].buurtName, "Frans Halsbuurt")
        XCTAssertEqual(restoredCaptures[0].specimen?.id, restoredSpecimens[0].id)
    }

    func testSuggestionAcceptPreservesExistingHumanFields() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry.tests.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        let service = PhotoIngestionService(
            modelContext: context,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: false,
            defaults: isolatedDefaults
        )

        let now = Date()
        let specimen = Specimen(
            capturedAt: now,
            heroCaptureId: "cap-ai",
            bikeBrand: "vanmoof",
            bagOrigin: nil
        )
        let suggestion = TriageSuggestion(
            crop: NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75),
            bikeBrand: "cowboy",
            bagOrigin: "albert-heijn",
            bagType: "grocery",
            bagColor: "blue",
            integrity: .intact,
            modelId: "test-vision",
            generatedAt: now
        )
        specimen.pendingSuggestionJSON = try JSONEncoder().encode(suggestion)
        context.insert(specimen)
        try context.save()

        service.acceptAllSuggestions(for: specimen)

        XCTAssertEqual(specimen.bikeBrand, "vanmoof")
        XCTAssertEqual(specimen.bagOrigin, "albert-heijn")
        XCTAssertEqual(specimen.bagType, "grocery")
        XCTAssertEqual(specimen.bagColor, "blue")
        XCTAssertEqual(specimen.integrity, .intact)
        XCTAssertEqual(specimen.cropX, 0.1, accuracy: 0.0001)
        XCTAssertNil(specimen.pendingSuggestionJSON)

        service.undo()
        XCTAssertEqual(specimen.bikeBrand, "vanmoof")
        XCTAssertNil(specimen.bagOrigin)
        XCTAssertNotNil(specimen.pendingSuggestionJSON)
    }
}
