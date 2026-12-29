import GuidanceEngine
import SwiftUI

/// Pick a shot to be guided into.
struct ShotsScreen: View {
    let director: Director
    @Environment(\.dismiss) private var dismiss

    private var isSelfie: Bool { director.kind == .selfie }

    var body: some View {
        NavigationStack {
            List {
                Section("Shots") {
                    ForEach(director.builtInShots[isSelfie ? .selfie : .person] ?? [], id: \.title) { shot in
                        row(shot, pose: shot.poseId.flatMap(director.poses.pose)) { director.begin(shot) }
                    }
                }
                // These need the back camera, because a selfie shows only the head.
                if !isSelfie {
                    Section {
                        ForEach(director.poses.recorded) { pose in
                            row(ShotPlan(title: pose.name, subjectBox: pose.body.box), pose: pose) {
                                director.begin(copying: pose)
                            }
                        }
                    } header: {
                        Text("Your poses")
                    } footer: {
                        if director.poses.recorded.isEmpty { Text("Record poses from the Build button.") }
                    }
                    Section {
                        Button("Aim test") { choose { director.beginAimTest() } }
                    } header: {
                        Text("Tests")
                    } footer: {
                        Text("Guides the phone a little right and up from where it points now.")
                    }
                }
            }
            .disabled(!director.camera.isReady)
            .navigationTitle("Shots")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }

    private func row(_ shot: ShotPlan, pose: Pose?, begin: @escaping () -> Void) -> some View {
        Button { choose(begin) } label: {
            HStack(spacing: 14) {
                ShotOutline(shot: shot, pose: pose, isSelfie: isSelfie)
                    .frame(width: 48, height: 64)
                    .background(.black, in: .rect(cornerRadius: 6))
                Text(shot.title)
            }
        }
        .foregroundStyle(.primary)
    }

    private func choose(_ begin: () -> Void) {
        dismiss()
        begin()
    }
}
