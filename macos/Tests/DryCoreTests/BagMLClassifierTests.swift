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
}
