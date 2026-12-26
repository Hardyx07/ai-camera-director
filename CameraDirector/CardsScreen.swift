import GuidanceEngine
import SwiftUI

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
                if let pose = card.pose { Text(pose.name).foregroundStyle(.secondary) }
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
