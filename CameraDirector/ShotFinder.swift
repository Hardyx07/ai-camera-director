import GuidanceEngine
import Observation
import UIKit

/// The wide picture shot plans are chosen from. Kept in memory only.
struct Scan {
    let picture: CGImage
    let view: ScanView
    let zoom: Double
}

struct Card: Identifiable {
    let id = UUID()
    let shot: ShotPlan
    let pose: Pose?
    /// The part of the scan that becomes the photo.
    let picture: UIImage
    /// Built-in shots know nothing about the scene, so there is nothing to aim at.
    let isBuiltIn: Bool
}

/// One scan and the conversation about it.
struct CardSet: Identifiable {
    /// Stays the same while the cards change, so their screen stays open.
    let id = UUID()
    let scan: Scan
    var request: ShotRequest
    var cards: [Card] = []
    /// What Gemini said, and which model it was.
    var reply = ""
    var source = ""
    /// Why the last request brought no ideas.
    var problem: ScanProblem?
}

enum ScanProblem {
    case noKey, keyRefused, limit, offline, slow, busy, noIdeas, other

    init(_ error: Error) {
        self = switch error {
        case is MissingKey: .noKey
        case let problem as Gemini.Problem:
            switch problem.cause {
            case .key: .keyRefused
            case .limit: .limit
            case .busy: .busy
            case .answer: .noIdeas
            case .model, .other: .other
            }
        case let error as URLError:
            switch error.code {
            case .timedOut: .slow
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed: .offline
            default: .other
            }
        default: .other
        }
    }

    var message: String {
        switch self {
        case .noKey: "Add a free Gemini key to get ideas for each scene."
        case .keyRefused: "Google refused the Gemini key."
        case .limit: "The free Gemini limit is used up for now."
        case .offline: "No internet."
        case .slow: "Gemini took too long."
        case .busy: "Gemini is busy."
        case .noIdeas: "Gemini had no usable ideas."
        case .other: "Gemini had a problem. The log has the details."
        }
    }

    var isAboutKey: Bool { self == .noKey || self == .keyRefused }
}

private struct MissingKey: Error {}

/// Where the holder's choice of model is kept.
let geminiModelKey = "gemini-model"

/// Turns a scan into cards. Falls back to built-in shots when Gemini has no ideas.
@MainActor
@Observable
final class ShotFinder {
    /// True while a second model is asked as well.
    private(set) var isSlow = false
    /// Exactly what Google received last time.
    private(set) var lastUpload: Data?

    private let poses: PoseStore
    private let builtInShots: [PhotoKind: [ShotPlan]]
    private let settings = SharedFiles.load(Gemini.Settings.self, "gemini")
    private let schema = SharedFiles.data("shot.schema.json")
    private let template = String(decoding: SharedFiles.data("prompt.md"), as: UTF8.self)
    private let log = AppLog.shared

    init(poses: PoseStore, builtInShots: [PhotoKind: [ShotPlan]]) {
        self.poses = poses
        self.builtInShots = builtInShots
    }

    /// Fills in the cards for the set's request. When that fails, the cards already there stay.
    func answer(_ set: CardSet) async -> CardSet {
        var set = set
        do {
            let answer = try await askGemini(set.request, about: set.scan)
            set.cards = answer.ideas.shots.map { card($0, in: set, isBuiltIn: false) }
            set.reply = answer.ideas.reply
            set.source = answer.source
            set.problem = nil
        } catch {
            let problem = ScanProblem(error)
            set.problem = problem
            if problem != .noKey, !Task.isCancelled { log.add("Scan failed: \(error)") }
            if set.cards.isEmpty { set.cards = builtInCards(for: set) }
        }
        return set
    }

    func builtInCards(for set: CardSet) -> [Card] {
        (builtInShots[set.request.kind] ?? []).map {
            card($0.centered(inScanAt: set.scan.zoom), in: set, isBuiltIn: true)
        }
    }

    private struct Answer: Sendable {
        let ideas: Ideas
        let source: String
    }

    private func askGemini(_ request: ShotRequest, about scan: Scan) async throws -> Answer {
        guard let key = GeminiKey.read() else { throw MissingKey() }
        let jpeg = try await UploadPicture.make(from: scan.picture)
        let kindText = String(decoding: SharedFiles.data("prompt-\(request.kind.rawValue).md"), as: UTF8.self)
        let prompt = try Gemini.prompt(
            template: template, kind: kindText, request: request, pitch: scan.view.pitch, poses: poses.all
        )
        lastUpload = jpeg
        isSlow = false
        defer { isSlow = false }

        let start = ContinuousClock.now
        let models = settings.models(startingWith: UserDefaults.standard.string(forKey: geminiModelKey))
        return try await Gemini.firstAnswer(from: models, patience: .seconds(settings.patience)) { model in
            try await self.ask(model, prompt: prompt, kind: request.kind, jpeg: jpeg, key: key, since: start)
        }
    }

    private func ask(
        _ model: Gemini.Model, prompt: String, kind: PhotoKind, jpeg: Data, key: String, since start: ContinuousClock.Instant
    ) async throws -> Answer {
        var seconds: Double { (ContinuousClock.now - start) / .seconds(1) }
        func rounded(_ number: Double) -> String { number.formatted(.number.precision(.fractionLength(1))) }

        let timeLeft = settings.timeout - seconds
        guard timeLeft > 2 else { throw URLError(.timedOut) }
        if seconds >= settings.patience { isSlow = true }
        let body = try Gemini.requestBody(model: model, prompt: prompt, schema: schema, jpeg: jpeg)
        log.add("Asking \(model.name), \(body.count / 1000) kB, after \(rounded(seconds)) s")
        do {
            let reply = try await send(body, key: key, timeout: timeLeft)
            let ideas: Ideas
            do {
                ideas = try ShotPlanReader.ideas(from: Gemini.answer(in: reply), kind: kind, poses: poses.all)
            } catch let error as DecodingError {
                throw Gemini.Problem(code: Gemini.Problem.noIdeas, message: "Unreadable: \(error)")
            }
            guard !ideas.shots.isEmpty else {
                throw Gemini.Problem(code: Gemini.Problem.noIdeas, message: "No shot was usable")
            }
            log.add("\(model.name) answered after \(rounded(seconds)) s")
            for shot in ideas.shots { log.add(shot.summary) }
            return Answer(ideas: ideas, source: "\(model.label), \(rounded(seconds)) s")
        } catch let problem as Gemini.Problem {
            log.add("\(model.name) failed after \(rounded(seconds)) s: \(problem.code), \(problem.message)")
            throw problem
        }
    }

    private func send(_ body: Data, key: String, timeout: Double) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        // Covers the whole exchange, not just the gaps in it.
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: Gemini.address, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = Gemini.headers(key: key)
        let (reply, response) = try await session.upload(for: request, from: body)

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let problem = Gemini.problem(in: reply)
            // Google repeats the key in some messages, and this ends up in the log.
            let message = (problem?.message ?? "HTTP \(status)").replacingOccurrences(of: key, with: "(key)")
            throw Gemini.Problem(code: problem?.code ?? "http_\(status)", message: message)
        }
        return reply
    }

    private func card(_ shot: ShotPlan, in set: CardSet, isBuiltIn: Bool) -> Card {
        let scan = set.scan
        let size = CGSize(width: scan.picture.width, height: scan.picture.height), frame = shot.frameBox
        let area = CGRect(
            x: frame.left / 1000 * size.width, y: frame.top / 1000 * size.height,
            width: frame.width / 1000 * size.width, height: frame.height / 1000 * size.height
        )
        return Card(
            shot: shot,
            pose: shot.poseId.flatMap(poses.pose),
            picture: UIImage(cgImage: scan.picture.cropping(to: area) ?? scan.picture),
            isBuiltIn: isBuiltIn
        )
    }
}

private extension ShotPlan {
    /// One line for the log.
    var summary: String {
        func numbers(_ box: Box) -> String {
            [box.top, box.left, box.bottom, box.right].map { String(Int($0)) }.joined(separator: " ")
        }
        return "\(title) (\(why)) [\(action)]: frame \(numbers(frameBox)), subject \(subjectBox.map(numbers) ?? "none"), "
            + "pose \(poseId ?? "none"), tilt \(Int(phonePitch))°, exposure \(exposureBias), warmth \(warmth), "
            + "light \(lightSide?.rawValue ?? "any"), blur \(blursBackground), freeze \(freezesMotion)"
    }
}
