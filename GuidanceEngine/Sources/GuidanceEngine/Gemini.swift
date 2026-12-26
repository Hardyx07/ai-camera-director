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
        guard let failure = try? JSONDecoder().decode(Failure.self, from: reply) else { return nil }
        return Problem(code: failure.error.code, message: failure.error.message)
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
        }

        let error: Detail
    }
}
