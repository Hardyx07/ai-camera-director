import Foundation

/// The words and wire format of a scan request. Sending it is the app's job.
/// Format: https://aistudio.google.com/docs/interactions
public enum Gemini {
    public struct Settings: Codable, Equatable, Sendable {
        public let model: String
        /// Seconds.
        public let timeout: Double
    }

    public struct Problem: Error, Equatable {
        /// Google's name for the problem, such as `quota_exceeded`.
        public let code: String
        public let message: String

        public init(code: String, message: String) {
            self.code = code
            self.message = message
        }

        public enum Cause: Sendable { case key, limit, busy, other }

        public var cause: Cause {
            switch code {
            case "authentication", "unauthenticated", "permission_denied": .key
            case "quota_exceeded", "rate_limit_exceeded", "too_many_requests", "resource_exhausted": .limit
            case "service_unavailable", "unavailable", "api_error", "internal", "deadline_exceeded": .busy
            // A made-up key comes back as a general "invalid argument".
            default: message.contains("API key") ? .key : .other
            }
        }
    }

    public static let address = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    public static func headers(key: String) -> [String: String] {
        ["x-goog-api-key": key, "Content-Type": "application/json", "Api-Revision": "2026-05-20"]
    }

    public static func prompt(template: String, pitch: Double, poses: [Pose]) -> String {
        let list = poses.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
        return template
            .replacingOccurrences(of: "{{pitch}}", with: String(Int(pitch.rounded())))
            .replacingOccurrences(of: "{{poses}}", with: list.isEmpty ? "none" : list)
    }

    public static func requestBody(settings: Settings, prompt: String, schema: Data, jpeg: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "model": settings.model,
            "input": [
                ["type": "text", "text": prompt],
                ["type": "image", "mime_type": "image/jpeg", "data": jpeg.base64EncodedString()],
            ],
            "generation_config": ["thinking_level": "minimal"],
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": try JSONSerialization.jsonObject(with: schema),
            ],
            // Google keeps every request unless told not to.
            "store": false,
        ] as [String: Any])
    }

    /// The model's own JSON, taken out of the reply around it.
    public static func answer(in reply: Data) throws -> Data {
        let interaction = try JSONDecoder().decode(Interaction.self, from: reply)
        guard interaction.status == "completed" else {
            throw Problem(code: interaction.status, message: "The answer was not finished")
        }
        let text = interaction.steps
            .filter { $0.type == "model_output" }
            .flatMap { $0.content ?? [] }
            .compactMap(\.text)
            .joined()
        return Data(text.utf8)
    }

    public static func problem(in reply: Data) -> Problem? {
        let decoder = JSONDecoder()
        // Problems with the key come from a different part of Google, which sends a list.
        let failure = (try? decoder.decode(Failure.self, from: reply))
            ?? (try? decoder.decode([Failure].self, from: reply))?.first
        return failure.map { Problem(code: $0.error.code, message: $0.error.message) }
    }

    private struct Interaction: Decodable {
        struct Step: Decodable {
            struct Content: Decodable { let text: String? }
            let type: String
            let content: [Content]?
        }

        let status: String
        let steps: [Step]
    }

    private struct Failure: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String

            private enum CodingKeys: CodingKey { case code, status, message }

            /// The name is in `code`, or in `status` when `code` is a number.
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                message = try values.decode(String.self, forKey: .message)
                code = try values.decodeIfPresent(String.self, forKey: .status)?.lowercased()
                    ?? values.decode(String.self, forKey: .code)
            }
        }

        let error: Detail
    }
}
