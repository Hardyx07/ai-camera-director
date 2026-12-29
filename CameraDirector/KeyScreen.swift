import GuidanceEngine
import SwiftUI

/// Saves the Gemini key, and chooses the model. A saved key is never shown again.
struct KeyScreen: View {
    @State private var typed = ""
    @State private var isSaved = GeminiKey.read() != nil
    @State private var problem: String?
    @AppStorage(geminiModelKey) private var chosenModel = ""

    private let models = SharedFiles.load(Gemini.Settings.self, "gemini").models

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                SecureField(isSaved ? "Paste a new key" : "Paste your key", text: $typed)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save") { change { try GeminiKey.save(trimmed) } }
                    .disabled(trimmed.isEmpty)
                if isSaved {
                    Button("Remove key", role: .destructive) { change { try GeminiKey.remove() } }
                }
            } footer: {
                Text(problem ?? (isSaved ? "A key is saved on this phone." : "The key stays on this phone."))
            }
            Section {
                Picker("Model", selection: Binding(
                    get: { chosenModel.isEmpty ? models[0].name : chosenModel }, set: { chosenModel = $0 }
                )) {
                    ForEach(models, id: \.name) { Text($0.label).tag($0.name) }
                }
            } footer: {
                Text("""
                Each model has its own free limit. When one is slow or used up, the next is asked too. The cards \
                show which one answered.
                """)
            }
            Section {
                Link("Get a free key", destination: URL(string: "https://aistudio.google.com/apikey")!)
            } footer: {
                Text("""
                Each request sends Google one picture, with faces blurred on this phone first, what you asked \
                for, and the names of your poses. On the free plan, Google may use them to improve its products.
                """)
            }
        }
        .navigationTitle("Gemini")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            typed = ""
            problem = nil
        } catch {
            problem = error.localizedDescription
            AppLog.shared.add("The Gemini key could not be changed: \(error.localizedDescription)")
        }
        isSaved = GeminiKey.read() != nil
    }
}
