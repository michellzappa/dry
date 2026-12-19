@testable import DryCore
import Foundation
import XCTest

final class ClusterEngineTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_765_000_000)

    func testBurstWithinThresholdsClustersTogether() {
        let groups = cluster([
            point(0, lat: 52.36760, lon: 4.90410),
            point(18, lat: 52.36762, lon: 4.90412),
            point(40, lat: 52.36761, lon: 4.90414)
        ])
        XCTAssertEqual(groups, [[0, 1, 2]])
    }

    func testAnchorClusteringPreventsStreetChaining() {
        // Each step moves ~10m north and 45s forward.
        // p1 joins p0. p2 is ~20m from the anchor p0, so it starts a new Specimen.
        // p3 is ~10m from its anchor p2, so it joins p2.
        let groups = cluster([
            point(0, lat: 52.36000, lon: 4.89000),
            point(45, lat: 52.36009, lon: 4.89000),
            point(90, lat: 52.36018, lon: 4.89000),
            point(135, lat: 52.36027, lon: 4.89000)
        ])
        XCTAssertEqual(groups, [[0, 1], [2, 3]])
    }

    func testMissingGPSFallbackWindow() {
        let groups = cluster([
            point(0, lat: nil, lon: nil),
            point(10, lat: nil, lon: nil),
            point(25, lat: nil, lon: nil)
        ])
        XCTAssertEqual(groups, [[0, 1], [2]])
    }

    func testTimeLimitAppliesEvenAtSamePlace() {
        let anchor = point(0, lat: 52.36760, lon: 4.90410)
        XCTAssertTrue(ClusterEngine.matches(point(90, lat: 52.36760, lon: 4.90410), anchor: anchor))
        XCTAssertFalse(ClusterEngine.matches(point(91, lat: 52.36760, lon: 4.90410), anchor: anchor))
    }

    func testLockedAnchorsNeverMatch() {
        let anchors: [ClusterPoint?] = [point(0, lat: 52.36760, lon: 4.90410), nil]
        let next = point(5, lat: 52.36760, lon: 4.90410)
        XCTAssertEqual(ClusterEngine.matchingAnchorIndex(for: next, anchors: anchors), 0)
        XCTAssertNil(ClusterEngine.matchingAnchorIndex(for: next, anchors: [nil, nil]))
    }

    func testCustomThresholds() {
        let config = ClusterConfig(maxTimeDelta: 30, maxDistanceMeters: 5, missingGPSTimeDelta: 5)
        let anchor = point(0, lat: 52.36000, lon: 4.89000)
        XCTAssertFalse(ClusterEngine.matches(point(20, lat: 52.36009, lon: 4.89000), anchor: anchor, config: config))
        XCTAssertFalse(ClusterEngine.matches(point(40, lat: 52.36000, lon: 4.89000), anchor: anchor, config: config))
    }

    /// Mirrors how PhotoIngestionService assigns new Captures in date order:
    /// join the newest matching anchor, or start a new Specimen.
    private func cluster(_ points: [ClusterPoint]) -> [[Int]] {
        var anchors: [ClusterPoint?] = []
        var groups: [[Int]] = []
        for (index, point) in points.enumerated() {
            if let match = ClusterEngine.matchingAnchorIndex(for: point, anchors: anchors) {
                groups[match].append(index)
            } else {
                anchors.append(point)
                groups.append([index])
            }
        }
        return groups
    }

    func testLookCheckKeepsDifferentBikesApart() {
        XCTAssertTrue(ClusterEngine.looksAlike(distances: []))
        XCTAssertTrue(ClusterEngine.looksAlike(distances: [1.2, 0.5]))
        XCTAssertFalse(ClusterEngine.looksAlike(distances: [0.95, 1.1]))
    }

    func testAllMatchingAnchorsNewestFirst() {
        let anchors: [ClusterPoint?] = [
            point(0, lat: 52.3571, lon: 4.8958),
            nil,
            point(7, lat: 52.3571, lon: 4.8958)
        ]
        let next = point(9, lat: 52.3571, lon: 4.8958)
        XCTAssertEqual(ClusterEngine.matchingAnchorIndices(for: next, anchors: anchors), [2, 0])
    }

    private func point(_ offsetSeconds: TimeInterval, lat: Double?, lon: Double?) -> ClusterPoint {
        ClusterPoint(date: baseDate.addingTimeInterval(offsetSeconds), latitude: lat, longitude: lon)
    }
}
