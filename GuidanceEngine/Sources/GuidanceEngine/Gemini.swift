import Foundation

/// The words and wire format of a scan request. Sending it is the app's job.
/// Format: https://aistudio.google.com/docs/interactions
public enum Gemini {
    public struct Model: Codable, Equatable, Sendable {
        public let name: String
        /// How the app describes it.
        public let label: String
        public let thinking: String
    }

    public struct Settings: Codable, Equatable, Sendable {
        /// The first is used unless the holder chose another.
        public let models: [Model]
        /// Seconds for a whole scan, however many models it tries.
        public let timeout: Double

        /// The models to try, best choice first. Each has its own free limit.
        public func models(startingWith name: String?) -> [Model] {
            models.filter { $0.name == name } + models.filter { $0.name != name }
        }
    }

    public struct Problem: Error, Equatable {
        /// Google's name for the problem, such as `quota_exceeded`.
        public let code: String
        public let message: String

        public init(code: String, message: String) {
            self.code = code
            self.message = message
        }

        public enum Cause: Sendable { case key, limit, busy, model, other }

        public var cause: Cause {
            switch code {
            case "authentication", "unauthenticated", "permission_denied": .key
            case "quota_exceeded", "rate_limit_exceeded", "too_many_requests", "resource_exhausted": .limit
            case "service_unavailable", "unavailable", "api_error", "internal", "deadline_exceeded": .busy
            case "not_found", "model_not_found": .model
            // A made-up key comes back as a general "invalid argument".
            default: message.contains("API key") ? .key : .other
            }
        }

        /// True when a different model may still answer.
        public var isWorthAnotherModel: Bool { [.limit, .busy, .model].contains(cause) }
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

    /// Written by hand, because the model fills fields in the order the schema lists them
    /// and `JSONSerialization` would shuffle it.
    public static func requestBody(model: Model, prompt: String, schema: Data, jpeg: Data) throws -> Data {
        func quoted(_ text: String) throws -> String {
            String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
        }
        // `store`: Google keeps every request unless told not to.
        return Data("""
        {"model": \(try quoted(model.name)),
         "input": [{"type": "text", "text": \(try quoted(prompt))},
                   {"type": "image", "mime_type": "image/jpeg", "data": "\(jpeg.base64EncodedString())"}],
         "generation_config": {"thinking_level": \(try quoted(model.thinking))},
         "response_format": {"type": "text", "mime_type": "application/json",
                             "schema": \(String(decoding: schema, as: UTF8.self))},
         "store": false}
        """.utf8)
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
