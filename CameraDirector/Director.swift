import GuidanceEngine
import Observation
import UIKit

/// One finished shot.
struct ShotResult: Identifiable {
    let id = UUID()
    let photo: UIImage
    let message: String
}

/// A pose just photographed, waiting for a name. The photo is never saved.
struct PoseDraft: Identifiable {
    let id = UUID()
    let photo: UIImage
    let body: Body
}

/// Everything the engine saw during one attempt, for replaying it in tests. Holds joint
/// positions only, never pictures.
struct GuidanceRecording: Codable {
    let shot: ShotPlan
    let pose: Pose?
    let scan: ScanView?
    let rules: Rules
    var observations: [Observation] = []
}

/// Runs the screen: free photos, guided shots, and recording poses.
@MainActor
@Observable
final class Director {
    enum Mode { case free, guiding, capturing, recordingPose, readingPose }

    let camera = CameraModel()
    let poses = PoseStore()
    let rules = RulesStore()
    let builtInShots = SharedFiles.load([ShotPlan].self, "builtin-shots")

    private(set) var mode = Mode.free {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = mode != .free
            camera.bodies.setOn(mode == .guiding || mode == .recordingPose)
        }
    }
    var result: ShotResult?
    var draft: PoseDraft?

    // Guiding
    private(set) var attempt: (shot: ShotPlan, pose: Pose?, scan: ScanView?)?
    private(set) var guidance: Guidance?
    private(set) var recording: GuidanceRecording?
    private var engine: GuidanceEngine?

    // Recording a pose
    var usesTimer = true
    private(set) var liveBody: Body?
    private(set) var countdown: Int?
    private var poseNotice = "Show the whole body"

    private let motion = MotionTracker()
    private let words = SharedFiles.load([Cue: String].self, "instructions")
    private let log = AppLog.shared

    /// The one line on screen.
    var line: String {
        switch mode {
        case .free: camera.message
        case .guiding: guidance.flatMap { words[$0.instruction.cue] } ?? "Looking"
        case .capturing: words[.holdStill] ?? ""
        case .recordingPose: countdown.map(String.init) ?? poseNotice
        case .readingPose: "Reading the pose"
        }
    }

    func activate() async {
        motion.start()
        await camera.start()
    }

    func deactivate() {
        cancel()
        motion.stop()
        camera.stop()
    }

    /// Follows the people in view until the calling task is cancelled.
    func followBodies() async {
        for await sighting in camera.bodies.sightings {
            switch mode {
            case .guiding: guide(with: sighting)
            case .recordingPose: liveBody = sighting.bodies.max { $0.box.height < $1.box.height }
            case .free, .capturing, .readingPose: break
            }
        }
    }

    func cancel() {
        mode = .free
        countdown = nil
    }

    func shutter() async {
        switch mode {
        case .free, .guiding, .capturing: await camera.takePhoto()
        case .recordingPose: await recordPose()
        case .readingPose: break
        }
    }
}

// MARK: - Guided shots

extension Director {
    func begin(_ shot: ShotPlan, scan: ScanView? = nil) {
        let pose = shot.poseId.flatMap(poses.pose)
        motion.resetTurn()
        camera.setZoom(1)
        attempt = (shot, pose, scan)
        guidance = nil
        engine = GuidanceEngine(shot: shot, pose: pose, scan: scan, rules: rules.rules)
        recording = GuidanceRecording(shot: shot, pose: pose, scan: scan, rules: rules.rules)
        log.add("Guiding: \(shot.title)")
        mode = .guiding
    }

    func beginAgain() {
        guard let attempt else { return }
        begin(attempt.shot, scan: attempt.scan)
    }

    /// Stands in for a real scan: the frame is about 22 degrees right and 11 up from here.
    func beginAimTest() {
        begin(
            ShotPlan(title: "Aim test", frameBox: Box(top: 200, left: 500, bottom: 600, right: 900)),
            scan: ScanView(pitch: motion.pitch, horizontalFieldOfView: 90, verticalFieldOfView: 90)
        )
    }

    /// The whole person, centred, in a recorded pose.
    func begin(copying pose: Pose) {
        let place = Box(top: 120, left: 0, bottom: 880, right: 1000)
        begin(ShotPlan(title: pose.name, subjectBox: pose.body.placed(in: place).box, poseId: pose.id))
    }

    private func guide(with sighting: Sighting) {
        guard var engine else { return }
        let observation = Observation(
            time: sighting.time, turn: motion.turn, pitch: motion.pitch, bodies: sighting.bodies
        )
        // About a minute and a half, which is far longer than a shot should take.
        if let count = recording?.observations.count, count < 1200 {
            recording?.observations.append(observation)
        }

        let next = engine.update(observation)
        self.engine = engine
        if next.instruction != guidance?.instruction {
            let turn = Int(motion.turn.rounded()), pitch = Int(motion.pitch.rounded())
            log.add("\(next.instruction.cue), turned \(turn)°, tilted \(pitch)°, \(sighting.bodies.count) seen")
        }
        guidance = next
        if next.isReady {
            mode = .capturing
            Task { await captureBest() }
        }
    }

    private func captureBest() async {
        do {
            let photos = try await camera.takeBurst(of: 3)
            guard let best = await BestPhoto.pick(from: photos), let photo = UIImage(data: best) else {
                throw CameraError.noPhotoData
            }
            var message = "Saved to Photos"
            do {
                try await PhotoLibrary.save(best)
            } catch {
                message = error.localizedDescription
                camera.report("Saving", error)
            }
            await camera.showThumbnail(of: photo)
            // The holder may have cancelled meanwhile. The photo is still kept.
            guard mode == .capturing else { return }
            mode = .free
            result = ShotResult(photo: photo, message: message)
        } catch {
            camera.report("Auto-capture", error)
            if mode == .capturing { mode = .free }
        }
    }
}

// MARK: - Recording poses

extension Director {
    func startRecordingPose() {
        liveBody = nil
        poseNotice = "Show the whole body"
        camera.setZoom(1)
        mode = .recordingPose
    }

    func save(_ draft: PoseDraft, named name: String) {
        poses.add(draft.body, named: name)
        log.add("Recorded pose: \(name), \(draft.body.joints.count) joints")
        poseNotice = "Pose saved"
    }

    private func recordPose() async {
        guard countdown == nil else { return }
        if usesTimer {
            for second in stride(from: 5, to: 0, by: -1) {
                countdown = second
                try? await Task.sleep(for: .seconds(1))
                guard mode == .recordingPose else { return countdown = nil }
            }
            countdown = nil
        }

        mode = .readingPose
        do {
            let data = try await camera.capturePhoto()
            let bodies = try await BodyDetector.bodies(inPhoto: data)
            guard mode == .readingPose else { return }
            mode = .recordingPose
            if let body = bodies.max(by: { $0.box.height < $1.box.height }), let photo = UIImage(data: data) {
                draft = PoseDraft(photo: photo, body: body)
            } else {
                poseNotice = "Nobody found"
            }
        } catch {
            camera.report("Pose", error)
            guard mode == .readingPose else { return }
            poseNotice = "Try again"
            mode = .recordingPose
        }
    }
}
