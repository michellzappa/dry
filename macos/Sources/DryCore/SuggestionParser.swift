import Foundation

/// Supported vision API providers for optional on-demand AI suggestions.
public enum AIProviderKind: String, Codable, CaseIterable, Sendable {
    case anthropic
    case openai
    case gemini

    public var displayLabel: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        case .gemini: return "Gemini"
        }
    }

    public var defaultModel: String {
        switch self {
        case .anthropic: return "claude-sonnet-4-20250514"
        case .openai: return "gpt-4o"
        case .gemini: return "gemini-2.5-flash"
        }
    }
}

/// Builds a concise structured prompt using canonical option IDs from taxonomy.json.
public enum SuggestionPromptBuilder {
    public static func buildPrompt(taxonomy: TaxonomyCatalog) -> String {
        let bikeBrands = taxonomy.bikeBrand.map(\.id).joined(separator: ", ")
        let bagOrigins = taxonomy.bagOrigin.map(\.id).joined(separator: ", ")
        let bagTypes = taxonomy.bagType.map(\.id).joined(separator: ", ")
        let bagColors = taxonomy.bagColor.map(\.id).joined(separator: ", ")
        let integrities = taxonomy.integrity.map(\.id).joined(separator: ", ")

        return """
        Analyze this photograph of an Amsterdam electric bike (such as a VanMoof, Cowboy, Tenways, or Veloretti) with a plastic bag or cover over its saddle.
        Return ONLY one JSON object with no surrounding markdown or commentary:
        {
          "crop": { "x": 0.0, "y": 0.0, "width": 1.0, "height": 1.0 },
          "bikeBrand": "<id or null>",
          "bagOrigin": "<id or null>",
          "bagType": "<id or null>",
          "bagColor": "<id or null>",
          "integrity": "<id or null>",
          "confidenceByField": { "crop": 0.85, "bikeBrand": 0.6, "bagOrigin": 0.9, "bagType": 0.9, "bagColor": 0.9, "integrity": 0.85 }
        }
        Use top-left normalized coordinates (0.0 to 1.0) framing the saddle and bag cleanly in 4:5 portrait proportion.
        Canonical IDs:
        - bikeBrand: [\(bikeBrands)]
        - bagOrigin: [\(bagOrigins)]
        - bagType: [\(bagTypes)]
        - bagColor: [\(bagColors)]
        - integrity: [\(integrities)]
        If uncertain about a field, return null rather than guessing.
        """
    }
}

/// Errors thrown while decoding an AI JSON response into a TriageSuggestion.
public enum SuggestionParserError: Error, LocalizedError {
    case noJSONObjectFound
    case invalidJSONEncoding

    public var errorDescription: String? {
        switch self {
        case .noJSONObjectFound:
            return "Model response did not contain a JSON object."
        case .invalidJSONEncoding:
            return "Model response could not be encoded as UTF-8."
        }
    }
}

/// Parses and normalizes raw vision-model JSON output into TriageSuggestion.
public enum SuggestionParser {
    private struct RawCrop: Decodable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    private struct RawPayload: Decodable {
        let crop: RawCrop?
        let bikeBrand: String?
        let bagOrigin: String?
        let bagType: String?
        let bagColor: String?
        let integrity: String?
        let confidenceByField: [String: Double]?
    }

    public static func parse(
        rawText: String,
        modelId: String,
        generatedAt: Date = Date()
    ) throws -> TriageSuggestion {
        let cleaned = extractJSONObject(from: rawText)
        guard let jsonString = cleaned else {
            throw SuggestionParserError.noJSONObjectFound
        }
        guard let data = jsonString.data(using: .utf8) else {
            throw SuggestionParserError.invalidJSONEncoding
        }

        let payload = try JSONDecoder().decode(RawPayload.self, from: data)
        let clampedCrop = payload.crop.map {
            NormalizedRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).clamped()
        }

        let integrity = payload.integrity.flatMap { raw in
            BagIntegrity(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }

        var clampedConfidences: [String: Double] = [:]
        for (key, value) in payload.confidenceByField ?? [:] {
            clampedConfidences[key] = min(max(value, 0.0), 1.0)
        }

        return TriageSuggestion(
            crop: clampedCrop,
            bikeBrand: normalizeOptional(payload.bikeBrand),
            bagOrigin: normalizeOptional(payload.bagOrigin),
            bagType: normalizeOptional(payload.bagType),
            bagColor: normalizeOptional(payload.bagColor),
            integrity: integrity,
            confidenceByField: clampedConfidences,
            modelId: modelId,
            generatedAt: generatedAt
        )
    }

    private static func normalizeOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.lowercased() != "null" else {
            return nil
        }
        return trimmed
    }

    private static func extractJSONObject(from text: String) -> String? {
        var working = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if working.hasPrefix("```") {
            let lines = working.components(separatedBy: .newlines)
            let stripped = lines.filter { line in
                !line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
            }
            working = stripped.joined(separator: "\n")
        }

        guard let start = working.firstIndex(of: "{"),
              let end = working.lastIndex(of: "}") else {
            return nil
        }
        guard start <= end else { return nil }
        return String(working[start...end])
    }
}
