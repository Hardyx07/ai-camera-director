import GuidanceEngine
import SwiftUI

/// Tells Gemini what the holder wants before a scan.
struct WishScreen: View {
    let director: Director
    @State private var typed = ""
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("For example: me by the water, looking away", text: $typed, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($isTyping)
                } footer: {
                    Text("Use your own words, in any language. Leave it empty to let Gemini choose.")
                }
                Section("Ideas") {
                    ForEach(director.wishIdeas.first[director.kind] ?? [], id: \.self) { idea in
                        Button(idea) { typed = idea }.foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("What do you want?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { keep() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Scan") {
                        keep()
                        director.startScan()
                    }
                    .disabled(!director.camera.isReady)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { typed = director.wish }
        .onDisappear { if director.mode == .free { director.wish = trimmed } }
    }

    private func keep() {
        director.wish = trimmed
        dismiss()
    }
}
