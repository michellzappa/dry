import CoreGraphics
@testable import DryAppUI
import DryCore
import Foundation
import os
import SwiftData
import XCTest

private struct RecordedHTTPRequest: Sendable {
    let method: String
    let path: String
    let authorization: String?
    let contentType: String?
    let bodyPrefix: [UInt8]
}

private final class MockLivePublishTransport: LivePublishTransport, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<[RecordedHTTPRequest]>(initialState: [])

    var requests: [RecordedHTTPRequest] {
        lock.withLock { $0 }
    }

    func reset() {
        lock.withLock { $0.removeAll() }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        let path = request.url?.path ?? ""
        let prefix = Array((request.httpBody ?? Data()).prefix(4))
        let recorded = RecordedHTTPRequest(
            method: request.httpMethod ?? "GET",
            path: path,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            bodyPrefix: prefix
        )
        lock.withLock { $0.append(recorded) }

        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://dry.michellzappa.com")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (Data(#"{"ok":true}"#.utf8), response)
    }
}

@MainActor
final class LivePublishServiceTests: XCTestCase {
    private func makeSyntheticCGImage(width: Int = 200, height: Int = 250) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw XCTSkip("Could not create synthetic CGContext.")
        }
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            throw XCTSkip("Could not render synthetic CGImage.")
        }
        return image
    }

    func testIncrementalMediaManifestAndDeleteOrdering() async throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let capture = Capture(
            localIdentifier: "cap-001",
            creationDate: now,
            latitude: 52.356962,
            longitude: 4.888580,
            orientedPixelWidth: 200,
            orientedPixelHeight: 250,
            exifStatus: .extracted,
            cameraModel: "iPhone 15 Pro",
            cameraProfile: .iphone15Pro5x
        )
        let specimen = Specimen(
            slug: "dry-0001",
            status: .curated,
            capturedAt: now,
            curatedAt: now,
            heroCaptureId: "cap-001",
            bikeBrand: "vanmoof",
            cropX: 0.0,
            cropY: 0.0,
            cropWidth: 1.0,
            cropHeight: 1.0,
            aspectRatio: .fourByFive
        )
        context.insert(specimen)
        context.insert(capture)
        capture.specimen = specimen
        specimen.captures.append(capture)
        try context.save()

        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-live-state-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempStateURL) }

        let transport = MockLivePublishTransport()
        let service = LivePublishService(stateURL: tempStateURL, transport: transport)
        let taxonomy = TaxonomyCatalog(
            version: 1,
            bagOrigin: [],
            bagType: [],
            bagColor: [],
            bikeBrand: [],
            integrity: [],
            cameraProfile: [],
            aspectRatios: []
        )
        let syntheticImage = try makeSyntheticCGImage()

        // 1. Curate: upload master, 1600, 800 JPEGs BEFORE manifest
        let res1 = try await service.publish(
            specimens: [specimen],
            taxonomy: taxonomy,
            geoResolver: nil,
            endpointURL: "https://dry.michellzappa.com",
            token: "test-token-1234567890",
            gpsPolicy: .coarsen150m,
            resolutionFloorPx: 1600,
            allowNetworkDownload: false,
            loadFullResolutionImage: { _, _ in syntheticImage }
        )
        XCTAssertFalse(res1.skippedNoChanges)
        XCTAssertEqual(res1.uploadedMediaSlugs, ["dry-0001"])

        let reqs1 = transport.requests
        XCTAssertEqual(
            reqs1.map { "\($0.method) \($0.path)" },
            [
                "PUT /api/publish/media/dry-0001/master.jpg",
                "PUT /api/publish/media/dry-0001/1600.jpg",
                "PUT /api/publish/media/dry-0001/800.jpg",
                "PUT /api/publish/manifest"
            ]
        )
        XCTAssertTrue(reqs1.allSatisfy { $0.authorization == "Bearer test-token-1234567890" })
        for mediaReq in reqs1.prefix(3) {
            XCTAssertEqual(mediaReq.contentType, "image/jpeg")
            XCTAssertEqual(Array(mediaReq.bodyPrefix.prefix(3)), [0xFF, 0xD8, 0xFF])
        }

        // 2. Tag-only update: skips media PUTs and sends ONLY manifest
        transport.reset()
        specimen.bikeBrand = "cowboy"
        try context.save()

        let res2 = try await service.publish(
            specimens: [specimen],
            taxonomy: taxonomy,
            geoResolver: nil,
            endpointURL: "https://dry.michellzappa.com",
            token: "test-token-1234567890",
            gpsPolicy: .coarsen150m,
            resolutionFloorPx: 1600,
            allowNetworkDownload: false,
            loadFullResolutionImage: { _, _ in syntheticImage }
        )
        XCTAssertFalse(res2.skippedNoChanges)
        XCTAssertEqual(res2.uploadedMediaSlugs, [])
        XCTAssertEqual(
            transport.requests.map { "\($0.method) \($0.path)" },
            ["PUT /api/publish/manifest"]
        )

        // 3. Archive specimen: updates manifest BEFORE deleting R2 media
        transport.reset()
        specimen.status = .archived
        try context.save()

        let res3 = try await service.publish(
            specimens: [specimen],
            taxonomy: taxonomy,
            geoResolver: nil,
            endpointURL: "https://dry.michellzappa.com",
            token: "test-token-1234567890",
            gpsPolicy: .coarsen150m,
            resolutionFloorPx: 1600,
            allowNetworkDownload: false,
            loadFullResolutionImage: { _, _ in syntheticImage }
        )
        XCTAssertFalse(res3.skippedNoChanges)
        XCTAssertEqual(res3.deletedMediaSlugs, ["dry-0001"])
        XCTAssertEqual(
            transport.requests.map { "\($0.method) \($0.path)" },
            [
                "PUT /api/publish/manifest",
                "DELETE /api/publish/media/dry-0001"
            ]
        )
    }

    func testDebouncedScheduleLivePublishDoesNotSelfCancel() async throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let suiteName = "dry-test-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-live-debounce-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempStateURL) }

        let transport = MockLivePublishTransport()
        let publishService = LivePublishService(stateURL: tempStateURL, transport: transport)
        let seedState = LiveSyncState(
            endpointURL: PhotoIngestionService.defaultLiveEndpoint,
            uploadedBySlug: [
                "dry-0001": LiveSyncSpecimenRecord(
                    slug: "dry-0001",
                    imageFingerprint: "fp-seed",
                    width: 1600,
                    height: 2000
                )
            ]
        )
        try publishService.saveState(seedState)

        let ingestionService = PhotoIngestionService(
            modelContext: container.mainContext,
            livePublishService: publishService,
            observeLibraryChanges: false,
            enableLivePublish: true,
            enableBagML: false,
            defaults: testDefaults,
            livePublishDebounceDuration: .milliseconds(25),
            publishTokenProvider: { "test-token-1234567890" }
        )

        ingestionService.scheduleLivePublish()

        for _ in 0..<80 {
            try await Task.sleep(for: .milliseconds(25))
            if !ingestionService.isLivePublishing && transport.requests.count >= 2 {
                break
            }
        }

        XCTAssertNil(ingestionService.livePublishError)
        XCTAssertEqual(
            transport.requests.map { "\($0.method) \($0.path)" },
            [
                "PUT /api/publish/manifest",
                "DELETE /api/publish/media/dry-0001"
            ]
        )
        XCTAssertNotNil(ingestionService.lastLivePublishAt)
    }
}
