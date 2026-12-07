import Foundation

/// Cached Vision embedding, center-saddle HSV histogram, and OCR tokens for one Specimen.
public struct BagMLFeatureRecord: Codable, Equatable, Sendable {
    public let specimenID: UUID
    public let imageFingerprint: String
    public let featureVector: [Float]
    public let colorHistogram: [Float]
    public let ocrTokens: [String]
    public let extractedAt: Date

    public init(
        specimenID: UUID,
        imageFingerprint: String,
        featureVector: [Float],
        colorHistogram: [Float],
        ocrTokens: [String],
        extractedAt: Date = Date()
    ) {
        self.specimenID = specimenID
        self.imageFingerprint = imageFingerprint
        self.featureVector = featureVector
        self.colorHistogram = colorHistogram
        self.ocrTokens = ocrTokens
        self.extractedAt = extractedAt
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

        var visualScoresByClass: [String: Double] = [:]
        var maxVisualSim: Double = 0.0
        var distinctVisualClassCount = 0
        if !filteredTraining.isEmpty && !target.featureVector.isEmpty {
            // 1. Pairwise visual similarity (Vision embedding + center-saddle HSV color histogram).
            let scoredNeighbors: [(label: String, sim: Double)] = filteredTraining.map { item in
                let sim = visualSimilarity(target, item.record)
                return (item.label, sim)
            }
            .sorted { $0.sim > $1.sim }
            maxVisualSim = scoredNeighbors.first?.sim ?? 0.0

            let kNeighbors = Array(scoredNeighbors.prefix(max(topK, 1)))
            var knnExpByClass: [String: Double] = [:]
            var knnTotalExp: Double = 0.0
            for neighbor in kNeighbors {
                let w = exp(neighbor.sim / temperature)
                knnExpByClass[neighbor.label, default: 0.0] += w
                knnTotalExp += w
            }

            // 2. Per-class centroid similarity so minority brands remain competitive.
            var classFeatureSums: [String: [Float]] = [:]
            var classColorSums: [String: [Float]] = [:]
            for item in filteredTraining {
                let normFeat = l2Normalize(item.record.featureVector)
                accumulate(&classFeatureSums, key: item.label, adding: normFeat)
                if !item.record.colorHistogram.isEmpty {
                    let normColor = l2Normalize(item.record.colorHistogram)
                    accumulate(&classColorSums, key: item.label, adding: normColor)
                }
            }
            distinctVisualClassCount = classFeatureSums.count

            var protoExpByClass: [String: Double] = [:]
            var protoTotalExp: Double = 0.0
            for (label, sumFeat) in classFeatureSums {
                let protoFeat = l2Normalize(sumFeat)
                let featSim = cosineSimilarity(target.featureVector, protoFeat)
                let sim: Double
                if !target.colorHistogram.isEmpty,
                   let sumColor = classColorSums[label],
                   sumColor.count == target.colorHistogram.count {
                    let protoColor = l2Normalize(sumColor)
                    let colorSim = cosineSimilarity(target.colorHistogram, protoColor)
                    sim = 0.78 * featSim + 0.22 * colorSim
                } else {
                    sim = featSim
                }
                let w = exp(sim / temperature)
                protoExpByClass[label] = w
                protoTotalExp += w
            }

            let allVisualLabels = Set(knnExpByClass.keys).union(protoExpByClass.keys)
            for label in allVisualLabels {
                let knnProb = knnTotalExp > 0 ? (knnExpByClass[label] ?? 0.0) / knnTotalExp : 0.0
                let protoProb = protoTotalExp > 0 ? (protoExpByClass[label] ?? 0.0) / protoTotalExp : 0.0
                visualScoresByClass[label] = visualWeightKNN * knnProb + visualWeightPrototype * protoProb
            }
        }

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

        let candidates: [BagMLCandidate] = fusedRawScores
            .map { label, score -> BagMLCandidate in
                let conf = min(max((score / totalFused) * singleClassVisualScale, 0.0), 1.0)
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
                return BagMLCandidate(label: label, confidence: conf, source: source)
            }
            .sorted { lhs, rhs in
                lhs.confidence == rhs.confidence ? lhs.label < rhs.label : lhs.confidence > rhs.confidence
            }
            .prefix(3)
            .map { $0 }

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

    private static func visualSimilarity(_ a: BagMLFeatureRecord, _ b: BagMLFeatureRecord) -> Double {
        let featSim = cosineSimilarity(a.featureVector, b.featureVector)
        if !a.colorHistogram.isEmpty, a.colorHistogram.count == b.colorHistogram.count {
            let colorSim = cosineSimilarity(a.colorHistogram, b.colorHistogram)
            return 0.78 * featSim + 0.22 * colorSim
        }
        return featSim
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
}
