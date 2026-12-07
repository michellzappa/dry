import CoreGraphics
import DryCore
import Foundation

/// Errors raised during optional on-demand AI vision suggestions.
public enum VisionSuggestionError: Error, LocalizedError {
    case missingAPIKey(AIProviderKind)
    case missingHeroImage
    case httpError(Int, String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "No \(provider.displayLabel) API key is saved in Keychain. Open Settings to add one."
        case .missingHeroImage:
            return "Could not load Hero image pixels for suggestion."
        case .httpError(let code, let body):
            return "AI API error (HTTP \(code)): \(body)"
        case .emptyResponse:
            return "AI provider returned an empty response."
        }
    }
}

/// Sends an EXIF/GPS-stripped sRGB preview JPEG to the selected vision API on demand.
public final class VisionSuggestionService: Sendable {
    public init() {}

    public func suggest(
        sourceImage: CGImage,
        taxonomy: TaxonomyCatalog,
        provider: AIProviderKind,
        modelId: String,
        apiKey: String
    ) async throws -> TriageSuggestion {
        let jpegData = try CropRenderer.makeAIPreviewJPEG(sourceImage: sourceImage, maxLongEdgePx: 1024)
        let base64Image = jpegData.base64EncodedString()
        let prompt = SuggestionPromptBuilder.buildPrompt(taxonomy: taxonomy)

        let rawText: String
        switch provider {
        case .anthropic:
            rawText = try await callAnthropic(
                apiKey: apiKey,
                modelId: modelId,
                prompt: prompt,
                base64JPEG: base64Image
            )
        case .openai:
            rawText = try await callOpenAI(
                apiKey: apiKey,
                modelId: modelId,
                prompt: prompt,
                base64JPEG: base64Image
            )
        case .gemini:
            rawText = try await callGemini(
                apiKey: apiKey,
                modelId: modelId,
                prompt: prompt,
                base64JPEG: base64Image
            )
        }

        return try SuggestionParser.parse(rawText: rawText, modelId: modelId)
    }

    private func callAnthropic(
        apiKey: String,
        modelId: String,
        prompt: String,
        base64JPEG: String
    ) async throws -> String {
        let url = URL(string: "https://api.anthropic.com/v1/messages")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let body: [String: Any] = [
            "model": modelId,
            "max_tokens": 512,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": "image/jpeg",
                                "data": base64JPEG
                            ]
                        ],
                        [
                            "type": "text",
                            "text": prompt
                        ]
                    ]
                ]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await perform(request: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = root["content"] as? [[String: Any]],
              let text = content.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String else {
            throw VisionSuggestionError.emptyResponse
        }
        return text
    }

    private func callOpenAI(
        apiKey: String,
        modelId: String,
        prompt: String,
        base64JPEG: String
    ) async throws -> String {
        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": modelId,
            "response_format": ["type": "json_object"],
            "max_tokens": 512,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": prompt
                        ],
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": "data:image/jpeg;base64,\(base64JPEG)"
                            ]
                        ]
                    ]
                ]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await perform(request: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else {
            throw VisionSuggestionError.emptyResponse
        }
        return text
    }

    private func callGemini(
        apiKey: String,
        modelId: String,
        prompt: String,
        base64JPEG: String
    ) async throws -> String {
        let encodedModel = modelId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? modelId
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64JPEG
                            ]
                        ],
                        [
                            "text": prompt
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "responseMimeType": "application/json"
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await perform(request: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first(where: { $0["text"] != nil })?["text"] as? String else {
            throw VisionSuggestionError.emptyResponse
        }
        return text
    }

    private func perform(request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw VisionSuggestionError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let preview = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw VisionSuggestionError.httpError(http.statusCode, preview)
        }
        return data
    }
}
