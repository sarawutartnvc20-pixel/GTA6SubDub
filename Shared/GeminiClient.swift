import Foundation

public enum GeminiError: Error, LocalizedError {
    case missingAPIKey
    case invalidURL
    case httpError(Int, String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "ยังไม่ได้ตั้งค่า Gemini API Key"
        case .invalidURL:
            return "URL ของ Gemini API ไม่ถูกต้อง"
        case .httpError(let code, let message):
            return "Gemini API error (\(code)): \(message)"
        case .emptyResponse:
            return "Gemini API ไม่ได้ส่งคำแปลกลับมา"
        }
    }
}

public final class GeminiClient: @unchecked Sendable {
    public static let shared = GeminiClient()

    private let session: URLSession
    private let systemPrompt = """
    แปลซับไตเติลเกม GTA 6 นี้เป็นภาษาไทยแนวภาษาพูด สตรีท และคำแสลงที่เป็นธรรมชาติ ให้กระชับเข้ากับบริบทตัวละคร ตอบกลับมาเฉพาะคำแปลภาษาไทยเท่านั้น ห้ามอธิบายเพิ่มเติม
    """

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)
    }

    public func translateSubtitle(
        _ englishText: String,
        apiKey: String,
        model: String = "gemini-2.5-flash"
    ) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }

        let safeModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-2.5-flash"
            : model.trimmingCharacters(in: .whitespacesAndNewlines)

        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(safeModel):generateContent?key=\(trimmedKey)"
        guard let url = URL(string: urlString) else {
            throw GeminiError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [
                    ["text": systemPrompt]
                ]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        ["text": englishText]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.4,
                "maxOutputTokens": 120
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.emptyResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw GeminiError.httpError(httpResponse.statusCode, body)
        }

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let candidates = json["candidates"] as? [[String: Any]],
            let first = candidates.first,
            let content = first["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]]
        else {
            throw GeminiError.emptyResponse
        }

        let translated = parts
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !translated.isEmpty else {
            throw GeminiError.emptyResponse
        }

        return translated
    }
}
