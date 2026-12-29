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
        /// Seconds to wait for one model before asking the next one as well.
        public let patience: Double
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

        /// The app's own code for an answer without a single usable shot.
        public static let noIdeas = "no_ideas"

        public enum Cause: Sendable { case key, limit, busy, model, answer, other }

        public var cause: Cause {
            switch code {
            case "authentication", "unauthenticated", "permission_denied": .key
            case "quota_exceeded", "rate_limit_exceeded", "too_many_requests", "resource_exhausted": .limit
            case "service_unavailable", "unavailable", "api_error", "internal", "deadline_exceeded": .busy
            case "not_found", "model_not_found": .model
            case "incomplete", "failed", Self.noIdeas: .answer
            // A made-up key comes back as a general "invalid argument".
            default: message.contains("API key") ? .key : code.hasPrefix("http_5") ? .busy : .other
            }
        }

        /// True when a different model may still answer.
        public var isWorthAnotherModel: Bool { [.limit, .busy, .model, .answer].contains(cause) }
    }

    public static let address = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    public static func headers(key: String) -> [String: String] {
        ["x-goog-api-key": key, "Content-Type": "application/json", "Api-Revision": "2026-05-20"]
    }

    /// - Parameter kind: the part of the prompt about this kind of photo.
    public static func prompt(
        template: String, kind: String, request: ShotRequest, pitch: Double, poses: [Pose]
    ) throws -> String {
        let list = poses.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
        let wishes = request.wishes.suffix(5).enumerated().map { number, wish in
            let words = wish.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return "\n\(number + 1). \(words.prefix(300))"
        }.joined()
        let shown = String(decoding: try JSONEncoder().encode(request.shown), as: UTF8.self)
        return template
            .replacingOccurrences(of: "{{kind}}", with: kind.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "{{pitch}}", with: String(Int(pitch.rounded())))
            .replacingOccurrences(of: "{{poses}}", with: list.isEmpty ? "none" : list)
            .replacingOccurrences(of: "{{shown}}", with: request.shown.isEmpty ? "none" : shown)
            // Last, so that nothing the holder types is taken for a placeholder.
            .replacingOccurrences(of: "{{wishes}}", with: wishes.isEmpty ? "nothing, so the choice is yours" : wishes)
    }

    /// Asks the first model, and the next one too whenever an answer is slow or no use.
    /// The first good answer wins and the rest are cancelled.
    public static func firstAnswer<Answer: Sendable>(
        from models: [Model], patience: Duration,
        ask: @escaping @Sendable (Model) async throws -> Answer
    ) async throws -> Answer {
        try await withThrowingTaskGroup(of: Event<Answer>.self) { group in
            defer { group.cancelAll() }
            var waiting = models
            var running = 0
            var failure: any Error = Problem(code: "model_not_found", message: "No model is set up")
            var asksNext = true

            while true {
                if asksNext, !waiting.isEmpty {
                    let model = waiting.removeFirst(), left = waiting.count
                    running += 1
                    group.addTask {
                        do { return .answer(try await ask(model)) } catch { return .failure(error) }
                    }
                    group.addTask {
                        try? await Task.sleep(for: patience)
                        return .slow(left: left)
                    }
                }
                asksNext = false
                guard running > 0, let event = try await group.next() else { throw failure }

                switch event {
                case .answer(let answer):
                    return answer
                case .failure(let error):
                    running -= 1
                    failure = error
                    if (error as? Problem)?.isWorthAnotherModel == true {
                        asksNext = true
                    } else {
                        // Such as a refused key or no internet. Other models would fail as well.
                        waiting = []
                    }
                case .slow(let left):
                    // Old news when another model was asked since.
                    asksNext = left == waiting.count
                }
            }
        }
    }

    private enum Event<Answer: Sendable>: Sendable {
        case answer(Answer), failure(any Error), slow(left: Int)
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
