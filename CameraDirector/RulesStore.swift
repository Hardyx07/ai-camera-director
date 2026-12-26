import Foundation
import GuidanceEngine
import Observation

/// The engine's thresholds, with any changes made on this phone.
@MainActor
@Observable
final class RulesStore {
    var rules: Rules { didSet { save() } }

    private static let key = "rules"
    private static let shipped = SharedFiles.load(Rules.self, "rules")

    var isChanged: Bool { rules != Self.shipped }

    var text: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(rules)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    init() {
        let saved = UserDefaults.standard.data(forKey: Self.key)
        rules = saved.flatMap { try? JSONDecoder().decode(Rules.self, from: $0) } ?? Self.shipped
    }

    func reset() { rules = Self.shipped }

    private func save() {
        // Unchanged rules are not kept, so a new build's defaults take effect.
        UserDefaults.standard.set(isChanged ? try? JSONEncoder().encode(rules) : nil, forKey: Self.key)
    }
}
