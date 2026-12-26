import GuidanceEngine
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

struct CardSet: Identifiable {
    let id = UUID()
    let scan: Scan
    let cards: [Card]
    /// Why there are no ideas from Gemini.
    let problem: ScanProblem?
}

enum ScanProblem {
    case noKey, keyRefused, limit, offline, slow, busy, noIdeas, other

    init(_ error: Error) {
        self = switch error {
        case let problem as ScanProblemError: problem.problem
        case let problem as Gemini.Problem:
            switch problem.cause {
            case .key: .keyRefused
            case .limit: .limit
            case .busy: .busy
            case .other: .other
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
        case .offline: "No internet, so these are built-in shots."
        case .slow: "Gemini took too long, so these are built-in shots."
        case .busy: "Gemini is busy, so these are built-in shots."
        case .noIdeas: "Gemini had no usable ideas for this scene."
        case .other: "Gemini had a problem. The log has the details."
        }
    }

    var isAboutKey: Bool { self == .noKey || self == .keyRefused }
}

private struct ScanProblemError: Error { let problem: ScanProblem }

/// Turns a scan into 3 cards. Falls back to built-in shots, so it always succeeds.
@MainActor
final class ShotFinder {
    /// Exactly what Google received last time.
    private(set) var lastUpload: Data?

    private let poses: PoseStore
    private let builtInShots: [ShotPlan]
    private let settings = SharedFiles.load(Gemini.Settings.self, "gemini")
    private let schema = SharedFiles.data("shot.schema.json")
    private let template = String(decoding: SharedFiles.data("prompt.md"), as: UTF8.self)
    private let log = AppLog.shared

    init(poses: PoseStore, builtInShots: [ShotPlan]) {
        self.poses = poses
        self.builtInShots = builtInShots
    }

    func cards(for scan: Scan) async -> CardSet {
        var plans: [ShotPlan] = []
        var problem: ScanProblem?
        do {
            plans = try await askGemini(about: scan)
            if plans.isEmpty { problem = .noIdeas }
        } catch {
            problem = ScanProblem(error)
            if problem != .noKey { log.add("Scan failed: \(error)") }
        }

        let ideas = plans.map { card($0, from: scan, isBuiltIn: false) }
        let extras = builtInShots.prefix(3 - ideas.count).map {
            card($0.centered(inScanAt: scan.zoom), from: scan, isBuiltIn: true)
        }
        return CardSet(scan: scan, cards: ideas + extras, problem: problem)
    }

    private func askGemini(about scan: Scan) async throws -> [ShotPlan] {
        guard let key = GeminiKey.read() else { throw ScanProblemError(problem: .noKey) }
        let known = poses.all
        let jpeg = try await UploadPicture.make(from: scan.picture)
        let body = try Gemini.requestBody(
            settings: settings,
            prompt: Gemini.prompt(template: template, pitch: scan.view.pitch, poses: known),
            schema: schema, jpeg: jpeg
        )
        try Task.checkCancellation()

        lastUpload = jpeg
        log.add("Asking \(settings.model), \(body.count / 1000) kB")
        let start = ContinuousClock.now
        let reply = try await send(body, key: key)
        let plans = try ShotPlanReader.plans(from: Gemini.answer(in: reply), poses: known)
        log.add("Answered in \((ContinuousClock.now - start).formatted(.units(fractionalPart: .show(length: 1))))")
        for plan in plans { log.add(plan.summary) }
        return plans
    }

    private func send(_ body: Data, key: String) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        // Covers the whole exchange, not just the gaps in it.
        configuration.timeoutIntervalForResource = settings.timeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: Gemini.address, timeoutInterval: settings.timeout)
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

    private func card(_ shot: ShotPlan, from scan: Scan, isBuiltIn: Bool) -> Card {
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
        return "\(title): frame \(numbers(frameBox)), subject \(subjectBox.map(numbers) ?? "none"), "
            + "pose \(poseId ?? "none"), tilt \(Int(phonePitch))°, light \(exposureBias)"
    }
}
