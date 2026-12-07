@testable import DryCore
import Foundation
import XCTest

final class LiveSyncEngineTests: XCTestCase {
    private func makeBundleSpecimen(
        slug: String = "dry-0001",
        bikeBrand: String? = "vanmoof",
        width: Int = 1600,
        height: Int = 2000
    ) -> BundleSpecimen {
        let now = Date(timeIntervalSince1970: 1_765_200_000)
        return BundleSpecimen(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            slug: slug,
            capturedAt: now,
            curatedAt: now,
            location: BundleLocation(
                buurtCode: "KE01",
                buurtName: "Frans Halsbuurt",
                wijkName: "Oude Pijp",
                stadsdeelName: "Zuid",
                outsideAmsterdam: false,
                latitude: 52.357,
                longitude: 4.889
            ),
            taxonomy: BundleTaxonomy(
                bikeBrand: bikeBrand,
                bagOrigin: "albert-heijn",
                bagType: "grocery",
                bagColor: "blue",
                integrity: "intact"
            ),
            camera: BundleCamera(
                profile: .iphone15Pro5x,
                cameraModel: "iPhone 15 Pro",
                lensModel: "5x",
                focalLength35mm: 120,
                digitalZoomRatio: nil
            ),
            framing: BundleFraming(
                aspectRatio: .fourByFive,
                rotationDegrees: 0.0,
                effectiveLongEdgePx: 2000,
                belowResolutionFloor: false
            ),
            images: BundleImages(
                master: "images/\(slug)/master.jpg",
                w1600: "images/\(slug)/1600.jpg",
                w800: "images/\(slug)/800.jpg",
                width: width,
                height: height
            ),
            captureCount: 2,
            notes: nil
        )
    }

    func testImageFingerprintReflectsHeroAndFraming() {
        let base = FramingState(
            crop: NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8),
            rotationDegrees: 1.5,
            aspectRatio: .fourByFive
        )
        let f1 = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-a", framing: base)
        let f2 = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-a", framing: base)
        XCTAssertEqual(f1, f2)

        let diffHero = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-b", framing: base)
        XCTAssertNotEqual(f1, diffHero)

        var movedCrop = base
        movedCrop.crop.x = 0.15
        XCTAssertNotEqual(f1, LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-a", framing: movedCrop))

        var rotated = base
        rotated.rotationDegrees = -2.0
        XCTAssertNotEqual(f1, LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-a", framing: rotated))

        var squared = base
        squared.aspectRatio = .oneByOne
        XCTAssertNotEqual(f1, LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-a", framing: squared))
    }

    func testEmptyIdleLibrarySkipsUpload() throws {
        let plan = try LiveSyncEngine.plan(
            endpointURL: "https://dry.michellzappa.com",
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [],
            previousState: nil,
            forceFullUpload: false
        )
        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(plan.slugsNeedingMediaUpload, [])
        XCTAssertEqual(plan.slugsNeedingMediaDelete, [])
        XCTAssertFalse(plan.needsManifestUpload)
    }

    func testIncrementalPlanMediaTagCropDeleteAndForce() throws {
        let endpoint = "https://dry.michellzappa.com"
        let framing = FramingState(crop: NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        let fp1 = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-1", framing: framing)
        let payload1 = makeBundleSpecimen(slug: "dry-0001", bikeBrand: "vanmoof")

        // First publish
        let firstPlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp1, specimenPayload: payload1)],
            previousState: nil
        )
        XCTAssertEqual(firstPlan.slugsNeedingMediaUpload, ["dry-0001"])
        XCTAssertEqual(firstPlan.slugsNeedingMediaDelete, [])
        XCTAssertTrue(firstPlan.needsManifestUpload)

        let syncedState = LiveSyncState(
            endpointURL: endpoint,
            uploadedBySlug: [
                "dry-0001": LiveSyncSpecimenRecord(slug: "dry-0001", imageFingerprint: fp1, width: 1600, height: 2000)
            ],
            lastManifestHash: firstPlan.manifestHash,
            lastPublishedAt: Date()
        )

        // No change
        let noopPlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp1, specimenPayload: payload1)],
            previousState: syncedState
        )
        XCTAssertTrue(noopPlan.isEmpty)

        // Tag-only edit skips media re-upload and updates manifest
        let tagPayload = makeBundleSpecimen(slug: "dry-0001", bikeBrand: "cowboy")
        let tagPlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp1, specimenPayload: tagPayload)],
            previousState: syncedState
        )
        XCTAssertEqual(tagPlan.slugsNeedingMediaUpload, [])
        XCTAssertEqual(tagPlan.slugsNeedingMediaDelete, [])
        XCTAssertTrue(tagPlan.needsManifestUpload)

        // Crop change triggers media upload
        var cropped = framing
        cropped.crop.x = 0.05
        let fp2 = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "hero-1", framing: cropped)
        let cropPlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp2, specimenPayload: payload1)],
            previousState: syncedState
        )
        XCTAssertEqual(cropPlan.slugsNeedingMediaUpload, ["dry-0001"])
        XCTAssertTrue(cropPlan.needsManifestUpload)

        // Removing curated Specimen deletes media and publishes empty manifest
        let removePlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [],
            previousState: syncedState
        )
        XCTAssertEqual(removePlan.slugsNeedingMediaUpload, [])
        XCTAssertEqual(removePlan.slugsNeedingMediaDelete, ["dry-0001"])
        XCTAssertTrue(removePlan.needsManifestUpload)

        // Endpoint change or forceFullUpload re-uploads everything
        let endpointPlan = try LiveSyncEngine.plan(
            endpointURL: "https://other.example.com",
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp1, specimenPayload: payload1)],
            previousState: syncedState
        )
        XCTAssertEqual(endpointPlan.slugsNeedingMediaUpload, ["dry-0001"])

        let forcedPlan = try LiveSyncEngine.plan(
            endpointURL: endpoint,
            taxonomyVersion: 1,
            gpsPolicy: .coarsen150m,
            inputs: [LiveSpecimenSyncInput(slug: "dry-0001", imageFingerprint: fp1, specimenPayload: payload1)],
            previousState: syncedState,
            forceFullUpload: true
        )
        XCTAssertEqual(forcedPlan.slugsNeedingMediaUpload, ["dry-0001"])
        XCTAssertTrue(forcedPlan.needsManifestUpload)
    }
}
