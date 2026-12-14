@testable import DryAppUI
import DryCore
import Foundation
import SwiftData
import XCTest

@MainActor
final class CentaurCorrectionTests: XCTestCase {
    private func makeSpecimenWithCapture(
        in context: ModelContext,
        captureID: String,
        slug: String? = nil,
        status: SpecimenStatus = .inbox,
        capturedAt: Date,
        bagOrigin: String? = nil,
        bagColor: String? = nil,
        bikeBrand: String? = nil
    ) -> Specimen {
        let capture = Capture(
            localIdentifier: captureID,
            creationDate: capturedAt,
            orientedPixelWidth: 200,
            orientedPixelHeight: 250,
            exifStatus: .extracted,
            cameraProfile: .iphone15Pro5x
        )
        let specimen = Specimen(
            slug: slug,
            status: status,
            capturedAt: capturedAt,
            curatedAt: status == .curated ? capturedAt : nil,
            heroCaptureId: captureID,
            bikeBrand: bikeBrand,
            bagOrigin: bagOrigin,
            bagColor: bagColor,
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
        return specimen
    }

    private func makeBlueHistogram() -> [Float] {
        var hist = Array(repeating: Float(0), count: 24)
        hist[9] = 1.0
        return BagMLClassifier.l2Normalize(hist)
    }

    func testEffectiveTagsMatchesWebPlatePrecedence() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 1_765_200_000)

        let sHuman = makeSpecimenWithCapture(
            in: context,
            captureID: "cap-human",
            slug: "dry-0001",
            status: .curated,
            capturedAt: now,
            bagOrigin: "hema",
            bagColor: "yellow",
            bikeBrand: "cowboy"
        )
        let sAuto = makeSpecimenWithCapture(
            in: context,
            captureID: "cap-auto",
            slug: "dry-0002",
            status: .inbox,
            capturedAt: now.addingTimeInterval(60),
            bagOrigin: "albert-heijn"
        )
        let sOCR = makeSpecimenWithCapture(
            in: context,
            captureID: "cap-ocr",
            slug: "dry-0003",
            status: .inbox,
            capturedAt: now.addingTimeInterval(120)
        )
        let sUncertain = makeSpecimenWithCapture(
            in: context,
            captureID: "cap-uncertain",
            slug: "dry-0004",
            status: .inbox,
            capturedAt: now.addingTimeInterval(180)
        )
        try context.save()

        let hist = makeBlueHistogram()
        let colorPred = try XCTUnwrap(BagMLClassifier.predictBagColor(from: hist))

        let records: [UUID: BagMLFeatureRecord] = [
            sHuman.id: BagMLFeatureRecord(
                specimenID: sHuman.id,
                imageFingerprint: "fp-human",
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: hist,
                ocrTokens: ["AH"]
            ),
            sAuto.id: BagMLFeatureRecord(
                specimenID: sAuto.id,
                imageFingerprint: "fp-auto",
                featureVector: BagMLClassifier.l2Normalize([0.9, 0.1, 0]),
                colorHistogram: hist,
                ocrTokens: []
            ),
            sOCR.id: BagMLFeatureRecord(
                specimenID: sOCR.id,
                imageFingerprint: "fp-ocr",
                featureVector: BagMLClassifier.l2Normalize([0, 1, 0]),
                colorHistogram: hist,
                ocrTokens: ["Jumbo", "VanMoof"]
            ),
            sUncertain.id: BagMLFeatureRecord(
                specimenID: sUncertain.id,
                imageFingerprint: "fp-uncertain",
                featureVector: BagMLClassifier.l2Normalize([0, 0, 1]),
                colorHistogram: hist,
                ocrTokens: []
            )
        ]

        let predictions: [UUID: BagMLPrediction] = [
            sHuman.id: BagMLPrediction(
                specimenID: sHuman.id,
                topCandidates: [BagMLCandidate(label: "albert-heijn", confidence: 0.99, source: .ocr)],
                matchedOCRTokens: ["ah"],
                predictedBikeBrand: "vanmoof"
            ),
            sAuto.id: BagMLPrediction(
                specimenID: sAuto.id,
                topCandidates: [BagMLCandidate(label: "albert-heijn", confidence: 0.93, source: .visual)],
                matchedOCRTokens: [],
                predictedBikeBrand: "vanmoof"
            ),
            sOCR.id: BagMLPrediction(
                specimenID: sOCR.id,
                topCandidates: [BagMLCandidate(label: "jumbo", confidence: 0.94, source: .ocr)],
                matchedOCRTokens: ["jumbo"],
                predictedBikeBrand: "vanmoof"
            ),
            sUncertain.id: BagMLPrediction(
                specimenID: sUncertain.id,
                topCandidates: [
                    BagMLCandidate(label: "dirk", confidence: 0.60, source: .visual),
                    BagMLCandidate(label: "albert-heijn", confidence: 0.55, source: .visual)
                ],
                matchedOCRTokens: [],
                predictedBikeBrand: nil
            )
        ]

        let colorPredictions: [UUID: BagMLColorPrediction] = [
            sHuman.id: colorPred,
            sAuto.id: colorPred,
            sOCR.id: colorPred,
            sUncertain.id: colorPred
        ]
        let bikeBrandPredictions: [UUID: String] = [
            sHuman.id: "vanmoof",
            sAuto.id: "vanmoof",
            sOCR.id: "vanmoof"
        ]
        let autoAccepted: Set<UUID> = [sAuto.id]

        let mlContext = WebPlateMLContext(
            predictions: predictions,
            records: records,
            colorPredictions: colorPredictions,
            bikeBrandPredictions: bikeBrandPredictions,
            embeddings2D: [:],
            autoAcceptedBagOriginIDs: autoAccepted,
            evaluation: .empty,
            trainingRecords: [],
            scannedCount: records.count
        )

        let built = WebPlateBuilder.buildJobs(
            specimens: [sHuman, sAuto, sOCR, sUncertain],
            geoResolver: nil,
            gpsPolicy: .coarsen150m,
            resolutionFloorPx: 1600,
            includeAuto: true,
            mlContext: mlContext
        )
        XCTAssertEqual(built.jobs.count, 4)

        for specimen in [sHuman, sAuto, sOCR, sUncertain] {
            let job = try XCTUnwrap(built.jobs.first(where: { $0.id == specimen.id }))
            let effective = WebPlateBuilder.resolveEffectiveTags(
                specimen: specimen,
                prediction: predictions[specimen.id],
                colorPrediction: colorPredictions[specimen.id],
                bikeBrandPrediction: bikeBrandPredictions[specimen.id],
                ocrTokens: records[specimen.id]?.ocrTokens ?? [],
                isAutoAcceptedOrigin: autoAccepted.contains(specimen.id)
            )
            XCTAssertEqual(job.bagOrigin, effective.bagOrigin)
            XCTAssertEqual(job.bagColor, effective.bagColor)
            XCTAssertEqual(job.bikeBrand, effective.bikeBrand)
            XCTAssertEqual(job.handLabeledBagOrigin, effective.handLabeledBagOrigin)
            XCTAssertEqual(job.ml?.bagOriginSource, effective.bagOriginSource)
            XCTAssertEqual(job.ml?.bagOriginConfidence, effective.bagOriginConfidence)
            XCTAssertEqual(job.ml?.bagColorSource, effective.bagColorSource)
            XCTAssertEqual(job.ml?.bikeBrandSource, effective.bikeBrandSource)
            XCTAssertEqual(job.ml?.dominantColorHex, effective.dominantColorHex)
            XCTAssertEqual(job.ml?.ocrTokens, effective.ocrTokens)
        }

        let effHuman = WebPlateBuilder.resolveEffectiveTags(
            specimen: sHuman,
            prediction: predictions[sHuman.id],
            colorPrediction: colorPredictions[sHuman.id],
            bikeBrandPrediction: bikeBrandPredictions[sHuman.id],
            ocrTokens: records[sHuman.id]?.ocrTokens ?? [],
            isAutoAcceptedOrigin: false
        )
        XCTAssertEqual(effHuman.bagOrigin, "hema")
        XCTAssertEqual(effHuman.bagOriginSource, .human)
        XCTAssertEqual(effHuman.bagColor, "yellow")
        XCTAssertEqual(effHuman.bagColorSource, .human)
        XCTAssertEqual(effHuman.bikeBrand, "cowboy")
        XCTAssertEqual(effHuman.bikeBrandSource, .human)
        XCTAssertTrue(effHuman.handLabeledBagOrigin)

        let effAuto = WebPlateBuilder.resolveEffectiveTags(
            specimen: sAuto,
            prediction: predictions[sAuto.id],
            colorPrediction: colorPredictions[sAuto.id],
            bikeBrandPrediction: bikeBrandPredictions[sAuto.id],
            ocrTokens: [],
            isAutoAcceptedOrigin: true
        )
        XCTAssertEqual(effAuto.bagOrigin, "albert-heijn")
        XCTAssertEqual(effAuto.bagOriginSource, .model)
        XCTAssertEqual(effAuto.bagOriginConfidence, 0.93)
        XCTAssertFalse(effAuto.handLabeledBagOrigin)

        let effOCR = WebPlateBuilder.resolveEffectiveTags(
            specimen: sOCR,
            prediction: predictions[sOCR.id],
            colorPrediction: colorPredictions[sOCR.id],
            bikeBrandPrediction: bikeBrandPredictions[sOCR.id],
            ocrTokens: ["Jumbo", "VanMoof"],
            isAutoAcceptedOrigin: false
        )
        XCTAssertEqual(effOCR.bagOrigin, "jumbo")
        XCTAssertEqual(effOCR.bagOriginSource, .model)
        XCTAssertEqual(effOCR.bagColor, "blue")
        XCTAssertEqual(effOCR.bagColorSource, .model)
        XCTAssertEqual(effOCR.bikeBrand, "vanmoof")
        XCTAssertEqual(effOCR.bikeBrandSource, .model)

        let effUncertain = WebPlateBuilder.resolveEffectiveTags(
            specimen: sUncertain,
            prediction: predictions[sUncertain.id],
            colorPrediction: colorPredictions[sUncertain.id],
            bikeBrandPrediction: bikeBrandPredictions[sUncertain.id],
            ocrTokens: [],
            isAutoAcceptedOrigin: false
        )
        XCTAssertNil(effUncertain.bagOrigin)
        XCTAssertNil(effUncertain.bagOriginSource)
    }

    func testBatchCorrectionConfirmAndUndoRedo() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-centaur-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-centaur-ml-\(UUID().uuidString).plist")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-centaur-sync-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(in: context, captureID: "cap-1", capturedAt: now)
        let s2 = makeSpecimenWithCapture(in: context, captureID: "cap-2", capturedAt: now.addingTimeInterval(30))
        let s3 = makeSpecimenWithCapture(in: context, captureID: "cap-3", capturedAt: now.addingTimeInterval(60))
        try context.save()

        let hist = makeBlueHistogram()
        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        for (idx, spec) in [s1, s2, s3].enumerated() {
            let capID = spec.heroCaptureId ?? "cap-\(idx + 1)"
            let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: capID, framing: spec.framing)
            bagMLService.store(
                BagMLFeatureRecord(
                    specimenID: spec.id,
                    imageFingerprint: fp,
                    featureVector: BagMLClassifier.l2Normalize([1, Float(idx) * 0.1, 0]),
                    colorHistogram: hist,
                    ocrTokens: ["Albert Heijn", "VanMoof"]
                )
            )
        }

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults
        )

        // Seed s1 as auto-accepted albert-heijn via batch auto-accept, then verify Centaur overrides.
        let autoAcceptedCount = service.autoAcceptBagMLOrigins()
        XCTAssertEqual(autoAcceptedCount, 3)
        XCTAssertTrue(service.autoAcceptedBagOriginIDs.contains(s1.id))
        XCTAssertEqual(service.effectiveTags(for: s1).bagOriginSource, .model)
        XCTAssertEqual(service.effectiveTags(for: s2).bagOriginSource, .model)
        XCTAssertEqual(service.effectiveTags(for: s3).bagOriginSource, .model)

        // 1. Batch setBagOrigin on [s1, s2] + Undo + Redo
        service.setBagOrigin("dirk", for: [s1, s2])
        XCTAssertEqual(s1.bagOrigin, "dirk")
        XCTAssertEqual(s2.bagOrigin, "dirk")
        XCTAssertEqual(s3.bagOrigin, "albert-heijn")
        XCTAssertFalse(service.autoAcceptedBagOriginIDs.contains(s1.id))
        XCTAssertFalse(service.autoAcceptedBagOriginIDs.contains(s2.id))
        XCTAssertTrue(service.autoAcceptedBagOriginIDs.contains(s3.id))

        service.undo()
        XCTAssertEqual(s1.bagOrigin, "albert-heijn")
        XCTAssertEqual(s2.bagOrigin, "albert-heijn")
        XCTAssertTrue(service.autoAcceptedBagOriginIDs.contains(s1.id))
        XCTAssertTrue(service.autoAcceptedBagOriginIDs.contains(s2.id))

        service.redo()
        XCTAssertEqual(s1.bagOrigin, "dirk")
        XCTAssertEqual(s2.bagOrigin, "dirk")
        XCTAssertFalse(service.autoAcceptedBagOriginIDs.contains(s1.id))
        XCTAssertFalse(service.autoAcceptedBagOriginIDs.contains(s2.id))

        // 2. Batch confirmModelTags across all 3 (origin on s3, color+brand on all 3) + Undo
        let confirmed = service.confirmModelTags(for: [s1, s2, s3], fields: .all)
        XCTAssertEqual(confirmed, 3)
        XCTAssertEqual(s1.bagColor, "blue")
        XCTAssertEqual(s2.bagColor, "blue")
        XCTAssertEqual(s3.bagOrigin, "albert-heijn")
        XCTAssertEqual(s3.bagColor, "blue")
        XCTAssertEqual(s3.bikeBrand, "vanmoof")
        XCTAssertFalse(service.autoAcceptedBagOriginIDs.contains(s3.id))
        XCTAssertEqual(service.effectiveTags(for: s3).bagOriginSource, .human)
        XCTAssertEqual(service.effectiveTags(for: s3).bagColorSource, .human)
        XCTAssertEqual(service.effectiveTags(for: s3).bikeBrandSource, .human)

        service.undo()
        XCTAssertNil(s1.bagColor)
        XCTAssertNil(s2.bagColor)
        XCTAssertNil(s3.bagColor)
        XCTAssertNil(s3.bikeBrand)
        XCTAssertTrue(service.autoAcceptedBagOriginIDs.contains(s3.id))
        XCTAssertEqual(service.effectiveTags(for: s3).bagOriginSource, .model)

        // 3. Batch status transitions (.archived & .curated) with unique slug allocation + Undo
        service.setStatus(.archived, for: [s1, s2])
        XCTAssertEqual(s1.status, .archived)
        XCTAssertEqual(s2.status, .archived)
        XCTAssertEqual(s3.status, .inbox)

        service.undo()
        XCTAssertEqual(s1.status, .inbox)
        XCTAssertEqual(s2.status, .inbox)

        service.setStatus(.curated, for: [s1, s2])
        XCTAssertEqual(s1.status, .curated)
        XCTAssertEqual(s2.status, .curated)
        XCTAssertNotNil(s1.slug)
        XCTAssertNotNil(s2.slug)
        XCTAssertNotEqual(s1.slug, s2.slug)

        service.undo()
        XCTAssertEqual(s1.status, .inbox)
        XCTAssertEqual(s2.status, .inbox)
        XCTAssertNil(s1.slug)
        XCTAssertNil(s2.slug)
    }

    func testColorAndBikeBrandLearnFromCorrections() throws {
        // 1. Dark-navy histogram whose pure HSV base falls into neutral "black" learns "blue" from 2 corrections.
        var navyRaw = Array(repeating: Float(0), count: 24)
        navyRaw[10] = sqrt(0.18) // blue hue (< 0.30 chromatic threshold)
        navyRaw[17] = sqrt(0.82) // dark neutral luminance ("black")
        let navyHist = BagMLClassifier.l2Normalize(navyRaw)

        var yellowRaw = Array(repeating: Float(0), count: 24)
        yellowRaw[2] = 1.0 // yellow hue bin
        let yellowHist = BagMLClassifier.l2Normalize(yellowRaw)

        var greenRaw = Array(repeating: Float(0), count: 24)
        greenRaw[5] = 1.0 // green hue bin
        let greenHist = BagMLClassifier.l2Normalize(greenRaw)

        XCTAssertEqual(BagMLClassifier.predictBagColor(from: navyHist)?.colorID, "black")
        XCTAssertEqual(BagMLClassifier.predictBagColor(from: yellowHist)?.colorID, "yellow")

        let c1 = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "navy-1",
            featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            colorHistogram: navyHist,
            ocrTokens: []
        )
        let c2 = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "navy-2",
            featureVector: BagMLClassifier.l2Normalize([0, 1, 0]),
            colorHistogram: navyHist,
            ocrTokens: []
        )
        let colorTraining: [(label: String, record: BagMLFeatureRecord)] = [("blue", c1), ("blue", c2)]
        XCTAssertEqual(
            BagMLClassifier.predictBagColor(from: navyHist, labeledBagColors: colorTraining)?.colorID,
            "blue"
        )
        XCTAssertEqual(
            BagMLClassifier.predictBagColor(from: yellowHist, labeledBagColors: colorTraining)?.colorID,
            "yellow"
        )

        // 2. Bike brand learns visually from corrected featureVectors despite orthogonal saddle bag colors.
        let vm1 = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "vm-1",
            featureVector: BagMLClassifier.l2Normalize([1.0, 0.0, 0.0]),
            colorHistogram: yellowHist,
            ocrTokens: []
        )
        let vm2 = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "vm-2",
            featureVector: BagMLClassifier.l2Normalize([0.99, 0.05, 0.0]),
            colorHistogram: makeBlueHistogram(),
            ocrTokens: []
        )
        let vmTarget = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "vm-probe",
            featureVector: BagMLClassifier.l2Normalize([0.98, 0.06, 0.0]),
            colorHistogram: greenHist,
            ocrTokens: []
        )
        let bikePred = BagMLClassifier.predictBikeBrandWithConfidence(
            target: vmTarget,
            labeledBikeBrands: [("vanmoof", vm1), ("vanmoof", vm2)]
        )
        XCTAssertEqual(bikePred?.brandID, "vanmoof")
        XCTAssertEqual(bikePred?.meetsPublishThreshold, true)

        // 3. PhotoIngestionService.setBagColor triggers immediate retraining on unlabeled similar bags.
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-learn-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-learn-ml-\(UUID().uuidString).plist")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-learn-sync-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(in: context, captureID: "ln-1", capturedAt: now)
        let s2 = makeSpecimenWithCapture(in: context, captureID: "ln-2", capturedAt: now.addingTimeInterval(30))
        let s3 = makeSpecimenWithCapture(in: context, captureID: "ln-3", capturedAt: now.addingTimeInterval(60))
        try context.save()

        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        for (idx, spec) in [s1, s2, s3].enumerated() {
            let capID = spec.heroCaptureId ?? "ln-\(idx + 1)"
            let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: capID, framing: spec.framing)
            bagMLService.store(
                BagMLFeatureRecord(
                    specimenID: spec.id,
                    imageFingerprint: fp,
                    featureVector: BagMLClassifier.l2Normalize([Float(idx + 1), 1, 0]),
                    colorHistogram: navyHist,
                    ocrTokens: []
                )
            )
        }

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults
        )
        XCTAssertEqual(service.effectiveTags(for: s3).bagColor, "black")

        service.setBagColor("blue", for: [s1, s2])
        XCTAssertEqual(service.effectiveTags(for: s3).bagColor, "blue")
        XCTAssertEqual(service.effectiveTags(for: s3).bagColorSource, .model)
    }

    func testBagTypeIntegrityUndoAndExporterMLContextParity() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-parity-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-parity-ml-\(UUID().uuidString).plist")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-parity-sync-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(
            in: context,
            captureID: "ex-1",
            slug: "dry-0001",
            status: .curated,
            capturedAt: now,
            bagOrigin: "hema"
        )
        let s2 = makeSpecimenWithCapture(
            in: context,
            captureID: "ex-2",
            slug: "dry-0002",
            status: .inbox,
            capturedAt: now.addingTimeInterval(30)
        )
        try context.save()

        let hist = makeBlueHistogram()
        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s1.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "ex-1", framing: s1.framing),
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: hist,
                ocrTokens: ["HEMA"]
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s2.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "ex-2", framing: s2.framing),
                featureVector: BagMLClassifier.l2Normalize([0, 1, 0]),
                colorHistogram: hist,
                ocrTokens: ["Albert Heijn", "VanMoof"]
            )
        )

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults
        )

        service.setBagType("grocery", for: [s1, s2])
        service.setIntegrity(.torn, for: [s1, s2])
        XCTAssertEqual(s1.bagType, "grocery")
        XCTAssertEqual(s2.bagType, "grocery")
        XCTAssertEqual(s1.integrity, .torn)
        XCTAssertEqual(s2.integrity, .torn)

        service.undo()
        XCTAssertNil(s1.integrity)
        XCTAssertNil(s2.integrity)
        service.undo()
        XCTAssertNil(s1.bagType)
        XCTAssertNil(s2.bagType)

        service.redo()
        service.redo()
        XCTAssertEqual(s1.bagType, "grocery")
        XCTAssertEqual(s2.integrity, .torn)

        let mlContext = service.makeWebPlateMLContext(specimens: [s1, s2])
        let built = WebPlateBuilder.buildJobs(
            specimens: [s1, s2],
            geoResolver: nil,
            gpsPolicy: .coarsen150m,
            resolutionFloorPx: 1600,
            includeAuto: true,
            mlContext: mlContext
        )
        XCTAssertEqual(built.jobs.count, 2)

        let job2 = try XCTUnwrap(built.jobs.first(where: { $0.id == s2.id }))
        XCTAssertEqual(job2.bagOrigin, "albert-heijn")
        XCTAssertEqual(job2.bagColor, "blue")
        XCTAssertEqual(job2.bikeBrand, "vanmoof")
        XCTAssertEqual(job2.ml?.bagOriginSource, .model)

        let summary = WebPlateBuilder.buildMLSummary(jobs: built.jobs, mlContext: mlContext)
        XCTAssertEqual(summary.scannedCount, 2)
        XCTAssertEqual(summary.handLabeledBagOriginCount, 1)
        XCTAssertEqual(summary.modelClassifiedBagOriginCount, 1)
        XCTAssertEqual(summary.modelClassifiedBagColorCount, 2)
        XCTAssertEqual(summary.modelClassifiedBikeBrandCount, 1)
    }

    func testStatusSnapshotWritesStructuredJSONWhenConfigured() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-status-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-status-ml-\(UUID().uuidString).plist")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-status-sync-\(UUID().uuidString).json")
        let tempStatusURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-status-snap-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
            try? FileManager.default.removeItem(at: tempStatusURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(
            in: context,
            captureID: "st-1",
            slug: "dry-0001",
            status: .curated,
            capturedAt: now,
            bagOrigin: "hema"
        )
        let s2 = makeSpecimenWithCapture(
            in: context,
            captureID: "st-2",
            slug: "dry-0002",
            status: .inbox,
            capturedAt: now.addingTimeInterval(30)
        )
        _ = makeSpecimenWithCapture(
            in: context,
            captureID: "st-3",
            slug: "dry-0003",
            status: .archived,
            capturedAt: now.addingTimeInterval(60)
        )
        _ = makeSpecimenWithCapture(
            in: context,
            captureID: "st-4",
            slug: "dry-0004",
            status: .inbox,
            capturedAt: now.addingTimeInterval(90)
        )
        try context.save()

        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s1.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "st-1", framing: s1.framing),
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: makeBlueHistogram(),
                ocrTokens: ["HEMA"]
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s2.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "st-2", framing: s2.framing),
                featureVector: BagMLClassifier.l2Normalize([0, 1, 0]),
                colorHistogram: makeBlueHistogram(),
                ocrTokens: ["Jumbo"]
            )
        )

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults,
            statusSnapshotURL: tempStatusURL
        )

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: tempStatusURL)
        let snapshot = try decoder.decode(DryAppStatusSnapshot.self, from: data)
        XCTAssertEqual(snapshot.totalSpecimens, 4)
        XCTAssertEqual(snapshot.liveSpecimens, 3)
        XCTAssertEqual(snapshot.excludedSpecimens, 1)
        XCTAssertEqual(snapshot.handLabeledOriginCount, 1)
        XCTAssertEqual(snapshot.scannedMLCount, 2)
        XCTAssertEqual(snapshot.unscannedMLCount, 1)

        service.setBagOrigin("jumbo", for: [s2])
        let updatedData = try Data(contentsOf: tempStatusURL)
        let updated = try decoder.decode(DryAppStatusSnapshot.self, from: updatedData)
        XCTAssertEqual(updated.handLabeledOriginCount, 2)
        XCTAssertEqual(updated.distinctBrandsTrained, 2)

        try? FileManager.default.removeItem(at: tempStatusURL)
        let silentService = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults,
            statusSnapshotURL: nil
        )
        silentService.writeStatusSnapshot()
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempStatusURL.path))
    }

    func testDebouncedRecomputeHandlesRapidBatchEditsAndUpdatesPredictions() async throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-debounce-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer {
            testDefaults.removePersistentDomain(forName: suiteName)
        }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-debounce-ml-\(UUID().uuidString).plist")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-debounce-sync-\(UUID().uuidString).json")
        let tempStatusURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-debounce-snap-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
            try? FileManager.default.removeItem(at: tempStatusURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(
            in: context,
            captureID: "db-1",
            slug: "dry-0001",
            status: .curated,
            capturedAt: now
        )
        let s2 = makeSpecimenWithCapture(
            in: context,
            captureID: "db-2",
            slug: "dry-0002",
            status: .curated,
            capturedAt: now.addingTimeInterval(30)
        )
        let s3 = makeSpecimenWithCapture(
            in: context,
            captureID: "db-3",
            slug: "dry-0003",
            status: .inbox,
            capturedAt: now.addingTimeInterval(60)
        )
        try context.save()

        let hist = makeBlueHistogram()
        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s1.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "db-1", framing: s1.framing),
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s2.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "db-2", framing: s2.framing),
                featureVector: BagMLClassifier.l2Normalize([0, 1, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s3.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "db-3", framing: s3.framing),
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults,
            statusSnapshotURL: tempStatusURL,
            recomputeDebounceDuration: .milliseconds(40),
            backupDebounceDuration: .milliseconds(40)
        )

        // Rapid consecutive batch edits mutate state immediately without blocking.
        service.setBagOrigin("hema", for: [s1])
        service.setBagOrigin("jumbo", for: [s2])
        service.setBagOrigin("dirk", for: [s1])
        XCTAssertEqual(s1.bagOrigin, "dirk")
        XCTAssertEqual(s2.bagOrigin, "jumbo")

        try await Task.sleep(for: .milliseconds(250))

        XCTAssertEqual(service.bagMLPredictions[s3.id]?.topCandidates.first?.label, "dirk")
        XCTAssertEqual(service.effectiveTags(for: s3).bagOrigin, "dirk")
        XCTAssertEqual(service.effectiveTags(for: s3).bagOriginSource, .model)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: tempStatusURL)
        let snapshot = try decoder.decode(DryAppStatusSnapshot.self, from: data)
        XCTAssertEqual(snapshot.handLabeledOriginCount, 2)
        XCTAssertEqual(snapshot.distinctBrandsTrained, 2)
    }

    func testRightClickSelectionSelectsUnselectedTileAndPreservesMultiSelection() {
        let a = UUID()
        let b = UUID()
        let c = UUID()

        let fromEmpty = CatalogSelectionBehavior.selectionAfterRightClick(
            on: a,
            currentSelection: [],
            currentAnchor: nil
        )
        XCTAssertEqual(fromEmpty.selectedIDs, [a])
        XCTAssertEqual(fromEmpty.anchorID, a)

        let replaceSingle = CatalogSelectionBehavior.selectionAfterRightClick(
            on: b,
            currentSelection: [a],
            currentAnchor: a
        )
        XCTAssertEqual(replaceSingle.selectedIDs, [b])
        XCTAssertEqual(replaceSingle.anchorID, b)

        let replaceMulti = CatalogSelectionBehavior.selectionAfterRightClick(
            on: c,
            currentSelection: [a, b],
            currentAnchor: a
        )
        XCTAssertEqual(replaceMulti.selectedIDs, [c])
        XCTAssertEqual(replaceMulti.anchorID, c)

        let preserveMulti = CatalogSelectionBehavior.selectionAfterRightClick(
            on: b,
            currentSelection: [a, b],
            currentAnchor: a
        )
        XCTAssertEqual(preserveMulti.selectedIDs, [a, b])
        XCTAssertEqual(preserveMulti.anchorID, a)

        let preserveWithNilAnchor = CatalogSelectionBehavior.selectionAfterRightClick(
            on: b,
            currentSelection: [a, b],
            currentAnchor: nil
        )
        XCTAssertEqual(preserveWithNilAnchor.selectedIDs, [a, b])
        XCTAssertEqual(preserveWithNilAnchor.anchorID, b)
    }

    func testHasUnscannedBagMLSpecimensDetectsMissingCacheAndClearsOnceCached() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-unscanned-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suitename = "dry-unscanned-test-\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suitename))
        defer { testDefaults.removePersistentDomain(forName: suitename) }

        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let s1 = makeSpecimenWithCapture(
            in: context,
            captureID: "unscanned-1",
            capturedAt: Date()
        )
        try context.save()

        let bagMLService = OnDeviceBagMLService(cacheURL: tempDir.appendingPathComponent("bag-ml.plist"))
        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempDir.appendingPathComponent("live-state.json")),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults
        )

        XCTAssertTrue(service.hasUnscannedBagMLSpecimens())

        let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "unscanned-1", framing: s1.framing)
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s1.id,
                imageFingerprint: fp,
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: makeBlueHistogram(),
                ocrTokens: [],
                subjectFrameCoverage: 0.32,
                facingDescriptor: Array(repeating: 0.1, count: 64)
            )
        )

        XCTAssertFalse(service.hasUnscannedBagMLSpecimens())
    }

    func testSetBikeStateAndSaddleFacingSupportUndoAndRedo() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-state-facing-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-sf-state-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempStateURL) }

        let s1 = makeSpecimenWithCapture(in: context, captureID: "sf-1", capturedAt: Date())
        try context.save()

        let service = PhotoIngestionService(
            modelContext: context,
            livePublishService: LivePublishService(stateURL: tempStateURL),
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: false,
            defaults: testDefaults
        )

        service.setBikeState(.parked, for: [s1])
        service.setSaddleFacing(.left, for: [s1])
        XCTAssertEqual(s1.bikeState, .parked)
        XCTAssertEqual(s1.saddleFacing, .left)

        service.undo()
        XCTAssertEqual(s1.bikeState, .parked)
        XCTAssertNil(s1.saddleFacing)

        service.redo()
        XCTAssertEqual(s1.saddleFacing, .left)
    }

    func testKeepSpecimenMergingGroupPreservesChosenHeroAndCopiesMissingTags() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-dup-keep-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-keep-ml-\(UUID().uuidString).json")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-keep-state-\(UUID().uuidString).json")
        let tempBackupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-keep-backup-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
            try? FileManager.default.removeItem(at: tempBackupURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(
            in: context,
            captureID: "keep-1",
            slug: "dry-k1",
            status: .inbox,
            capturedAt: now,
            bagColor: "blue"
        )
        s1.heroCapture?.latitude = 52.35690
        s1.heroCapture?.longitude = 4.88850

        let s2 = makeSpecimenWithCapture(
            in: context,
            captureID: "keep-2",
            slug: "dry-k2",
            status: .curated,
            capturedAt: now.addingTimeInterval(60),
            bagOrigin: "albert-heijn",
            bikeBrand: "vanmoof"
        )
        s2.heroCapture?.latitude = 52.35691
        s2.heroCapture?.longitude = 4.88851

        let s3 = makeSpecimenWithCapture(
            in: context,
            captureID: "keep-3",
            slug: "dry-k3",
            status: .inbox,
            capturedAt: now.addingTimeInterval(120)
        )
        s3.heroCapture?.latitude = 52.35692
        s3.heroCapture?.longitude = 4.88852
        s3.notes = "Rear rack angle"
        try context.save()

        let hist = makeBlueHistogram()
        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s1.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "keep-1", framing: s1.framing),
                featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                fullFeatureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s2.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "keep-2", framing: s2.framing),
                featureVector: BagMLClassifier.l2Normalize([0.72, 0.69, 0]),
                fullFeatureVector: BagMLClassifier.l2Normalize([0.96, 0.28, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )
        bagMLService.store(
            BagMLFeatureRecord(
                specimenID: s3.id,
                imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: "keep-3", framing: s3.framing),
                featureVector: BagMLClassifier.l2Normalize([0.45, 0.89, 0]),
                fullFeatureVector: BagMLClassifier.l2Normalize([0.84, 0.54, 0]),
                colorHistogram: hist,
                ocrTokens: []
            )
        )

        let service = PhotoIngestionService(
            modelContext: context,
            backupService: LibraryBackupService(backupURL: tempBackupURL),
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults,
            recomputeDebounceDuration: .zero,
            backupDebounceDuration: .zero
        )

        service.recomputeBagMLPredictions()
        XCTAssertEqual(service.duplicateGroups.count, 1)
        let group = try XCTUnwrap(service.duplicateGroups.first)
        XCTAssertEqual(group.memberIDs, [s1.id, s2.id, s3.id])

        service.keepSpecimen(s2.id, mergingGroup: group)
        XCTAssertTrue(service.duplicateGroups.isEmpty)
        XCTAssertEqual(s2.heroCaptureId, "keep-2")
        XCTAssertEqual(s2.captures.count, 3)
        XCTAssertEqual(s2.bagColor, "blue")
        XCTAssertEqual(s2.notes, "Rear rack angle")

        let remaining: [Specimen] = try context.fetch(FetchDescriptor<Specimen>())
        XCTAssertEqual(remaining.map(\.id), [s2.id])
    }

    func testDismissDuplicateGroupBlocksTransitiveReappearance() throws {
        let container = try DryModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let suiteName = "dry-dup-dismiss-\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            throw XCTSkip("Could not create isolated UserDefaults suite.")
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let tempCacheURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-dismiss-ml-\(UUID().uuidString).json")
        let tempStateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-dismiss-state-\(UUID().uuidString).json")
        let tempBackupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dry-dup-dismiss-backup-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempCacheURL)
            try? FileManager.default.removeItem(at: tempStateURL)
            try? FileManager.default.removeItem(at: tempBackupURL)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let s1 = makeSpecimenWithCapture(in: context, captureID: "dis-1", capturedAt: now)
        let s2 = makeSpecimenWithCapture(in: context, captureID: "dis-2", capturedAt: now.addingTimeInterval(60))
        let s3 = makeSpecimenWithCapture(in: context, captureID: "dis-3", capturedAt: now.addingTimeInterval(120))
        for (i, s) in [s1, s2, s3].enumerated() {
            s.heroCapture?.latitude = 52.35690 + Double(i) * 0.00001
            s.heroCapture?.longitude = 4.88850 + Double(i) * 0.00001
        }
        try context.save()

        let hist = makeBlueHistogram()
        let bagMLService = OnDeviceBagMLService(cacheURL: tempCacheURL)
        let vecs: [UUID: [Float]] = [
            s1.id: BagMLClassifier.l2Normalize([1, 0, 0]),
            s2.id: BagMLClassifier.l2Normalize([0.96, 0.28, 0]),
            s3.id: BagMLClassifier.l2Normalize([0.84, 0.54, 0]),
        ]
        for (idx, s) in [s1, s2, s3].enumerated() {
            let capID = "dis-\(idx + 1)"
            let v = vecs[s.id] ?? []
            bagMLService.store(
                BagMLFeatureRecord(
                    specimenID: s.id,
                    imageFingerprint: LiveSyncEngine.imageFingerprint(heroLocalIdentifier: capID, framing: s.framing),
                    featureVector: v,
                    fullFeatureVector: v,
                    colorHistogram: hist,
                    ocrTokens: []
                )
            )
        }

        let service = PhotoIngestionService(
            modelContext: context,
            backupService: LibraryBackupService(backupURL: tempBackupURL),
            livePublishService: LivePublishService(stateURL: tempStateURL),
            bagMLService: bagMLService,
            observeLibraryChanges: false,
            enableLivePublish: false,
            enableBagML: true,
            defaults: testDefaults,
            recomputeDebounceDuration: .zero,
            backupDebounceDuration: .zero
        )

        service.recomputeBagMLPredictions()
        XCTAssertEqual(service.duplicateGroups.count, 1)
        let group = try XCTUnwrap(service.duplicateGroups.first)

        service.dismissDuplicateGroup(group)
        XCTAssertTrue(service.duplicateGroups.isEmpty)
        XCTAssertEqual(service.dismissedDuplicatePairKeys.count, 3)

        service.recomputeBagMLPredictions()
        XCTAssertTrue(service.duplicateGroups.isEmpty)
    }
}
