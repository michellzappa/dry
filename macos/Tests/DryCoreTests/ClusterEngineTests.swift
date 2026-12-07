@testable import DryCore
import Foundation
import XCTest

final class ClusterEngineTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_765_000_000)

    func testBurstWithinThresholdsClustersTogether() {
        let captures = [
            makeCapture(id: "a1", offsetSeconds: 0, lat: 52.36760, lon: 4.90410),
            makeCapture(id: "a2", offsetSeconds: 18, lat: 52.36762, lon: 4.90412),
            makeCapture(id: "a3", offsetSeconds: 40, lat: 52.36761, lon: 4.90414)
        ]

        let clusters = ClusterEngine.cluster(captures)
        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].id, "a1")
        XCTAssertEqual(clusters[0].captures.map(\.localIdentifier), ["a1", "a2", "a3"])
        XCTAssertEqual(clusters[0].timeSpanSeconds, 40, accuracy: 0.01)
    }

    func testAnchorClusteringPreventsStreetChaining() {
        // Each step moves ~10m north (~0.00009 deg latitude) and 45s forward.
        // Anchor is a1 at 0s / 0m.
        // a2 (45s, ~10m) matches a1.
        // a3 (90s, ~20m) exceeds 15m from a1, so it starts a new anchor.
        // a4 (135s, ~30m) matches a3 (45s, ~10m from a3).
        let captures = [
            makeCapture(id: "a1", offsetSeconds: 0, lat: 52.36000, lon: 4.89000),
            makeCapture(id: "a2", offsetSeconds: 45, lat: 52.36009, lon: 4.89000),
            makeCapture(id: "a3", offsetSeconds: 90, lat: 52.36018, lon: 4.89000),
            makeCapture(id: "a4", offsetSeconds: 135, lat: 52.36027, lon: 4.89000)
        ]

        let clusters = ClusterEngine.cluster(captures)
        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].captures.map(\.localIdentifier), ["a1", "a2"])
        XCTAssertEqual(clusters[1].captures.map(\.localIdentifier), ["a3", "a4"])
    }

    func testMissingGPSFallbackWindow() {
        let captures = [
            makeCapture(id: "m1", offsetSeconds: 0, lat: nil, lon: nil),
            makeCapture(id: "m2", offsetSeconds: 10, lat: nil, lon: nil),
            makeCapture(id: "m3", offsetSeconds: 25, lat: nil, lon: nil)
        ]

        let clusters = ClusterEngine.cluster(captures)
        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].captures.map(\.localIdentifier), ["m1", "m2"])
        XCTAssertEqual(clusters[1].captures.map(\.localIdentifier), ["m3"])
    }

    func testUnsortedInputClustersDeterministically() {
        let captures = [
            makeCapture(id: "c2", offsetSeconds: 20, lat: 52.36761, lon: 4.90411),
            makeCapture(id: "c3", offsetSeconds: 300, lat: 52.37000, lon: 4.91000),
            makeCapture(id: "c1", offsetSeconds: 0, lat: 52.36760, lon: 4.90410)
        ]

        let clusters = ClusterEngine.cluster(captures)
        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].id, "c1")
        XCTAssertEqual(clusters[0].captures.map(\.localIdentifier), ["c1", "c2"])
        XCTAssertEqual(clusters[1].id, "c3")
    }

    func testCameraSignatureSummaryAggregation() {
        let proExif = ExtractedExif(
            cameraModel: "iPhone 15 Pro",
            lensModel: "5x Lens",
            focalLength35mm: 120,
            digitalZoomRatio: 1.0,
            orientedPixelWidth: 4032,
            orientedPixelHeight: 3024,
            profile: .iphone15Pro5x
        )
        let airExif = ExtractedExif(
            cameraModel: "iPhone Air",
            lensModel: "2x Digital",
            focalLength35mm: 48,
            digitalZoomRatio: 2.0,
            orientedPixelWidth: 4032,
            orientedPixelHeight: 3024,
            profile: .iphoneAir2x
        )

        let captures = [
            makeCapture(id: "p1", offsetSeconds: 0, lat: nil, lon: nil, exif: proExif),
            makeCapture(id: "p2", offsetSeconds: 10, lat: nil, lon: nil, exif: proExif),
            makeCapture(id: "r1", offsetSeconds: 50, lat: nil, lon: nil, exif: airExif)
        ]

        let summaries = ClusterEngine.summarizeSignatures(captures)
        XCTAssertEqual(summaries.count, 2)
        XCTAssertEqual(summaries[0].cameraModel, "iPhone 15 Pro")
        XCTAssertEqual(summaries[0].count, 2)
        XCTAssertEqual(summaries[1].cameraModel, "iPhone Air")
        XCTAssertEqual(summaries[1].count, 1)
    }

    private func makeCapture(
        id: String,
        offsetSeconds: TimeInterval,
        lat: Double?,
        lon: Double?,
        exif: ExtractedExif? = nil
    ) -> SpikeAssetRecord {
        SpikeAssetRecord(
            localIdentifier: id,
            creationDate: baseDate.addingTimeInterval(offsetSeconds),
            latitude: lat,
            longitude: lon,
            rawPixelWidth: 4032,
            rawPixelHeight: 3024,
            exifStatus: exif == nil ? .pending : .extracted,
            exif: exif
        )
    }
}
