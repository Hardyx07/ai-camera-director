import SwiftUI

/// The best photo of the attempt.
struct ResultScreen: View {
    let result: ShotResult
    let director: Director
    /// Asks for the cards once this screen has gone.
    let showCards: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Image(uiImage: result.photo)
                .resizable()
                .scaledToFit()
                .accessibilityLabel("Your photo")
            Text(result.message).font(.headline)
            HStack(spacing: 16) {
                if director.attempt != nil {
                    Button("Again") {
                        dismiss()
                        director.beginAgain()
                    }
                    .buttonStyle(.bordered)
                }
                if director.chosenFrom != nil {
                    Button("Other shots") {
                        showCards()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .preferredColorScheme(.dark)
    }
}

/// Names a freshly recorded pose.
struct PoseDraftScreen: View {
    let draft: PoseDraft
    let director: Director
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(uiImage: draft.photo)
                    .resizable()
                    .scaledToFit()
                    .overlay { FigureOutline(figure: draft.body) }
                TextField("Pose name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                Text("Only the figure is saved, not the photo. Scans send the name to Gemini.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("New pose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Discard") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        director.save(draft, named: trimmedName)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
    }
}
