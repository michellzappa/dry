@testable import DryCore
import Foundation
import XCTest

final class BagMLClassifierTests: XCTestCase {
    func testEnforcingFourByFiveLocksRatioAndPreservesCenter() {
        let wideCrop = NormalizedRect(x: 0.1, y: 0.2, width: 0.8, height: 0.5)
        let imgW = 4032.0
        let imgH = 3024.0
        let locked = wideCrop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)

        let outWpx = locked.width * imgW
        let outHpx = locked.height * imgH
        XCTAssertEqual(outWpx / outHpx, 0.8, accuracy: 0.001)

        XCTAssertGreaterThanOrEqual(locked.x, 0.0)
        XCTAssertGreaterThanOrEqual(locked.y, 0.0)
        XCTAssertLessThanOrEqual(locked.x + locked.width, 1.0001)
        XCTAssertLessThanOrEqual(locked.y + locked.height, 1.0001)

        let origCX = wideCrop.x + wideCrop.width * 0.5
        let origCY = wideCrop.y + wideCrop.height * 0.5
        let newCX = locked.x + locked.width * 0.5
        let newCY = locked.y + locked.height * 0.5
        XCTAssertEqual(newCX, origCX, accuracy: 0.01)
        XCTAssertEqual(newCY, origCY, accuracy: 0.01)
    }

    func testOCRMatchesDutchRetailAndBikeBrandsWithoutSubwordFalsePositives() {
        let ahMatches = BagMLClassifier.matchOCRBagOrigins(tokens: ["Albert Heijn", "Boodschappen"])
        XCTAssertEqual(ahMatches.first?.label, "albert-heijn")

        let ahWord = BagMLClassifier.matchOCRBagOrigins(tokens: ["AH", "Bonus"])
        XCTAssertEqual(ahWord.first?.label, "albert-heijn")

        // "ah" inside another word must NOT trigger albert-heijn.
        let falseSubword = BagMLClassifier.matchOCRBagOrigins(tokens: ["hahaha", "fietsstalling"])
        XCTAssertTrue(falseSubword.isEmpty)

        XCTAssertEqual(BagMLClassifier.matchOCRBagOrigins(tokens: ["HALLO", "JUMBO"]).first?.label, "jumbo")
        XCTAssertEqual(BagMLClassifier.matchOCRBagOrigins(tokens: ["Dirk"]).first?.label, "dirk")
        XCTAssertEqual(BagMLClassifier.matchOCRBagOrigins(tokens: ["HEMA", "Amsterdam"]).first?.label, "hema")
        XCTAssertEqual(BagMLClassifier.matchOCRBagOrigins(tokens: ["Ekoplaza", "Biologisch"]).first?.label, "ekoplaza")
        XCTAssertEqual(BagMLClassifier.matchOCRBagOrigins(tokens: ["bol.com"]).first?.label, "bol")

        XCTAssertEqual(BagMLClassifier.matchOCRBikeBrand(tokens: ["VANMOOF", "S3"]), "vanmoof")
        XCTAssertEqual(BagMLClassifier.matchOCRBikeBrand(tokens: ["Swapfiets"]), "swapfiets")
    }

    func testFewShotVisualKNNWithImbalancedCountsAndLeaveOneOut() {
        let vecAH: [Float] = BagMLClassifier.l2Normalize([1, 0, 0, 0])
        let vecJumbo: [Float] = BagMLClassifier.l2Normalize([0, 1, 0, 0])
        let colorBlue: [Float] = BagMLClassifier.l2Normalize([0, 0, 0, 1])
        let colorYellow: [Float] = BagMLClassifier.l2Normalize([1, 0, 0, 0])

        // 5 AH samples vs 1 Jumbo sample (minority class test).
        var training: [(label: String, record: BagMLFeatureRecord)] = (0..<5).map { idx in
            let noisy = BagMLClassifier.l2Normalize([1.0, Float(idx) * 0.02, 0.01, 0])
            return (
                "albert-heijn",
                BagMLFeatureRecord(
                    specimenID: UUID(),
                    imageFingerprint: "ah-\(idx)",
                    featureVector: noisy,
                    colorHistogram: colorBlue,
                    ocrTokens: []
                )
            )
        }
        training.append((
            "jumbo",
            BagMLFeatureRecord(
                specimenID: UUID(),
                imageFingerprint: "jumbo-0",
                featureVector: vecJumbo,
                colorHistogram: colorYellow,
                ocrTokens: []
            )
        ))
        // Add second jumbo sample so LOO evaluates both classes cleanly.
        training.append((
            "jumbo",
            BagMLFeatureRecord(
                specimenID: UUID(),
                imageFingerprint: "jumbo-1",
                featureVector: BagMLClassifier.l2Normalize([0.02, 0.99, 0, 0]),
                colorHistogram: colorYellow,
                ocrTokens: []
            )
        ))

        let jumboProbe = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "probe-j",
            featureVector: vecJumbo,
            colorHistogram: colorYellow,
            ocrTokens: []
        )
        let pred = BagMLClassifier.predict(target: jumboProbe, trainingSet: training)
        XCTAssertEqual(pred.topCandidates.first?.label, "jumbo")
        XCTAssertEqual(pred.topCandidates.first?.source, .visual)
        XCTAssertGreaterThan(pred.topCandidates.first?.confidence ?? 0, 0.7)

        // OCR boosts exact logo even if visual embeddings are neutral.
        let ocrProbe = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "probe-ocr",
            featureVector: vecAH,
            colorHistogram: colorBlue,
            ocrTokens: ["Albert Heijn"]
        )
        let fused = BagMLClassifier.predict(target: ocrProbe, trainingSet: training)
        XCTAssertEqual(fused.topCandidates.first?.label, "albert-heijn")
        XCTAssertEqual(fused.topCandidates.first?.source, .combined)

        let eval = BagMLClassifier.evaluateLeaveOneOut(labeled: training)
        XCTAssertEqual(eval.labeledCount, 7)
        XCTAssertEqual(eval.distinctBrands, 2)
        XCTAssertEqual(eval.leaveOneOutEvaluatedCount, 7)
        XCTAssertEqual(eval.leaveOneOutAccuracy ?? 0, 1.0, accuracy: 0.001)
    }

    // MARK: - Auto-accept

    private func prediction(_ id: UUID, _ pairs: [(String, Double)]) -> BagMLPrediction {
        BagMLPrediction(
            specimenID: id,
            topCandidates: pairs.map { BagMLCandidate(label: $0.0, confidence: $0.1, source: .visual) },
            matchedOCRTokens: [],
            predictedBikeBrand: nil
        )
    }

    func testAutoAcceptPlanTakesOnlyConfidentClearUntaggedGuesses() {
        let sure = UUID(), close = UUID(), low = UUID(), tagged = UUID()
        let predictions = [
            sure: prediction(sure, [("albert-heijn", 0.94), ("jumbo", 0.04)]),
            close: prediction(close, [("albert-heijn", 0.91), ("jumbo", 0.85)]),
            low: prediction(low, [("albert-heijn", 0.70)]),
            tagged: prediction(tagged, [("jumbo", 0.99)]),
        ]
        let plan = BagMLClassifier.autoAcceptPlan(
            predictions: predictions,
            untaggedSpecimenIDs: [sure, close, low],
            threshold: 0.90
        )
        XCTAssertEqual(plan.map(\.specimenID), [sure])
        XCTAssertEqual(plan.first?.label, "albert-heijn")
    }

    func testCalibrationMeasuresPrecisionAboveThreshold() {
        let summary = BagMLEvaluationSummary(
            labeledCount: 4,
            distinctBrands: 2,
            countsByBrand: ["albert-heijn": 2, "jumbo": 2],
            leaveOneOutEvaluatedCount: 4,
            leaveOneOutCorrectCount: 3,
            leaveOneOutAccuracy: 0.75,
            leaveOneOutOutcomes: [
                BagMLOutcome(confidence: 0.95, correct: true),
                BagMLOutcome(confidence: 0.92, correct: true),
                BagMLOutcome(confidence: 0.91, correct: false),
                BagMLOutcome(confidence: 0.60, correct: true),
            ]
        )
        let at90 = summary.calibration(atThreshold: 0.90)
        XCTAssertEqual(at90.sampleCount, 3)
        XCTAssertEqual(at90.correctCount, 2)
        XCTAssertEqual(at90.precision ?? 0, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertNil(summary.calibration(atThreshold: 0.99).precision)
    }

    func testPredictBagColorPCA2DNeighborsAndDuplicates() {
        var blueHist = [Float](repeating: 0, count: 24)
        blueHist[9] = 0.85
        blueHist[10] = 0.52
        let bluePred = BagMLClassifier.predictBagColor(from: blueHist)
        XCTAssertEqual(bluePred?.colorID, "blue")
        XCTAssertTrue(bluePred?.hexColor.hasPrefix("#") == true)

        var blackHist = [Float](repeating: 0, count: 24)
        blackHist[16] = 0.9
        blackHist[17] = 0.43
        let blackPred = BagMLClassifier.predictBagColor(from: blackHist)
        XCTAssertEqual(blackPred?.colorID, "black")

        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let rec1 = BagMLFeatureRecord(
            specimenID: id1,
            imageFingerprint: "f1",
            featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            colorHistogram: blueHist,
            ocrTokens: ["VanMoof"]
        )
        let rec2 = BagMLFeatureRecord(
            specimenID: id2,
            imageFingerprint: "f2",
            featureVector: BagMLClassifier.l2Normalize([0.99, 0.05, 0]),
            colorHistogram: blueHist,
            ocrTokens: []
        )
        let rec3 = BagMLFeatureRecord(
            specimenID: id3,
            imageFingerprint: "f3",
            featureVector: BagMLClassifier.l2Normalize([0, 0, 1]),
            colorHistogram: blackHist,
            ocrTokens: []
        )

        let neighbors = BagMLClassifier.nearestTrainingNeighbors(
            target: rec2,
            trainingSet: [("albert-heijn", rec1), ("hema", rec3)],
            limit: 2
        )
        XCTAssertEqual(neighbors.first?.specimenID, id1)
        XCTAssertEqual(neighbors.first?.label, "albert-heijn")

        let projected = BagMLClassifier.projectEmbeddings2D(records: [rec1, rec2, rec3])
        XCTAssertEqual(projected.count, 3)
        for (_, pt) in projected {
            XCTAssertGreaterThanOrEqual(pt.x, 0.06)
            XCTAssertLessThanOrEqual(pt.x, 0.94)
            XCTAssertGreaterThanOrEqual(pt.y, 0.06)
            XCTAssertLessThanOrEqual(pt.y, 0.94)
        }

        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let candidates = [
            BagMLDuplicateCandidate(id: id1, capturedAt: now, latitude: 52.3569, longitude: 4.8885),
            BagMLDuplicateCandidate(id: id2, capturedAt: now.addingTimeInterval(3600), latitude: 52.35692, longitude: 4.88852),
            BagMLDuplicateCandidate(id: id3, capturedAt: now.addingTimeInterval(3600), latitude: 52.3700, longitude: 4.8900),
        ]
        let dups = BagMLClassifier.findDuplicatePairs(
            candidates: candidates,
            records: [id1: rec1, id2: rec2, id3: rec3]
        )
        XCTAssertEqual(dups.count, 1)
        XCTAssertEqual(Set([dups[0].firstID, dups[0].secondID]), Set([id1, id2]))
    }

    func testPredictBikeBrandWithConfidenceReturnsOCRandVisualThreshold() {
        let hist = [Float](repeating: 0, count: 24)
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()

        let ocrTarget = BagMLFeatureRecord(
            specimenID: UUID(),
            imageFingerprint: "ocr",
            featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            colorHistogram: hist,
            ocrTokens: ["VanMoof S5"]
        )
        let ocrPred = BagMLClassifier.predictBikeBrandWithConfidence(
            target: ocrTarget,
            labeledBikeBrands: []
        )
        XCTAssertEqual(ocrPred?.brandID, "vanmoof")
        XCTAssertEqual(ocrPred?.source, .ocr)
        XCTAssertEqual(ocrPred?.confidence ?? 0, 0.95, accuracy: 1e-6)
        XCTAssertEqual(ocrPred?.meetsPublishThreshold, true)

        let rec1 = BagMLFeatureRecord(
            specimenID: id1,
            imageFingerprint: "b1",
            featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )
        let rec2 = BagMLFeatureRecord(
            specimenID: id2,
            imageFingerprint: "b2",
            featureVector: BagMLClassifier.l2Normalize([0.99, 0.05, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )
        let target = BagMLFeatureRecord(
            specimenID: id3,
            imageFingerprint: "t",
            featureVector: BagMLClassifier.l2Normalize([0.98, 0.05, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )

        let oneSample = BagMLClassifier.predictBikeBrandWithConfidence(
            target: target,
            labeledBikeBrands: [("vanmoof", rec1)]
        )
        XCTAssertEqual(oneSample?.brandID, "vanmoof")
        XCTAssertEqual(oneSample?.source, .visual)
        XCTAssertGreaterThan(oneSample?.confidence ?? 0, 0.7)
        XCTAssertEqual(oneSample?.meetsPublishThreshold, false)

        let twoSamples = BagMLClassifier.predictBikeBrandWithConfidence(
            target: target,
            labeledBikeBrands: [("vanmoof", rec1), ("vanmoof", rec2)]
        )
        XCTAssertEqual(twoSamples?.brandID, "vanmoof")
        XCTAssertEqual(twoSamples?.meetsPublishThreshold, true)
    }

    func testMultiSignalDuplicateMatchingRejectsBrandConflictAndGroupsTransitiveClusters() {
        let hist = [Float](repeating: 0, count: 24)
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let idOtherBrand = UUID()

        let recA = BagMLFeatureRecord(
            specimenID: idA,
            imageFingerprint: "a",
            featureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            fullFeatureVector: BagMLClassifier.l2Normalize([1, 0, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )
        let recB = BagMLFeatureRecord(
            specimenID: idB,
            imageFingerprint: "b",
            featureVector: BagMLClassifier.l2Normalize([0.72, 0.69, 0]),
            fullFeatureVector: BagMLClassifier.l2Normalize([0.96, 0.28, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )
        let recC = BagMLFeatureRecord(
            specimenID: idC,
            imageFingerprint: "c",
            featureVector: BagMLClassifier.l2Normalize([0.45, 0.89, 0]),
            fullFeatureVector: BagMLClassifier.l2Normalize([0.84, 0.54, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )
        let recOtherBrand = BagMLFeatureRecord(
            specimenID: idOtherBrand,
            imageFingerprint: "other",
            featureVector: BagMLClassifier.l2Normalize([0.95, 0.31, 0]),
            fullFeatureVector: BagMLClassifier.l2Normalize([0.95, 0.31, 0]),
            colorHistogram: hist,
            ocrTokens: []
        )

        let baseTime = Date(timeIntervalSince1970: 1_765_200_000)
        let candidates = [
            BagMLDuplicateCandidate(
                id: idA,
                capturedAt: baseTime,
                latitude: 52.35690,
                longitude: 4.88850,
                bagColor: "blue",
                bikeBrand: "vanmoof",
                bagOrigin: "albert-heijn"
            ),
            BagMLDuplicateCandidate(
                id: idB,
                capturedAt: baseTime.addingTimeInterval(120),
                latitude: 52.35692,
                longitude: 4.88852,
                bagColor: "blue",
                bikeBrand: "vanmoof",
                bagOrigin: "albert-heijn"
            ),
            BagMLDuplicateCandidate(
                id: idC,
                capturedAt: baseTime.addingTimeInterval(240),
                latitude: 52.35693,
                longitude: 4.88853,
                bagColor: "blue",
                bikeBrand: "vanmoof",
                bagOrigin: "albert-heijn"
            ),
            BagMLDuplicateCandidate(
                id: idOtherBrand,
                capturedAt: baseTime.addingTimeInterval(180),
                latitude: 52.35691,
                longitude: 4.88851,
                bagColor: "blue",
                bikeBrand: "cowboy",
                bagOrigin: "albert-heijn"
            ),
        ]

        let records: [UUID: BagMLFeatureRecord] = [
            idA: recA,
            idB: recB,
            idC: recC,
            idOtherBrand: recOtherBrand,
        ]
        let pairs = BagMLClassifier.findDuplicatePairs(candidates: candidates, records: records)
        XCTAssertTrue(pairs.allSatisfy { $0.firstID != idOtherBrand && $0.secondID != idOtherBrand })

        let capturedAtByID: [UUID: Date] = [
            idA: baseTime,
            idB: baseTime.addingTimeInterval(120),
            idC: baseTime.addingTimeInterval(240),
        ]
        let groups = BagMLClassifier.groupDuplicatePairs(pairs: pairs, capturedAtByID: capturedAtByID)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].memberIDs, [idA, idB, idC])
    }

    func testLookalikesFarApartInTimeAndPlaceAreNotDuplicates() {
        let hist = [Float](repeating: 0.1, count: 24)
        let vector = BagMLClassifier.l2Normalize([1, 0.2, 0.1])
        let ids = (0..<4).map { _ in UUID() }
        var records: [UUID: BagMLFeatureRecord] = [:]
        for id in ids {
            records[id] = BagMLFeatureRecord(
                specimenID: id, imageFingerprint: id.uuidString,
                featureVector: vector, colorHistogram: hist, ocrTokens: []
            )
        }
        let start = Date(timeIntervalSince1970: 1_712_400_000)
        let day: TimeInterval = 86_400
        let candidates = [
            BagMLDuplicateCandidate(id: ids[0], capturedAt: start, latitude: 52.3740, longitude: 4.8800),
            BagMLDuplicateCandidate(id: ids[1], capturedAt: start.addingTimeInterval(15 * day), latitude: 52.3700, longitude: 4.8870),
            BagMLDuplicateCandidate(id: ids[2], capturedAt: start.addingTimeInterval(400 * day), latitude: 52.3740, longitude: 4.8800),
            // A burst of the first bike seconds later, 30 m of GPS drift away.
            BagMLDuplicateCandidate(id: ids[3], capturedAt: start.addingTimeInterval(5), latitude: 52.37427, longitude: 4.8800),
        ]
        let pairs = BagMLClassifier.findDuplicatePairs(candidates: candidates, records: records)
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(Set([pairs[0].firstID, pairs[0].secondID]), Set([ids[0], ids[3]]))
    }

    func testBagMLFeatureRecordDecodesLegacyJSONWithoutFullFeatureVector() throws {
        let id = UUID()
        let json = """
        {
          "specimenID": "\(id.uuidString)",
          "imageFingerprint": "fp-legacy",
          "featureVector": [1.0, 0.0],
          "colorHistogram": [0.5, 0.5],
          "ocrTokens": ["Albert Heijn"],
          "extractedAt": 0
        }
        """
        let decoded = try JSONDecoder().decode(BagMLFeatureRecord.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.specimenID, id)
        XCTAssertEqual(decoded.featureVector, [1.0, 0.0])
        XCTAssertEqual(decoded.fullFeatureVector, [])
        XCTAssertEqual(decoded.ocrTokens, ["Albert Heijn"])
    }
}
