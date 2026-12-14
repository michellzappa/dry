#if canImport(Accelerate)
import Accelerate
#endif
import Foundation

/// Cached Vision embedding, center-saddle HSV histogram, and OCR tokens for one Specimen.
public struct BagMLFeatureRecord: Codable, Equatable, Sendable {
    public let specimenID: UUID
    public let imageFingerprint: String
    public let featureVector: [Float]
    public let fullFeatureVector: [Float]
    public let colorHistogram: [Float]
    public let ocrTokens: [String]
    /// Fraction of the 4:5 frame occupied by the primary salient subject (bag/saddle), in 0...1.
    public let subjectFrameCoverage: Double?
    /// Non-flip-invariant 4x4 spatial gradient-orientation descriptor (64 floats) for left/right saddle facing.
    public let facingDescriptor: [Float]
    public let extractedAt: Date

    private enum CodingKeys: String, CodingKey {
        case specimenID
        case imageFingerprint
        case featureVector
        case fullFeatureVector
        case colorHistogram
        case ocrTokens
        case subjectFrameCoverage
        case facingDescriptor
        case extractedAt
    }

    public init(
        specimenID: UUID,
        imageFingerprint: String,
        featureVector: [Float],
        fullFeatureVector: [Float] = [],
        colorHistogram: [Float],
        ocrTokens: [String],
        subjectFrameCoverage: Double? = nil,
        facingDescriptor: [Float] = [],
        extractedAt: Date = Date()
    ) {
        self.specimenID = specimenID
        self.imageFingerprint = imageFingerprint
        self.featureVector = featureVector
        self.fullFeatureVector = fullFeatureVector
        self.colorHistogram = colorHistogram
        self.ocrTokens = ocrTokens
        self.subjectFrameCoverage = subjectFrameCoverage
        self.facingDescriptor = facingDescriptor
        self.extractedAt = extractedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        specimenID = try container.decode(UUID.self, forKey: .specimenID)
        imageFingerprint = try container.decode(String.self, forKey: .imageFingerprint)
        featureVector = try container.decode([Float].self, forKey: .featureVector)
        fullFeatureVector = try container.decodeIfPresent([Float].self, forKey: .fullFeatureVector) ?? []
        colorHistogram = try container.decode([Float].self, forKey: .colorHistogram)
        ocrTokens = try container.decode([String].self, forKey: .ocrTokens)
        subjectFrameCoverage = try container.decodeIfPresent(Double.self, forKey: .subjectFrameCoverage)
        facingDescriptor = try container.decodeIfPresent([Float].self, forKey: .facingDescriptor) ?? []
        extractedAt = try container.decode(Date.self, forKey: .extractedAt)
    }
}

/// Source signal that produced a Bag ML prediction candidate.
public enum BagMLPredictionSource: String, Codable, Equatable, Sendable {
    case ocr
    case visual
    case combined

    public var displayLabel: String {
        switch self {
        case .ocr: return "OCR"
        case .visual: return "Visual"
        case .combined: return "OCR + Visual"
        }
    }
}

/// Ranked candidate prediction for a Specimen's bag origin brand.
public struct BagMLCandidate: Codable, Equatable, Identifiable, Sendable {
    public var id: String { label }

    public let label: String
    public let confidence: Double
    public let source: BagMLPredictionSource

    public init(label: String, confidence: Double, source: BagMLPredictionSource) {
        self.label = label
        self.confidence = confidence
        self.source = source
    }
}

/// Complete Bag ML prediction payload attached to one Specimen.
public struct BagMLPrediction: Codable, Equatable, Sendable {
    public let specimenID: UUID
    public let topCandidates: [BagMLCandidate]
    public let matchedOCRTokens: [String]
    public let predictedBikeBrand: String?

    public init(
        specimenID: UUID,
        topCandidates: [BagMLCandidate],
        matchedOCRTokens: [String],
        predictedBikeBrand: String?
    ) {
        self.specimenID = specimenID
        self.topCandidates = topCandidates
        self.matchedOCRTokens = matchedOCRTokens
        self.predictedBikeBrand = predictedBikeBrand
    }
}

/// One Leave-One-Out result: the top confidence the classifier gave a labeled bike, and whether its top label was right.
public struct BagMLOutcome: Codable, Equatable, Sendable {
    public let confidence: Double
    public let correct: Bool

    public init(confidence: Double, correct: Bool) {
        self.confidence = confidence
        self.correct = correct
    }
}

/// Measured precision of top guesses at or above a confidence threshold.
public struct BagMLCalibration: Equatable, Sendable {
    /// Labeled bikes whose Leave-One-Out top guess reached the threshold.
    public let sampleCount: Int
    /// Of those, how many had the right label.
    public let correctCount: Int

    public var precision: Double? {
        sampleCount > 0 ? Double(correctCount) / Double(sampleCount) : nil
    }
}

/// One untagged Specimen whose top guess is safe enough to accept without review.
public struct BagMLAutoAcceptCandidate: Equatable, Sendable {
    public let specimenID: UUID
    public let label: String
    public let confidence: Double
}

/// Predicted dominant bag color category and CSS hex swatch from 24-bin HSV histogram.
public struct BagMLColorPrediction: Equatable, Sendable {
    public let colorID: String
    public let confidence: Double
    public let hexColor: String

    public init(colorID: String, confidence: Double, hexColor: String) {
        self.colorID = colorID
        self.confidence = confidence
        self.hexColor = hexColor
    }
}

/// Predicted electric bike brand with confidence, provenance, and publish-threshold status.
public struct BagMLBikeBrandPrediction: Equatable, Sendable {
    public let brandID: String
    public let confidence: Double
    public let source: BagMLPredictionSource
    public let meetsPublishThreshold: Bool

    public init(
        brandID: String,
        confidence: Double,
        source: BagMLPredictionSource,
        meetsPublishThreshold: Bool
    ) {
        self.brandID = brandID
        self.confidence = confidence
        self.source = source
        self.meetsPublishThreshold = meetsPublishThreshold
    }
}

/// Predicted saddle facing direction (`left` or `right`) with confidence score.
public struct BagMLSaddleFacingPrediction: Equatable, Sendable {
    public let facingID: String
    public let confidence: Double
    public let meetsPublishThreshold: Bool

    public init(
        facingID: String,
        confidence: Double,
        meetsPublishThreshold: Bool
    ) {
        self.facingID = facingID
        self.confidence = confidence
        self.meetsPublishThreshold = meetsPublishThreshold
    }
}

/// One nearest training example matched by visual similarity.
public struct BagMLNeighborMatch: Equatable, Sendable {
    public let specimenID: UUID
    public let label: String
    public let similarity: Double

    public init(specimenID: UUID, label: String, similarity: Double) {
        self.specimenID = specimenID
        self.label = label
        self.similarity = similarity
    }
}

/// Minimal timestamp and coordinate metadata for duplicate-pair detection.
public struct BagMLDuplicateCandidate: Equatable, Sendable {
    public let id: UUID
    public let capturedAt: Date
    public let latitude: Double?
    public let longitude: Double?
    public let bagColor: String?
    public let bikeBrand: String?
    public let bagOrigin: String?

    public init(
        id: UUID,
        capturedAt: Date,
        latitude: Double?,
        longitude: Double?,
        bagColor: String? = nil,
        bikeBrand: String? = nil,
        bagOrigin: String? = nil
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.latitude = latitude
        self.longitude = longitude
        self.bagColor = bagColor
        self.bikeBrand = bikeBrand
        self.bagOrigin = bagOrigin
    }
}

/// Two visually or spatio-temporally similar sightings flagged for optional merge.
public struct BagMLDuplicatePair: Equatable, Identifiable, Sendable {
    public let id: String
    public let firstID: UUID
    public let secondID: UUID
    public let similarity: Double
    public let distanceMeters: Double?
    public let timeDeltaSeconds: Double

    public init(
        firstID: UUID,
        secondID: UUID,
        similarity: Double,
        distanceMeters: Double?,
        timeDeltaSeconds: Double
    ) {
        let sortedIDs = [firstID.uuidString, secondID.uuidString].sorted()
        self.id = "\(sortedIDs[0])|\(sortedIDs[1])"
        self.firstID = firstID
        self.secondID = secondID
        self.similarity = similarity
        self.distanceMeters = distanceMeters
        self.timeDeltaSeconds = timeDeltaSeconds
    }
}

/// Connected cluster of two or more likely duplicate sightings, ordered deterministically.
public struct BagMLDuplicateGroup: Equatable, Identifiable, Sendable {
    public let id: String
    public let memberIDs: [UUID]
    public let pairs: [BagMLDuplicatePair]
    public let maxSimilarity: Double
    public let minDistanceMeters: Double?
    public let maxTimeDeltaSeconds: Double

    public init(
        memberIDs: [UUID],
        pairs: [BagMLDuplicatePair],
        maxSimilarity: Double,
        minDistanceMeters: Double?,
        maxTimeDeltaSeconds: Double
    ) {
        let sortedIDs = memberIDs.map(\.uuidString).sorted()
        self.id = sortedIDs.joined(separator: "|")
        self.memberIDs = memberIDs
        self.pairs = pairs
        self.maxSimilarity = maxSimilarity
        self.minDistanceMeters = minDistanceMeters
        self.maxTimeDeltaSeconds = maxTimeDeltaSeconds
    }
}

/// Summary of labeled training examples and Leave-One-Out validation accuracy.
public struct BagMLEvaluationSummary: Codable, Equatable, Sendable {
    public static let empty = BagMLEvaluationSummary(
        labeledCount: 0,
        distinctBrands: 0,
        countsByBrand: [:],
        leaveOneOutEvaluatedCount: 0,
        leaveOneOutCorrectCount: 0,
        leaveOneOutAccuracy: nil
    )

    /// Every Leave-One-Out result, used to measure precision at a threshold.
    public let leaveOneOutOutcomes: [BagMLOutcome]

    public let labeledCount: Int
    public let distinctBrands: Int
    public let countsByBrand: [String: Int]
    public let leaveOneOutEvaluatedCount: Int
    public let leaveOneOutCorrectCount: Int
    public let leaveOneOutAccuracy: Double?

    public init(
        labeledCount: Int,
        distinctBrands: Int,
        countsByBrand: [String: Int],
        leaveOneOutEvaluatedCount: Int,
        leaveOneOutCorrectCount: Int,
        leaveOneOutAccuracy: Double?,
        leaveOneOutOutcomes: [BagMLOutcome] = []
    ) {
        self.leaveOneOutOutcomes = leaveOneOutOutcomes
        self.labeledCount = labeledCount
        self.distinctBrands = distinctBrands
        self.countsByBrand = countsByBrand
        self.leaveOneOutEvaluatedCount = leaveOneOutEvaluatedCount
        self.leaveOneOutCorrectCount = leaveOneOutCorrectCount
        self.leaveOneOutAccuracy = leaveOneOutAccuracy
    }

    /// Precision of Leave-One-Out top guesses whose confidence is at least `threshold`.
    public func calibration(atThreshold threshold: Double) -> BagMLCalibration {
        let above = leaveOneOutOutcomes.filter { $0.confidence >= threshold }
        return BagMLCalibration(sampleCount: above.count, correctCount: above.filter(\.correct).count)
    }
}

/// Pure similarity-based k-NN + class-prototype classifier with Dutch retail OCR lexicon fusion.
public enum BagMLClassifier {
    private struct LexiconRule {
        let label: String
        let phrases: [String]
        let wholeWords: [String]
    }

    private static let temperature = 0.08
    private static let visualWeightKNN = 0.65
    private static let visualWeightPrototype = 0.35

    private static let bagOriginRules: [LexiconRule] = [
        LexiconRule(label: "albert-heijn", phrases: ["albert heijn", "albertheijn", "ah.nl", "bonuskaart"], wholeWords: ["ah"]),
        LexiconRule(label: "jumbo", phrases: ["hallo jumbo"], wholeWords: ["jumbo"]),
        LexiconRule(label: "dirk", phrases: ["dirk van den broek"], wholeWords: ["dirk"]),
        LexiconRule(label: "lidl", phrases: [], wholeWords: ["lidl"]),
        LexiconRule(label: "aldi", phrases: [], wholeWords: ["aldi"]),
        LexiconRule(label: "ekoplaza", phrases: ["eko plaza"], wholeWords: ["ekoplaza"]),
        LexiconRule(label: "odin", phrases: ["de nieuwe band"], wholeWords: ["odin"]),
        LexiconRule(label: "hema", phrases: ["hema.nl"], wholeWords: ["hema"]),
        LexiconRule(label: "action", phrases: [], wholeWords: ["action"]),
        LexiconRule(label: "kruidvat", phrases: [], wholeWords: ["kruidvat"]),
        LexiconRule(label: "etos", phrases: [], wholeWords: ["etos"]),
        LexiconRule(label: "vomar", phrases: ["vomar voordeelmarkt"], wholeWords: ["vomar"]),
        LexiconRule(label: "plus", phrases: ["plus supermarkt"], wholeWords: ["plus"]),
        LexiconRule(label: "dekamarkt", phrases: ["deka markt"], wholeWords: ["dekamarkt"]),
        LexiconRule(label: "ikea", phrases: ["ikea.nl", "ikea.com"], wholeWords: ["ikea"]),
        LexiconRule(label: "bol", phrases: ["bol.com", "bol com"], wholeWords: []),
        LexiconRule(label: "postnl", phrases: ["post nl", "postnl.nl"], wholeWords: ["postnl"]),
        LexiconRule(label: "dhl", phrases: ["dhl express", "dhl parcel"], wholeWords: ["dhl"]),
        LexiconRule(label: "amazon", phrases: ["amazon.nl", "amazon.de", "amazon.com"], wholeWords: ["amazon"]),
        LexiconRule(label: "gall-en-gall", phrases: ["gall & gall", "gall en gall"], wholeWords: []),
        LexiconRule(label: "praxis", phrases: [], wholeWords: ["praxis"]),
        LexiconRule(label: "gamma", phrases: [], wholeWords: ["gamma"]),
        LexiconRule(label: "zeeman", phrases: [], wholeWords: ["zeeman"]),
        LexiconRule(label: "mailer", phrases: ["verzendzak", "briefpost", "parcel"], wholeWords: [])
    ]

    private static let bikeBrandRules: [LexiconRule] = [
        LexiconRule(label: "vanmoof", phrases: ["van moof", "vanmoof"], wholeWords: ["vanmoof"]),
        LexiconRule(label: "cowboy", phrases: [], wholeWords: ["cowboy"]),
        LexiconRule(label: "veloretti", phrases: [], wholeWords: ["veloretti"]),
        LexiconRule(label: "gazelle", phrases: [], wholeWords: ["gazelle"]),
        LexiconRule(label: "batavus", phrases: [], wholeWords: ["batavus"]),
        LexiconRule(label: "cortina", phrases: [], wholeWords: ["cortina"]),
        LexiconRule(label: "swapfiets", phrases: ["swap fiets"], wholeWords: ["swapfiets"]),
        LexiconRule(label: "urban-arrow", phrases: ["urban arrow", "urbanarrow"], wholeWords: [])
    ]

    public static func l2Normalize(_ vector: [Float]) -> [Float] {
        guard !vector.isEmpty else { return [] }
        var sumSq: Double = 0.0
        for val in vector {
            sumSq += Double(val) * Double(val)
        }
        guard sumSq > 1e-12 else {
            return Array(repeating: 0, count: vector.count)
        }
        let invNorm = Float(1.0 / sqrt(sumSq))
        return vector.map { $0 * invNorm }
    }

    public static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0.0 }
        #if canImport(Accelerate)
        let n = vDSP_Length(a.count)
        var dot: Float = 0.0
        var normA: Float = 0.0
        var normB: Float = 0.0
        a.withUnsafeBufferPointer { bufA in
            b.withUnsafeBufferPointer { bufB in
                guard let ptrA = bufA.baseAddress, let ptrB = bufB.baseAddress else { return }
                vDSP_dotpr(ptrA, 1, ptrB, 1, &dot, n)
                vDSP_dotpr(ptrA, 1, ptrA, 1, &normA, n)
                vDSP_dotpr(ptrB, 1, ptrB, 1, &normB, n)
            }
        }
        let denom = sqrt(Double(normA)) * sqrt(Double(normB))
        guard denom > 1e-12 else { return 0.0 }
        return min(max(Double(dot) / denom, -1.0), 1.0)
        #else
        var dot: Double = 0.0
        var normA: Double = 0.0
        var normB: Double = 0.0
        for i in 0..<a.count {
            let av = Double(a[i])
            let bv = Double(b[i])
            dot += av * bv
            normA += av * av
            normB += bv * bv
        }
        let denom = sqrt(normA) * sqrt(normB)
        guard denom > 1e-12 else { return 0.0 }
        return min(max(dot / denom, -1.0), 1.0)
        #endif
    }

    public static func matchOCRBagOrigins(
        tokens: [String],
        customLabels: [String] = []
    ) -> [(label: String, matchedText: String)] {
        let context = makeOCRSearchContext(tokens: tokens)
        guard !context.normalizedJoined.isEmpty else { return [] }

        var matches: [(label: String, matchedText: String)] = []
        var seenLabels = Set<String>()

        for rule in bagOriginRules {
            if let hit = firstMatch(in: context, rule: rule), seenLabels.insert(rule.label).inserted {
                matches.append((label: rule.label, matchedText: hit))
            }
        }

        for custom in customLabels {
            let trimmed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
            let folded = normalizeText(trimmed)
            guard folded.count >= 4, !seenLabels.contains(trimmed) else { continue }
            if context.words.contains(folded) || context.normalizedJoined.contains(folded) {
                seenLabels.insert(trimmed)
                matches.append((label: trimmed, matchedText: folded))
            }
        }

        return matches
    }

    public static func matchOCRBikeBrand(tokens: [String]) -> String? {
        let context = makeOCRSearchContext(tokens: tokens)
        guard !context.normalizedJoined.isEmpty else { return nil }
        for rule in bikeBrandRules {
            if firstMatch(in: context, rule: rule) != nil {
                return rule.label
            }
        }
        return nil
    }

    public static func predict(
        target: BagMLFeatureRecord,
        trainingSet: [(label: String, record: BagMLFeatureRecord)],
        customLabels: [String] = [],
        topK: Int = 7,
        excludeSpecimenID: UUID? = nil
    ) -> BagMLPrediction {
        let ocrMatches = matchOCRBagOrigins(tokens: target.ocrTokens, customLabels: customLabels)
        let ocrLabels = Set(ocrMatches.map(\.label))
        let ocrMatchedTexts = ocrMatches.map(\.matchedText)
        let predictedBikeBrand = matchOCRBikeBrand(tokens: target.ocrTokens)

        let filteredTraining = trainingSet.compactMap { item -> (label: String, record: BagMLFeatureRecord)? in
            if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                return nil
            }
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !item.record.featureVector.isEmpty else {
                return nil
            }
            return (trimmed, item.record)
        }

        let visualDist = scoreVisualDistribution(
            targetPrimary: target.featureVector,
            targetSecondary: target.colorHistogram,
            secondaryWeight: 0.22,
            trainingSamples: filteredTraining.map { ($0.label, $0.record.featureVector, $0.record.colorHistogram) },
            topK: topK
        )
        let visualScoresByClass = visualDist.scoresByClass
        let maxVisualSim = visualDist.maxSimilarity
        let distinctVisualClassCount = visualDist.distinctClasses

        // Fuse OCR brand signals with visual class probabilities.
        var fusedRawScores: [String: Double] = visualScoresByClass
        for (idx, match) in ocrMatches.enumerated() {
            let ocrBoost = idx == 0 ? 1.25 : 0.85
            fusedRawScores[match.label] = (fusedRawScores[match.label] ?? 0.0) + ocrBoost
        }

        let totalFused = fusedRawScores.values.reduce(0.0, +)
        guard totalFused > 0 else {
            return BagMLPrediction(
                specimenID: target.specimenID,
                topCandidates: [],
                matchedOCRTokens: ocrMatchedTexts,
                predictedBikeBrand: predictedBikeBrand
            )
        }

        let singleClassVisualScale = (distinctVisualClassCount == 1 && ocrMatches.isEmpty)
            ? min(max((maxVisualSim - 0.15) / 0.65, 0.20), 0.90)
            : 1.0

        var unsortedCandidates: [BagMLCandidate] = []
        unsortedCandidates.reserveCapacity(fusedRawScores.count)
        for (label, score) in fusedRawScores {
            let scaled = (score / totalFused) * singleClassVisualScale
            let conf = min(max(scaled, 0.0), 1.0)
            let hasOCR = ocrLabels.contains(label)
            let visualScore = visualScoresByClass[label] ?? 0.0
            let source: BagMLPredictionSource
            if hasOCR && visualScore >= 0.05 {
                source = .combined
            } else if hasOCR {
                source = .ocr
            } else {
                source = .visual
            }
            unsortedCandidates.append(BagMLCandidate(label: label, confidence: conf, source: source))
        }

        unsortedCandidates.sort { lhs, rhs in
            if lhs.confidence == rhs.confidence {
                return lhs.label < rhs.label
            }
            return lhs.confidence > rhs.confidence
        }
        let candidates = Array(unsortedCandidates.prefix(3))

        return BagMLPrediction(
            specimenID: target.specimenID,
            topCandidates: candidates,
            matchedOCRTokens: ocrMatchedTexts,
            predictedBikeBrand: predictedBikeBrand
        )
    }

    public static func evaluateLeaveOneOut(
        labeled: [(label: String, record: BagMLFeatureRecord)],
        customLabels: [String] = [],
        topK: Int = 7
    ) -> BagMLEvaluationSummary {
        var valid: [(label: String, record: BagMLFeatureRecord)] = []
        var countsByBrand: [String: Int] = [:]

        for item in labeled {
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !item.record.featureVector.isEmpty else { continue }
            valid.append((trimmed, item.record))
            countsByBrand[trimmed, default: 0] += 1
        }

        guard !valid.isEmpty else {
            return .empty
        }

        var evaluatedCount = 0
        var correctCount = 0
        var outcomes: [BagMLOutcome] = []
        for item in valid where (countsByBrand[item.label] ?? 0) >= 2 {
            let prediction = predict(
                target: item.record,
                trainingSet: valid,
                customLabels: customLabels,
                topK: topK,
                excludeSpecimenID: item.record.specimenID
            )
            evaluatedCount += 1
            let correct = prediction.topCandidates.first?.label == item.label
            if correct {
                correctCount += 1
            }
            outcomes.append(BagMLOutcome(confidence: prediction.topCandidates.first?.confidence ?? 0, correct: correct))
        }

        let accuracy: Double? = evaluatedCount > 0 ? Double(correctCount) / Double(evaluatedCount) : nil
        return BagMLEvaluationSummary(
            labeledCount: valid.count,
            distinctBrands: countsByBrand.count,
            countsByBrand: countsByBrand,
            leaveOneOutEvaluatedCount: evaluatedCount,
            leaveOneOutCorrectCount: correctCount,
            leaveOneOutAccuracy: accuracy,
            leaveOneOutOutcomes: outcomes
        )
    }

    /// Untagged Specimens whose top guess may be accepted without review.
    ///
    /// A guess qualifies when its confidence is at least `threshold` and it leads the
    /// runner-up by at least `minimumMargin`, so two close brands never auto-accept.
    public static func autoAcceptPlan(
        predictions: [UUID: BagMLPrediction],
        untaggedSpecimenIDs: Set<UUID>,
        threshold: Double,
        minimumMargin: Double = 0.15
    ) -> [BagMLAutoAcceptCandidate] {
        predictions.compactMap { id, prediction -> BagMLAutoAcceptCandidate? in
            guard untaggedSpecimenIDs.contains(id),
                  let top = prediction.topCandidates.first,
                  top.confidence >= threshold else { return nil }
            let runnerUp = prediction.topCandidates.dropFirst().first?.confidence ?? 0
            guard top.confidence - runnerUp >= minimumMargin else { return nil }
            return BagMLAutoAcceptCandidate(specimenID: id, label: top.label, confidence: top.confidence)
        }
        .sorted { $0.confidence == $1.confidence ? $0.specimenID.uuidString < $1.specimenID.uuidString : $0.confidence > $1.confidence }
    }

    private struct VisualDistribution {
        let scoresByClass: [String: Double]
        let maxSimilarity: Double
        let distinctClasses: Int
    }

    private static func scoreVisualDistribution(
        targetPrimary: [Float],
        targetSecondary: [Float] = [],
        secondaryWeight: Double = 0.0,
        trainingSamples: [(label: String, primary: [Float], secondary: [Float])],
        topK: Int = 7
    ) -> VisualDistribution {
        guard !trainingSamples.isEmpty && !targetPrimary.isEmpty else {
            return VisualDistribution(scoresByClass: [:], maxSimilarity: 0.0, distinctClasses: 0)
        }

        let primaryWeight = 1.0 - secondaryWeight
        let scoredNeighbors: [(label: String, sim: Double)] = trainingSamples.map { sample in
            let primarySim = cosineSimilarity(targetPrimary, sample.primary)
            let sim: Double
            if secondaryWeight > 0,
               !targetSecondary.isEmpty,
               targetSecondary.count == sample.secondary.count {
                let secSim = cosineSimilarity(targetSecondary, sample.secondary)
                sim = primaryWeight * primarySim + secondaryWeight * secSim
            } else {
                sim = primarySim
            }
            return (sample.label, sim)
        }
        .sorted { $0.sim > $1.sim }

        let maxVisualSim = scoredNeighbors.first?.sim ?? 0.0
        let kNeighbors = Array(scoredNeighbors.prefix(max(topK, 1)))
        var knnExpByClass: [String: Double] = [:]
        var knnTotalExp: Double = 0.0
        for neighbor in kNeighbors {
            let w = exp(neighbor.sim / temperature)
            knnExpByClass[neighbor.label, default: 0.0] += w
            knnTotalExp += w
        }

        var classPrimarySums: [String: [Float]] = [:]
        var classSecondarySums: [String: [Float]] = [:]
        for sample in trainingSamples {
            accumulate(&classPrimarySums, key: sample.label, adding: l2Normalize(sample.primary))
            if secondaryWeight > 0, !sample.secondary.isEmpty {
                accumulate(&classSecondarySums, key: sample.label, adding: l2Normalize(sample.secondary))
            }
        }

        var protoExpByClass: [String: Double] = [:]
        var protoTotalExp: Double = 0.0
        for (label, sumPrimary) in classPrimarySums {
            let protoPrimary = l2Normalize(sumPrimary)
            let primarySim = cosineSimilarity(targetPrimary, protoPrimary)
            let sim: Double
            if secondaryWeight > 0,
               !targetSecondary.isEmpty,
               let sumSecondary = classSecondarySums[label],
               sumSecondary.count == targetSecondary.count {
                let protoSecondary = l2Normalize(sumSecondary)
                let secSim = cosineSimilarity(targetSecondary, protoSecondary)
                sim = primaryWeight * primarySim + secondaryWeight * secSim
            } else {
                sim = primarySim
            }
            let w = exp(sim / temperature)
            protoExpByClass[label] = w
            protoTotalExp += w
        }

        var scoresByClass: [String: Double] = [:]
        for label in Set(knnExpByClass.keys).union(protoExpByClass.keys) {
            let knnProb = knnTotalExp > 0 ? (knnExpByClass[label] ?? 0.0) / knnTotalExp : 0.0
            let protoProb = protoTotalExp > 0 ? (protoExpByClass[label] ?? 0.0) / protoTotalExp : 0.0
            scoresByClass[label] = visualWeightKNN * knnProb + visualWeightPrototype * protoProb
        }

        return VisualDistribution(
            scoresByClass: scoresByClass,
            maxSimilarity: maxVisualSim,
            distinctClasses: classPrimarySums.count
        )
    }

    private static func visualSimilarity(_ a: BagMLFeatureRecord, _ b: BagMLFeatureRecord) -> Double {
        let featSim = cosineSimilarity(a.featureVector, b.featureVector)
        if !a.colorHistogram.isEmpty, a.colorHistogram.count == b.colorHistogram.count {
            let colorSim = cosineSimilarity(a.colorHistogram, b.colorHistogram)
            return 0.78 * featSim + 0.22 * colorSim
        }
        return featSim
    }

    private static func duplicateVisualScore(_ a: BagMLFeatureRecord, _ b: BagMLFeatureRecord) -> Double {
        let saddleScore = visualSimilarity(a, b)
        guard !a.fullFeatureVector.isEmpty,
              a.fullFeatureVector.count == b.fullFeatureVector.count else {
            return saddleScore
        }
        let saddleSim = cosineSimilarity(a.featureVector, b.featureVector)
        let fullSim = cosineSimilarity(a.fullFeatureVector, b.fullFeatureVector)
        let blendedFull: Double
        if !a.colorHistogram.isEmpty, a.colorHistogram.count == b.colorHistogram.count {
            let colorSim = cosineSimilarity(a.colorHistogram, b.colorHistogram)
            blendedFull = 0.45 * saddleSim + 0.38 * fullSim + 0.17 * colorSim
        } else {
            blendedFull = 0.48 * saddleSim + 0.52 * fullSim
        }
        return max(saddleScore, blendedFull)
    }

    private static func normalizedTag(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty,
              trimmed != "unknown",
              trimmed != "none",
              trimmed != "other" else {
            return nil
        }
        return trimmed
    }

    private static func accumulate(_ dict: inout [String: [Float]], key: String, adding vec: [Float]) {
        guard !vec.isEmpty else { return }
        if var existing = dict[key], existing.count == vec.count {
            for i in 0..<vec.count {
                existing[i] += vec[i]
            }
            dict[key] = existing
        } else {
            dict[key] = vec
        }
    }

    private struct OCRSearchContext {
        let normalizedJoined: String
        let words: Set<String>
    }

    private static func makeOCRSearchContext(tokens: [String]) -> OCRSearchContext {
        let joined = tokens.joined(separator: " ")
        let normalized = normalizeText(joined)
        let splitWords = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return OCRSearchContext(
            normalizedJoined: normalized,
            words: Set(splitWords)
        )
    }

    private static func normalizeText(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstMatch(in context: OCRSearchContext, rule: LexiconRule) -> String? {
        for phrase in rule.phrases {
            if context.normalizedJoined.contains(phrase) {
                return phrase
            }
        }
        for word in rule.wholeWords {
            if context.words.contains(word) {
                return word
            }
        }
        return nil
    }

    // MARK: - Bag Color, Bike Brand, Neighbors, 2D Projection & Duplicates

    /// Infers canonical taxonomy color ID and RGB hex swatch from 24-bin L2-normalized HSV descriptor.
    public static func predictBagColor(from colorHistogram: [Float]) -> BagMLColorPrediction? {
        predictBagColor(from: colorHistogram, labeledBagColors: [], excludeSpecimenID: nil)
    }

    /// Infers bag color from HSV prior fused with k-NN + centroid learning over user-corrected bag colors.
    public static func predictBagColor(
        from colorHistogram: [Float],
        labeledBagColors: [(label: String, record: BagMLFeatureRecord)],
        excludeSpecimenID: UUID? = nil
    ) -> BagMLColorPrediction? {
        guard let base = predictHSVBaseBagColor(from: colorHistogram) else {
            return nil
        }

        let usable = labeledBagColors.compactMap { item -> (label: String, record: BagMLFeatureRecord)? in
            if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                return nil
            }
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, item.record.colorHistogram.count >= 24 else {
                return nil
            }
            return (trimmed, item.record)
        }
        guard usable.count >= 2 else {
            return base
        }

        let targetHist = l2Normalize(Array(colorHistogram.prefix(24)))
        let samples = usable.map { ($0.label, l2Normalize(Array($0.record.colorHistogram.prefix(24))), [Float]()) }
        let dist = scoreVisualDistribution(targetPrimary: targetHist, trainingSamples: samples)
        let simScale = min(max((dist.maxSimilarity - 0.65) / 0.25, 0.0), 1.0)
        guard simScale > 0, !dist.scoresByClass.isEmpty else {
            return base
        }

        var fused: [String: Double] = [base.colorID: 0.25]
        let learnedWeight = 0.75 * simScale
        for (label, prob) in dist.scoresByClass {
            fused[label, default: 0.0] += learnedWeight * prob
        }

        let total = fused.values.reduce(0.0, +)
        guard total > 0,
              let best = fused.sorted(by: { lhs, rhs in
                  lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
              }).first else {
            return base
        }

        return BagMLColorPrediction(
            colorID: best.key,
            confidence: min(max(best.value / total, 0.0), 1.0),
            hexColor: base.hexColor
        )
    }

    private static func predictHSVBaseBagColor(from colorHistogram: [Float]) -> BagMLColorPrediction? {
        guard colorHistogram.count >= 24 else { return nil }

        let weights = colorHistogram.prefix(24).map { Double($0) * Double($0) }
        let totalWeight = weights.reduce(0.0, +)
        guard totalWeight > 1e-6 else { return nil }

        var chromaticTotal = 0.0
        var familyWeights: [String: Double] = [:]
        var bestHueBin = 0
        var bestHueWeight = -1.0

        for bin in 0..<16 {
            let w = weights[bin]
            chromaticTotal += w
            if w > bestHueWeight {
                bestHueWeight = w
                bestHueBin = bin
            }
            let h = (Double(bin) + 0.5) / 16.0
            let family: String
            if h < 0.05 || h >= 0.93 {
                family = "red"
            } else if h < 0.12 {
                family = "orange"
            } else if h < 0.21 {
                family = "yellow"
            } else if h < 0.45 {
                family = "green"
            } else if h < 0.72 {
                family = "blue"
            } else {
                family = "other"
            }
            familyWeights[family, default: 0.0] += w
        }

        var neutralTotal = 0.0
        var neutralWeights: [String: Double] = [:]
        var neutralLumWeightedSum = 0.0
        for lumIdx in 0..<8 {
            let w = weights[16 + lumIdx]
            neutralTotal += w
            let lumCenter = (Double(lumIdx) + 0.5) / 8.0
            neutralLumWeightedSum += w * lumCenter
            let bucket: String
            if lumIdx <= 1 {
                bucket = "black"
            } else if lumIdx <= 5 {
                bucket = "grey"
            } else {
                bucket = "white"
            }
            neutralWeights[bucket, default: 0.0] += w
        }

        let normChromatic = chromaticTotal / totalWeight
        let normNeutral = neutralTotal / totalWeight

        if normChromatic >= 0.30 {
            let sortedFamilies = familyWeights.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }
            let hex = hsvToHex(
                hue: (Double(bestHueBin) + 0.5) / 16.0,
                saturation: 0.72,
                value: 0.76
            )
            if let top = sortedFamilies.first {
                if let runnerUp = sortedFamilies.dropFirst().first,
                   runnerUp.value >= 0.28 * chromaticTotal,
                   runnerUp.value / totalWeight >= 0.14 {
                    return BagMLColorPrediction(
                        colorID: "multicolor",
                        confidence: min(max(normChromatic, 0.0), 1.0),
                        hexColor: hex
                    )
                }
                return BagMLColorPrediction(
                    colorID: top.key,
                    confidence: min(max(top.value / max(chromaticTotal, 1e-6), 0.0), 1.0),
                    hexColor: hex
                )
            }
        }

        let topNeutral = neutralWeights.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.first
        let colorID = topNeutral?.key ?? "grey"
        let meanLum = neutralTotal > 1e-6 ? (neutralLumWeightedSum / neutralTotal) : 0.5
        let clampedLum = min(max(meanLum, 0.10), 0.93)
        let grayByte = Int((clampedLum * 255.0).rounded())
        let hex = String(format: "#%02x%02x%02x", grayByte, grayByte, grayByte)
        return BagMLColorPrediction(
            colorID: colorID,
            confidence: min(max((topNeutral?.value ?? normNeutral) / max(neutralTotal, 1e-6), 0.0), 1.0),
            hexColor: hex
        )
    }

    /// Infers e-bike brand from OCR brand logos first, then few-shot visual matches with confidence score.
    public static func predictBikeBrandWithConfidence(
        target: BagMLFeatureRecord,
        labeledBikeBrands: [(label: String, record: BagMLFeatureRecord)],
        excludeSpecimenID: UUID? = nil
    ) -> BagMLBikeBrandPrediction? {
        if let ocrBrand = matchOCRBikeBrand(tokens: target.ocrTokens) {
            return BagMLBikeBrandPrediction(
                brandID: ocrBrand,
                confidence: 0.95,
                source: .ocr,
                meetsPublishThreshold: true
            )
        }
        guard !target.featureVector.isEmpty else { return nil }
        let usable = labeledBikeBrands.compactMap { item -> (label: String, record: BagMLFeatureRecord)? in
            if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                return nil
            }
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !item.record.featureVector.isEmpty else {
                return nil
            }
            return (trimmed, item.record)
        }
        guard !usable.isEmpty else { return nil }

        let samples = usable.map { ($0.label, $0.record.featureVector, [Float]()) }
        let dist = scoreVisualDistribution(targetPrimary: target.featureVector, trainingSamples: samples)
        guard !dist.scoresByClass.isEmpty else { return nil }

        let singleClassVisualScale = (dist.distinctClasses == 1)
            ? min(max((dist.maxSimilarity - 0.15) / 0.65, 0.20), 0.90)
            : 1.0

        let scored: [(label: String, confidence: Double)] = dist.scoresByClass.map { label, score in
            let scaled = score * singleClassVisualScale
            let clamped = min(max(scaled, 0.0), 1.0)
            return (label: label, confidence: clamped)
        }
        let ranked = scored.sorted { lhs, rhs in
            lhs.confidence == rhs.confidence ? lhs.label < rhs.label : lhs.confidence > rhs.confidence
        }

        guard let top = ranked.first else { return nil }
        let runnerUp = ranked.dropFirst().first?.confidence ?? 0.0
        let meetsThreshold = usable.count >= 2 && top.confidence >= 0.72 && (top.confidence - runnerUp) >= 0.15
        return BagMLBikeBrandPrediction(
            brandID: top.label,
            confidence: top.confidence,
            source: .visual,
            meetsPublishThreshold: meetsThreshold
        )
    }

    /// Exact horizontal mirror of a 4x4x4 spatial HOG `facingDescriptor` (64 floats):
    /// mirrors cell columns (`col -> 3 - col`) and swaps diagonal gradient bins (`+45 deg <-> 135 deg`).
    public static func flipFacingDescriptor(_ descriptor: [Float]) -> [Float] {
        guard descriptor.count == 64 else { return descriptor }
        var flipped = [Float](repeating: 0, count: 64)
        for row in 0..<4 {
            for col in 0..<4 {
                let srcBase = (row * 4 + col) * 4
                let dstBase = (row * 4 + (3 - col)) * 4
                flipped[dstBase + 0] = descriptor[srcBase + 0] // 0 deg (horizontal)
                flipped[dstBase + 1] = descriptor[srcBase + 3] // +45 deg <-> 135 deg
                flipped[dstBase + 2] = descriptor[srcBase + 2] // 90 deg (vertical)
                flipped[dstBase + 3] = descriptor[srcBase + 1] // 135 deg <-> +45 deg
            }
        }
        return flipped
    }

    /// Infers saddle facing direction (`left` or `right`).
    /// Prefers the non-flip-invariant 4x4 spatial HOG `facingDescriptor` with exact horizontal-mirror
    /// data augmentation (turning every labeled `right` into a valid `left` and vice versa so classes
    /// are always 50/50 balanced). Falls back to class-balanced FeaturePrint similarity if descriptors
    /// have not been backfilled yet.
    public static func predictSaddleFacingWithConfidence(
        target: BagMLFeatureRecord,
        labeledSaddleFacings: [(label: String, record: BagMLFeatureRecord)],
        excludeSpecimenID: UUID? = nil
    ) -> BagMLSaddleFacingPrediction? {
        // Primary path: mirror-augmented 4x4 spatial HOG descriptor (non-flip-invariant).
        if target.facingDescriptor.count == 64 {
            let targetHog = l2Normalize(target.facingDescriptor)
            var leftVectors: [[Float]] = []
            var rightVectors: [[Float]] = []
            for item in labeledSaddleFacings {
                if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                    continue
                }
                guard item.record.facingDescriptor.count == 64 else { continue }
                let normalized = item.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard normalized == "left" || normalized == "right" else { continue }
                let vec = l2Normalize(item.record.facingDescriptor)
                let mirrored = flipFacingDescriptor(vec)
                if normalized == "left" {
                    leftVectors.append(vec)
                    rightVectors.append(mirrored)
                } else {
                    rightVectors.append(vec)
                    leftVectors.append(mirrored)
                }
            }

            if leftVectors.count >= 4, rightVectors.count >= 4 {
                let k = min(7, leftVectors.count)
                func hogClassScore(_ vectors: [[Float]]) -> Double {
                    let sims = vectors.map { cosineSimilarity(targetHog, $0) }.sorted(by: >)
                    let topSims = Array(sims.prefix(k))
                    let knnMean = topSims.reduce(0.0, +) / Double(max(topSims.count, 1))
                    var sum = [Float](repeating: 0, count: 64)
                    for vec in vectors {
                        for i in 0..<64 { sum[i] += vec[i] }
                    }
                    let proto = l2Normalize(sum)
                    let protoSim = cosineSimilarity(targetHog, proto)
                    return 0.60 * knnMean + 0.40 * protoSim
                }

                let leftRaw = hogClassScore(leftVectors)
                let rightRaw = hogClassScore(rightVectors)
                let hogTemp = 0.08
                let maxRaw = max(leftRaw, rightRaw)
                let leftExp = exp((leftRaw - maxRaw) / hogTemp)
                let rightExp = exp((rightRaw - maxRaw) / hogTemp)
                let totalExp = leftExp + rightExp
                if totalExp > 0 {
                    let leftConf = min(max(leftExp / totalExp, 0.0), 1.0)
                    let rightConf = min(max(rightExp / totalExp, 0.0), 1.0)
                    let topLabel = leftConf >= rightConf ? "left" : "right"
                    let topConf = max(leftConf, rightConf)
                    let runnerConf = min(leftConf, rightConf)
                    let meetsThreshold = topConf >= 0.56 && (topConf - runnerConf) >= 0.12
                    return BagMLSaddleFacingPrediction(
                        facingID: topLabel,
                        confidence: topConf,
                        meetsPublishThreshold: meetsThreshold
                    )
                }
            }
        }

        let targetPrimary = target.fullFeatureVector.isEmpty ? target.featureVector : target.fullFeatureVector
        guard !targetPrimary.isEmpty else { return nil }

        let usable = labeledSaddleFacings.compactMap { item -> (label: String, primary: [Float], secondary: [Float])? in
            if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                return nil
            }
            let normalized = item.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard normalized == "left" || normalized == "right" else { return nil }
            let primary = item.record.fullFeatureVector.isEmpty ? item.record.featureVector : item.record.fullFeatureVector
            guard primary.count == targetPrimary.count else { return nil }
            let secondary = item.record.featureVector.count == target.featureVector.count ? item.record.featureVector : []
            return (normalized, primary, secondary)
        }

        let leftSamples = usable.filter { $0.label == "left" }
        let rightSamples = usable.filter { $0.label == "right" }
        guard leftSamples.count >= 2, rightSamples.count >= 2 else { return nil }

        let secondaryWeight = 0.35
        let primaryWeight = 1.0 - secondaryWeight
        let kPerClass = min(5, leftSamples.count, rightSamples.count)

        func pairSimilarity(_ sample: (label: String, primary: [Float], secondary: [Float])) -> Double {
            let primarySim = cosineSimilarity(targetPrimary, sample.primary)
            if !target.featureVector.isEmpty, sample.secondary.count == target.featureVector.count {
                let secSim = cosineSimilarity(target.featureVector, sample.secondary)
                return primaryWeight * primarySim + secondaryWeight * secSim
            }
            return primarySim
        }

        func balancedClassScore(_ samples: [(label: String, primary: [Float], secondary: [Float])]) -> Double {
            let sims = samples.map(pairSimilarity).sorted(by: >)
            let topSims = Array(sims.prefix(kPerClass))
            let knnMean = topSims.reduce(0.0, +) / Double(max(topSims.count, 1))

            var primarySum: [Float] = []
            var secondarySum: [Float] = []
            for sample in samples {
                let normP = l2Normalize(sample.primary)
                if primarySum.isEmpty {
                    primarySum = normP
                } else {
                    for i in 0..<primarySum.count { primarySum[i] += normP[i] }
                }
                if !sample.secondary.isEmpty {
                    let normS = l2Normalize(sample.secondary)
                    if secondarySum.isEmpty {
                        secondarySum = normS
                    } else if secondarySum.count == normS.count {
                        for i in 0..<secondarySum.count { secondarySum[i] += normS[i] }
                    }
                }
            }
            let protoPrimary = l2Normalize(primarySum)
            let protoPrimarySim = cosineSimilarity(targetPrimary, protoPrimary)
            let protoSim: Double
            if !target.featureVector.isEmpty, secondarySum.count == target.featureVector.count {
                let protoSecondary = l2Normalize(secondarySum)
                let protoSecSim = cosineSimilarity(target.featureVector, protoSecondary)
                protoSim = primaryWeight * protoPrimarySim + secondaryWeight * protoSecSim
            } else {
                protoSim = protoPrimarySim
            }
            return visualWeightKNN * knnMean + visualWeightPrototype * protoSim
        }

        let leftRaw = balancedClassScore(leftSamples)
        let rightRaw = balancedClassScore(rightSamples)
        let maxRaw = max(leftRaw, rightRaw)
        let leftExp = exp((leftRaw - maxRaw) / temperature)
        let rightExp = exp((rightRaw - maxRaw) / temperature)
        let totalExp = leftExp + rightExp
        guard totalExp > 0 else { return nil }

        let leftConf = min(max(leftExp / totalExp, 0.0), 1.0)
        let rightConf = min(max(rightExp / totalExp, 0.0), 1.0)
        let ranked: [(label: String, confidence: Double)] =
            leftConf >= rightConf
                ? [("left", leftConf), ("right", rightConf)]
                : [("right", rightConf), ("left", leftConf)]

        guard let top = ranked.first else { return nil }
        let runnerUp = ranked.dropFirst().first?.confidence ?? 0.0
        let meetsThreshold = top.confidence >= 0.58 && (top.confidence - runnerUp) >= 0.14
        return BagMLSaddleFacingPrediction(
            facingID: top.label,
            confidence: top.confidence,
            meetsPublishThreshold: meetsThreshold
        )
    }

    /// Returns top hand-labeled neighbors ranked by visual similarity.
    public static func nearestTrainingNeighbors(
        target: BagMLFeatureRecord,
        trainingSet: [(label: String, record: BagMLFeatureRecord)],
        limit: Int = 3,
        excludeSpecimenID: UUID? = nil
    ) -> [BagMLNeighborMatch] {
        guard !target.featureVector.isEmpty, limit > 0 else { return [] }
        return trainingSet.compactMap { item -> BagMLNeighborMatch? in
            if let excludeSpecimenID, item.record.specimenID == excludeSpecimenID {
                return nil
            }
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !item.record.featureVector.isEmpty else {
                return nil
            }
            let sim = min(max(visualSimilarity(target, item.record), 0.0), 1.0)
            return BagMLNeighborMatch(
                specimenID: item.record.specimenID,
                label: trimmed,
                similarity: sim
            )
        }
        .sorted { lhs, rhs in
            lhs.similarity == rhs.similarity
                ? lhs.specimenID.uuidString < rhs.specimenID.uuidString
                : lhs.similarity > rhs.similarity
        }
        .prefix(limit)
        .map { $0 }
    }

    /// Computes normalized 2D PCA coordinates in [0.06, 0.94] across all scanned feature records.
    public static func projectEmbeddings2D(
        records: [BagMLFeatureRecord]
    ) -> [UUID: (x: Double, y: Double)] {
        let valid = records
            .filter { !$0.featureVector.isEmpty }
            .sorted { $0.specimenID.uuidString < $1.specimenID.uuidString }
        guard !valid.isEmpty else { return [:] }
        if valid.count == 1 {
            return [valid[0].specimenID: (0.5, 0.5)]
        }

        let featDim = valid.map(\.featureVector.count).max() ?? 0
        let colorDim = valid.map(\.colorHistogram.count).max() ?? 0
        let totalDim = featDim + colorDim
        guard totalDim >= 2 else {
            var uniform: [UUID: (x: Double, y: Double)] = [:]
            for item in valid {
                uniform[item.specimenID] = (0.5, 0.5)
            }
            return uniform
        }

        var matrix: [[Double]] = valid.map { record in
            var row = [Double](repeating: 0.0, count: totalDim)
            for (i, v) in record.featureVector.enumerated() where i < featDim {
                row[i] = Double(v) * 0.78
            }
            for (j, c) in record.colorHistogram.enumerated() where j < colorDim {
                row[featDim + j] = Double(c) * 0.22
            }
            return row
        }

        var mean = [Double](repeating: 0.0, count: totalDim)
        for row in matrix {
            for d in 0..<totalDim {
                mean[d] += row[d]
            }
        }
        let invN = 1.0 / Double(valid.count)
        for d in 0..<totalDim {
            mean[d] *= invN
        }
        for i in 0..<matrix.count {
            for d in 0..<totalDim {
                matrix[i][d] -= mean[d]
            }
        }

        let pc1 = principalAxis(matrix: matrix, dim: totalDim, orthogonalTo: nil)
        let pc2 = principalAxis(matrix: matrix, dim: totalDim, orthogonalTo: pc1)

        var rawX = [Double](repeating: 0.0, count: matrix.count)
        var rawY = [Double](repeating: 0.0, count: matrix.count)
        for i in 0..<matrix.count {
            rawX[i] = dot(matrix[i], pc1)
            rawY[i] = dot(matrix[i], pc2)
        }

        let normX = normalizeUnitRange(rawX)
        let normY = normalizeUnitRange(rawY)

        var out: [UUID: (x: Double, y: Double)] = [:]
        out.reserveCapacity(valid.count)
        for i in 0..<valid.count {
            out[valid[i].specimenID] = (normX[i], normY[i])
        }
        return out
    }

    /// Two shots this close in time are a burst of one bike, whatever the GPS says
    /// (city GPS drifts tens of metres between shots seconds apart).
    static let burstTimeDeltaSeconds: Double = 30
    static let burstMaxDistanceMeters: Double = 100

    /// Surfaces likely duplicate sightings for optional review using visual similarity + full-frame + tags + space/time proximity.
    public static func findDuplicatePairs(
        candidates: [BagMLDuplicateCandidate],
        records: [UUID: BagMLFeatureRecord],
        dismissedPairKeys: Set<String> = [],
        limit: Int = 80
    ) -> [BagMLDuplicatePair] {
        guard candidates.count >= 2, limit > 0 else { return [] }
        let sorted = candidates.sorted { $0.capturedAt < $1.capturedAt }
        var pairs: [BagMLDuplicatePair] = []

        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            guard let recA = records[a.id], !recA.featureVector.isEmpty else { continue }
            let aColor = normalizedTag(a.bagColor)
            let aBrand = normalizedTag(a.bikeBrand)
            let aOrigin = normalizedTag(a.bagOrigin)

            for j in (i + 1)..<sorted.count {
                let b = sorted[j]
                guard let recB = records[b.id], !recB.featureVector.isEmpty else { continue }

                if !dismissedPairKeys.isEmpty {
                    let keyParts = [a.id.uuidString, b.id.uuidString].sorted()
                    let pairKey = "\(keyParts[0])|\(keyParts[1])"
                    if dismissedPairKeys.contains(pairKey) { continue }
                }

                let timeDelta = abs(b.capturedAt.timeIntervalSince(a.capturedAt))
                let distMeters: Double?
                if let latA = a.latitude, let lonA = a.longitude,
                   let latB = b.latitude, let lonB = b.longitude {
                    distMeters = haversineMeters(lat1: latA, lon1: lonA, lat2: latB, lon2: lonB)
                } else {
                    distMeters = nil
                }

                let isBurstWindow =
                    timeDelta <= burstTimeDeltaSeconds &&
                    (distMeters ?? 0) <= burstMaxDistanceMeters

                let baseSim = duplicateVisualScore(recA, recB)
                let minBaseSim = isBurstWindow ? (timeDelta <= 5.0 ? 0.35 : 0.50) : 0.68
                guard baseSim >= minBaseSim else { continue }

                let bColor = normalizedTag(b.bagColor)
                let bBrand = normalizedTag(b.bikeBrand)
                let bOrigin = normalizedTag(b.bagOrigin)

                let brandConflict = aBrand != nil && bBrand != nil && aBrand != bBrand
                let colorConflict = aColor != nil && bColor != nil && aColor != bColor
                if (brandConflict || colorConflict) && baseSim < 0.96 && !isBurstWindow {
                    continue
                }

                var tagMatches = 0
                if let aColor, let bColor, aColor == bColor { tagMatches += 1 }
                if let aBrand, let bBrand, aBrand == bBrand { tagMatches += 1 }
                if let aOrigin, let bOrigin, aOrigin == bOrigin { tagMatches += 1 }

                let tagBoost = min(Double(tagMatches) * 0.025, 0.05)
                let effectiveSim = min(max(baseSim + tagBoost, 0.0), 1.0)

                // Every pair needs closeness in time and place. Look alone never
                // qualifies: the common blue Albert Heijn bags on black VanMoofs
                // score 0.9+ against each other across months and neighborhoods,
                // and grouping then chained 58 sightings into one "duplicate".
                let qualifies: Bool
                if isBurstWindow {
                    // Shots seconds apart are one bike from two angles; GPS drift
                    // between them often exceeds the distance tiers below.
                    qualifies = true
                } else if let dist = distMeters {
                    if dist <= 15.0 && timeDelta <= 600.0 && effectiveSim >= 0.70 {
                        qualifies = true
                    } else if dist <= 25.0 && timeDelta <= 3_600.0 && effectiveSim >= 0.74 {
                        qualifies = true
                    } else {
                        qualifies = dist <= 40.0 && timeDelta <= 14.0 * 86_400.0 && effectiveSim >= 0.80
                    }
                } else {
                    qualifies = timeDelta <= 1800.0 && effectiveSim >= 0.84
                }

                if qualifies {
                    pairs.append(
                        BagMLDuplicatePair(
                            firstID: a.id,
                            secondID: b.id,
                            similarity: effectiveSim,
                            distanceMeters: distMeters,
                            timeDeltaSeconds: timeDelta
                        )
                    )
                }
            }
        }

        let sortedPairs = pairs.sorted { lhs, rhs in
            lhs.similarity == rhs.similarity ? lhs.id < rhs.id : lhs.similarity > rhs.similarity
        }
        return Array(sortedPairs.prefix(limit))
    }

    /// Groups overlapping duplicate pairs into connected clusters sorted deterministically.
    public static func groupDuplicatePairs(
        pairs: [BagMLDuplicatePair],
        capturedAtByID: [UUID: Date] = [:],
        limit: Int = 80
    ) -> [BagMLDuplicateGroup] {
        guard !pairs.isEmpty, limit > 0 else { return [] }

        var parent: [UUID: UUID] = [:]
        func find(_ x: UUID) -> UUID {
            var cur = x
            while let next = parent[cur], next != cur {
                cur = next
            }
            var walk = x
            while let next = parent[walk], next != cur {
                parent[walk] = cur
                walk = next
            }
            return cur
        }
        func union(_ a: UUID, _ b: UUID) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb {
                if ra.uuidString < rb.uuidString {
                    parent[rb] = ra
                } else {
                    parent[ra] = rb
                }
            }
        }

        for pair in pairs {
            if parent[pair.firstID] == nil { parent[pair.firstID] = pair.firstID }
            if parent[pair.secondID] == nil { parent[pair.secondID] = pair.secondID }
            union(pair.firstID, pair.secondID)
        }

        var membersByRoot: [UUID: Set<UUID>] = [:]
        var pairsByRoot: [UUID: [BagMLDuplicatePair]] = [:]
        for pair in pairs {
            let root = find(pair.firstID)
            membersByRoot[root, default: []].insert(pair.firstID)
            membersByRoot[root, default: []].insert(pair.secondID)
            pairsByRoot[root, default: []].append(pair)
        }

        var groups: [BagMLDuplicateGroup] = []
        groups.reserveCapacity(membersByRoot.count)

        for (root, memberSet) in membersByRoot where memberSet.count >= 2 {
            let sortedMembers = memberSet.sorted { lhs, rhs in
                let lhsDate = capturedAtByID[lhs] ?? .distantFuture
                let rhsDate = capturedAtByID[rhs] ?? .distantFuture
                if lhsDate != rhsDate {
                    return lhsDate < rhsDate
                }
                return lhs.uuidString < rhs.uuidString
            }
            let componentPairs = (pairsByRoot[root] ?? []).sorted { lhs, rhs in
                lhs.similarity == rhs.similarity ? lhs.id < rhs.id : lhs.similarity > rhs.similarity
            }
            var maxSim = 0.0
            var minDist: Double?
            var maxTime = 0.0
            for pair in componentPairs {
                if pair.similarity > maxSim { maxSim = pair.similarity }
                if pair.timeDeltaSeconds > maxTime { maxTime = pair.timeDeltaSeconds }
                if let dist = pair.distanceMeters {
                    if let currentMin = minDist {
                        if dist < currentMin { minDist = dist }
                    } else {
                        minDist = dist
                    }
                }
            }
            groups.append(
                BagMLDuplicateGroup(
                    memberIDs: sortedMembers,
                    pairs: componentPairs,
                    maxSimilarity: maxSim,
                    minDistanceMeters: minDist,
                    maxTimeDeltaSeconds: maxTime
                )
            )
        }

        let sortedGroups = groups.sorted { lhs, rhs in
            if lhs.maxSimilarity != rhs.maxSimilarity {
                return lhs.maxSimilarity > rhs.maxSimilarity
            }
            return lhs.id < rhs.id
        }
        return Array(sortedGroups.prefix(limit))
    }

    private static func principalAxis(
        matrix: [[Double]],
        dim: Int,
        orthogonalTo prevAxis: [Double]?
    ) -> [Double] {
        var seed = [Double](repeating: 0.0, count: dim)
        for d in 0..<dim {
            seed[d] = 1.0 / sqrt(Double(dim)) + Double(d % 7) * 0.01
        }
        if let prevAxis {
            let proj = dot(seed, prevAxis)
            for d in 0..<dim { seed[d] -= proj * prevAxis[d] }
        }
        var v = normalizeVector(seed, fallbackIndex: prevAxis == nil ? 0 : min(1, dim - 1))

        for _ in 0..<24 {
            var next = [Double](repeating: 0.0, count: dim)
            for row in matrix {
                let s = dot(row, v)
                if abs(s) < 1e-12 { continue }
                for d in 0..<dim {
                    next[d] += row[d] * s
                }
            }
            if let prevAxis {
                let proj = dot(next, prevAxis)
                for d in 0..<dim {
                    next[d] -= proj * prevAxis[d]
                }
            }
            v = normalizeVector(next, fallbackIndex: prevAxis == nil ? 0 : min(1, dim - 1))
        }

        var maxIdx = 0
        var maxAbs = -1.0
        for d in 0..<dim {
            let a = abs(v[d])
            if a > maxAbs {
                maxAbs = a
                maxIdx = d
            }
        }
        if v[maxIdx] < 0 {
            for d in 0..<dim { v[d] = -v[d] }
        }
        return v
    }

    private static func normalizeVector(_ vec: [Double], fallbackIndex: Int) -> [Double] {
        var sumSq = 0.0
        for val in vec { sumSq += val * val }
        guard sumSq > 1e-12 else {
            var basis = [Double](repeating: 0.0, count: vec.count)
            if !basis.isEmpty {
                basis[min(max(fallbackIndex, 0), basis.count - 1)] = 1.0
            }
            return basis
        }
        let inv = 1.0 / sqrt(sumSq)
        return vec.map { $0 * inv }
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        let count = min(a.count, b.count)
        guard count > 0 else { return 0.0 }
        #if canImport(Accelerate)
        var total: Double = 0.0
        a.withUnsafeBufferPointer { bufA in
            b.withUnsafeBufferPointer { bufB in
                guard let ptrA = bufA.baseAddress, let ptrB = bufB.baseAddress else { return }
                vDSP_dotprD(ptrA, 1, ptrB, 1, &total, vDSP_Length(count))
            }
        }
        return total
        #else
        var total = 0.0
        for i in 0..<count {
            total += a[i] * b[i]
        }
        return total
        #endif
    }

    private static func normalizeUnitRange(_ values: [Double]) -> [Double] {
        guard let minVal = values.min(), let maxVal = values.max() else { return [] }
        let span = maxVal - minVal
        guard span > 1e-9 else {
            return values.map { _ in 0.5 }
        }
        return values.map { 0.06 + (($0 - minVal) / span) * 0.88 }
    }

    private static func hsvToHex(hue: Double, saturation: Double, value: Double) -> String {
        let h = ((hue.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0) * 6.0
        let i = Int(floor(h))
        let f = h - Double(i)
        let p = value * (1.0 - saturation)
        let q = value * (1.0 - saturation * f)
        let t = value * (1.0 - saturation * (1.0 - f))

        let (r, g, b): (Double, Double, Double)
        switch i % 6 {
        case 0: (r, g, b) = (value, t, p)
        case 1: (r, g, b) = (q, value, p)
        case 2: (r, g, b) = (p, value, t)
        case 3: (r, g, b) = (p, q, value)
        case 4: (r, g, b) = (t, p, value)
        default: (r, g, b) = (value, p, q)
        }
        return String(
            format: "#%02x%02x%02x",
            min(max(Int((r * 255.0).rounded()), 0), 255),
            min(max(Int((g * 255.0).rounded()), 0), 255),
            min(max(Int((b * 255.0).rounded()), 0), 255)
        )
    }

    private static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let a = sin(dLat * 0.5) * sin(dLat * 0.5) + cos(rLat1) * cos(rLat2) * sin(dLon * 0.5) * sin(dLon * 0.5)
        let c = 2.0 * atan2(sqrt(a), sqrt(max(1.0 - a, 0.0)))
        return earthRadius * c
    }
}
