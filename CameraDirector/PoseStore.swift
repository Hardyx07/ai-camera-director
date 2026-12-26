import Foundation
import GuidanceEngine
import Observation

/// Poses that ship with the app plus the ones recorded on this phone.
@MainActor
@Observable
final class PoseStore {
    private(set) var recorded: [Pose] = []
    private let bundled = SharedFiles.load([Pose].self, "poses")

    /// Holds joint positions only, never photos. Shared to add poses to the project.
    let file = URL.documentsDirectory.appending(path: "poses.json")

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            recorded = try JSONDecoder().decode([Pose].self, from: data)
        } catch {
            AppLog.shared.add("Recorded poses could not be read: \(error)")
        }
    }

    var all: [Pose] { recorded + bundled }

    func pose(_ id: String) -> Pose? { all.first { $0.id == id } }

    func add(_ body: Figure, named name: String) {
        let base = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
        var id = base.isEmpty ? "pose" : base
        var number = 2
        while pose(id) != nil {
            id = "\(base.isEmpty ? "pose" : base)-\(number)"
            number += 1
        }
        recorded.append(Pose(id: id, name: name, body: body))
        save()
    }

    func delete(at offsets: IndexSet) {
        recorded.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(recorded).write(to: file, options: .atomic)
        } catch {
            AppLog.shared.add("Poses could not be saved: \(error)")
        }
    }
}
