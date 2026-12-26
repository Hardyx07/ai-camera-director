import Observation
import UIKit

/// Keeps recent events in memory so problems can be read and shared from the phone.
@MainActor
@Observable
final class AppLog {
    static let shared = AppLog()

    private(set) var lines: [String] = []
    private let limit = 500

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    var text: String { lines.joined(separator: "\n") }

    private init() {
        add("Build \(Self.build), iOS \(UIDevice.current.systemVersion)")
    }

    func add(_ message: String) {
        let time = Date.now.formatted(date: .omitted, time: .standard)
        lines.append("\(time)  \(message)")
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }
}
