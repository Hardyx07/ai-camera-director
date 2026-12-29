import GuidanceEngine
import SwiftUI

struct DebugScreen: View {
    let director: Director
    @State private var recordingFile: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink("Gemini") { KeyScreen() }
                    if let upload = director.finder.lastUpload.flatMap({ UIImage(data: $0) }) {
                        NavigationLink("What Gemini saw") {
                            Image(uiImage: upload).resizable().scaledToFit().navigationTitle("What Gemini saw")
                        }
                    }
                    NavigationLink("Log") { LogScreen() }
                    NavigationLink("Thresholds") { RulesScreen(store: director.rules) }
                    if let recordingFile {
                        ShareLink("Share last guided shot", item: recordingFile)
                    }
                } footer: {
                    Text("A shared shot holds joint positions and phone angles, never pictures.")
                }
                Section("Poses") {
                    Button("Record a pose") {
                        dismiss()
                        director.startRecordingPose()
                    }
                    .disabled(!director.camera.isReady)
                    ForEach(director.poses.recorded) { Text($0.name) }
                        .onDelete { director.poses.delete(at: $0) }
                    if !director.poses.recorded.isEmpty {
                        ShareLink("Share all poses", item: director.poses.file)
                    }
                }
            }
            .navigationTitle("Build \(AppLog.build)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .task { recordingFile = writeRecording() }
    }

    private func writeRecording() -> URL? {
        guard let recording = director.recording, !recording.readings.isEmpty else { return nil }
        let file = URL.temporaryDirectory.appending(path: "guided-shot.json")
        do {
            try JSONEncoder().encode(recording).write(to: file, options: .atomic)
            return file
        } catch {
            AppLog.shared.add("The guided shot could not be written: \(error)")
            return nil
        }
    }
}

struct LogScreen: View {
    private let log = AppLog.shared

    var body: some View {
        ScrollView {
            Text(log.text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Log")
        .toolbar { ShareLink(item: log.text) }
    }
}

/// Tunes the engine without a new build.
struct RulesScreen: View {
    @Bindable var store: RulesStore

    private let timings: [(name: String, path: WritableKeyPath<Rules, Double>, step: Double)] = [
        ("Wait before changing (s)", \.changeDelay, 0.1),
        ("Shortest display (s)", \.minimumDisplay, 0.1),
        ("Hold before photo (s)", \.readyDelay, 0.1),
        ("Relax after (s)", \.relaxAfter, 5),
        ("Relax by (×)", \.relaxFactor, 0.1),
    ]
    private let tolerances: [(name: String, path: WritableKeyPath<Rules, Tolerance>, step: Double)] = [
        ("Aim (degrees)", \.aim, 1),
        ("Distance (fraction)", \.distance, 0.02),
        ("Position (‰ of width)", \.position, 10),
        ("Tilt (degrees)", \.pitch, 1),
        ("Height (‰ of height)", \.height, 10),
        ("Pose (degrees)", \.pose, 2),
        ("Face (degrees)", \.face, 2),
        ("Turn to the light (degrees)", \.light, 2),
    ]

    var body: some View {
        List {
            Section("Timing") {
                ForEach(timings, id: \.name) { timing in
                    stepper(timing.name, value: $store.rules[dynamicMember: timing.path], step: timing.step)
                }
            }
            ForEach(tolerances, id: \.name) { tolerance in
                let value = $store.rules[dynamicMember: tolerance.path]
                Section(tolerance.name) {
                    stepper("Complain beyond", value: value.enter, step: tolerance.step)
                    stepper("Accept within", value: value.exit, step: tolerance.step)
                }
            }
        }
        .navigationTitle("Thresholds")
        .toolbar {
            if store.isChanged {
                Button("Reset", role: .destructive) { store.reset() }
                ShareLink(item: store.text)
            }
        }
    }

    private func stepper(_ name: String, value: Binding<Double>, step: Double) -> some View {
        Stepper(value: value, in: 0...500, step: step) {
            LabeledContent(name, value: value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
        }
    }
}
