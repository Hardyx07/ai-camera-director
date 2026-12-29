import GuidanceEngine
import SwiftUI

private extension Card {
    /// What the app will do beyond framing.
    var extras: String {
        var words: [String] = []
        if let pose { words.append("Pose: \(pose.name)") }
        if shot.blursBackground { words.append("Blurred background") }
        if shot.freezesMotion { words.append("Frozen motion") }
        if shot.exposureBias <= -0.3 { words.append("Darker") }
        if shot.exposureBias >= 0.3 { words.append("Brighter") }
        if shot.warmth >= 0.05 { words.append("Warmer") }
        if shot.warmth <= -0.05 { words.append("Cooler") }
        return words.joined(separator: " · ")
    }
}

/// Three shots to choose from, all visible at once.
struct CardsScreen: View {
    let set: CardSet
    let director: Director
    let addKey: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let problem = set.problem { notice(problem) }
                    ForEach(set.cards) { card in
                        Button { director.choose(card, from: set) } label: { row(card) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .navigationTitle("Choose a shot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Scan again") {
                        dismiss()
                        director.startScan()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ card: Card) -> some View {
        HStack(spacing: 16) {
            Image(uiImage: card.picture)
                .resizable()
                .frame(width: 132, height: 176)
                .overlay { ShotOutline(shot: card.shot, pose: card.pose) }
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(card.shot.title).font(.title3.bold())
                Text(card.shot.why).foregroundStyle(.secondary)
                if !card.extras.isEmpty {
                    Text(card.extras).font(.footnote).foregroundStyle(.yellow).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 18))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func notice(_ problem: ScanProblem) -> some View {
        HStack {
            Text(problem.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if problem.isAboutKey {
                Button("Add key", action: addKey).buttonStyle(.bordered)
            }
        }
    }
}
