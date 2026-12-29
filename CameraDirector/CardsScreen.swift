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

/// Shots to choose from, and a conversation with Gemini about them.
struct CardsScreen: View {
    let set: CardSet
    let director: Director
    let addKey: () -> Void
    @State private var typed = ""
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isBuiltIn: Bool { self.set.cards.contains(where: \.isBuiltIn) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let problem = set.problem { notice(problem) }
                    if !set.reply.isEmpty { conversation }
                    ForEach(set.cards) { card in
                        Button { director.choose(card, from: set) } label: { row(card) }
                            .buttonStyle(.plain)
                    }
                    .opacity(director.isAsking ? 0.4 : 1)
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { askBar }
            .navigationTitle("Choose a shot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        director.stopAsking()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Scan again") {
                        dismiss()
                        director.startScan(again: set.request.wishes)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let wish = set.request.wishes.last {
                Text("You: \(wish)").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(set.reply)
            Text(set.source).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ card: Card) -> some View {
        HStack(spacing: 14) {
            Image(uiImage: card.picture)
                .resizable()
                .frame(width: 126, height: 168)
                .overlay { ShotOutline(shot: card.shot, pose: card.pose, isSelfie: set.request.kind == .selfie) }
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(card.shot.title).font(.title3.bold())
                Text(card.shot.why).font(.subheadline).foregroundStyle(.secondary)
                if !card.shot.action.isEmpty { Text(card.shot.action).font(.subheadline) }
                if !card.extras.isEmpty { Text(card.extras).font(.footnote).foregroundStyle(.yellow) }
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
            Text(problem.message + (isBuiltIn ? " These are built-in shots." : ""))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if problem.isAboutKey {
                Button("Add key", action: addKey).buttonStyle(.bordered)
            } else {
                Button("Try again") { director.ask() }.buttonStyle(.bordered).disabled(director.isAsking)
            }
        }
    }

    private var askBar: some View {
        VStack(spacing: 10) {
            if director.isAsking {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(director.finder.isSlow ? "Gemini is slow, asking another model" : "Asking Gemini")
                    Spacer()
                    Button("Stop") { director.stopAsking() }
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            } else {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(director.wishIdeas.changes, id: \.self) { change in
                            Button(change) { director.ask(for: change) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                HStack(alignment: .bottom) {
                    TextField("Ask for something else", text: $typed, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($isTyping)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.quaternary, in: .rect(cornerRadius: 20))
                    Button("Ask") {
                        director.ask(for: trimmed)
                        typed = ""
                        isTyping = false
                    }
                    .fontWeight(.semibold)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(trimmed.isEmpty)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
