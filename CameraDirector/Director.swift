import GuidanceEngine
import Observation
import UIKit

/// One finished shot.
struct ShotResult: Identifiable {
    let id = UUID()
    let photo: UIImage
    /// With the shot's blur and colour, when it has any.
    let finished: UIImage?
    let message: String
}

/// A pose just photographed, waiting for a name. The photo is never saved.
struct PoseDraft: Identifiable {
    let id = UUID()
    let photo: UIImage
    let body: Figure
}

/// One shot being guided into.
struct Attempt {
    let shot: ShotPlan
    let kind: PhotoKind
    let pose: Pose?
    /// Nil when there is nothing to aim at.
    let scan: ScanView?
    let zoom: Double
}

/// Everything the engine saw during one attempt, for replaying it in tests. Holds joint
/// positions only, never pictures.
struct GuidanceRecording: Codable {
    let shot: ShotPlan
    let pose: Pose?
    let scan: ScanView?
    let rules: Rules
    var readings: [Reading] = []
}

/// Runs the screen: free photos, scans, guided shots, and recording poses.
@MainActor
@Observable
final class Director {
    enum Mode { case free, scanning, guiding, capturing, recordingPose, readingPose }

    let camera = CameraModel()
    let poses = PoseStore()
    let rules = RulesStore()
    let builtInShots = SharedFiles.load([PhotoKind: [ShotPlan]].self, "builtin-shots")
    let wishIdeas = SharedFiles.load(WishIdeas.self, "wishes")

    /// Selfies use the front camera, everything else the back one.
    var kind = PhotoKind.person {
        didSet {
            guard kind != oldValue else { return }
            chosenFrom = nil
            attempt = nil
            Task { await camera.use(kind == .selfie ? .front : .back) }
        }
    }
    /// What the holder wants from the next scan, in their own words.
    var wish = ""

    private(set) var mode = Mode.free {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = mode != .free
            let target: BodyTracker.Target = switch mode {
            case .guiding: kind == .selfie ? .heads : .bodies
            case .recordingPose: .bodies
            case .free, .scanning, .capturing, .readingPose: .nothing
            }
            camera.bodies.look(for: target)
            if mode == .free { camera.resetSettings() }
        }
    }
    /// The cards on screen.
    var cards: CardSet?
    var result: ShotResult?
    var draft: PoseDraft?

    // Scanning
    let finder: ShotFinder
    private var scanning: Task<Void, Never>?
    private var hasPicture = false
    private var asking: Task<Void, Never>?
    /// True while the cards on screen wait for an answer.
    private(set) var isAsking = false

    // Guiding
    private(set) var attempt: Attempt?
    /// The cards this shot was chosen from, for choosing another.
    private(set) var chosenFrom: CardSet?
    private(set) var guidance: Guidance?
    private(set) var recording: GuidanceRecording?
    private var engine: GuidanceEngine?
    /// Tells a photo still being finished whether its shot is over.
    private var shotNumber = 0
    private var isFinishing = false

    // Recording a pose
    var usesTimer = true
    private(set) var liveBody: Figure?
    private(set) var countdown: Int?
    private var poseNotice = "Show the whole body"

    private var listeners: [Task<Void, Never>] = []
    private let motion = MotionTracker()
    private let holderWords = SharedFiles.load([Cue: String].self, "instructions")
    private let selfieWords = SharedFiles.load([Cue: String].self, "instructions-selfie")
    private var words: [Cue: String] { kind == .selfie ? selfieWords : holderWords }
    /// How far the camera in use looks up. The front one faces the other way.
    private var pitch: Double { kind == .selfie ? -motion.pitch : motion.pitch }
    private let log = AppLog.shared

    init() { finder = ShotFinder(poses: poses, builtInShots: builtInShots) }

    /// The one line on screen.
    var line: String {
        switch mode {
        case .free: camera.message
        case .scanning: !hasPicture ? words[.holdStill] ?? "" : finder.isSlow ? "Still finding shots" : "Finding shots"
        case .guiding: guidance.flatMap { words[$0.instruction.cue] } ?? "Looking"
        case .capturing: isFinishing ? "Got it" : words[.holdStill] ?? ""
        case .recordingPose: countdown.map(String.init) ?? poseNotice
        case .readingPose: "Reading the pose"
        }
    }

    func activate() async {
        // Started once and kept, because each stream ends for good when its listener stops.
        if listeners.isEmpty {
            listeners = [
                Task { await camera.follow(.back) }, Task { await camera.follow(.front) }, Task { await followBodies() },
            ]
        }
        motion.start()
        await camera.start()
    }

    func deactivate() {
        // Turning is not followed in the background, so nothing can be aimed at afterwards.
        stopAsking()
        cards = nil
        chosenFrom = nil
        if attempt?.scan != nil { attempt = nil }
        cancel()
        motion.stop()
        camera.stop()
    }

    private func followBodies() async {
        for await sighting in camera.bodies.sightings {
            switch mode {
            case .guiding: guide(with: sighting)
            case .recordingPose: liveBody = sighting.bodies.max { $0.box.height < $1.box.height }
            case .free, .scanning, .capturing, .readingPose: break
            }
        }
    }

    /// Goes back to the camera, or to the cards when the shot came from one.
    func cancel() {
        if mode == .scanning {
            scanning?.cancel()
            camera.setZoom(1)
        }
        let returnsToCards = mode == .guiding || mode == .capturing
        mode = .free
        countdown = nil
        if returnsToCards { showCards() }
    }

    func showCards() { cards = chosenFrom }

    func shutter() async {
        switch mode {
        case .free, .scanning, .guiding, .capturing: await camera.takePhoto()
        case .recordingPose: await recordPose()
        case .readingPose: break
        }
    }
}

// MARK: - Scanning

extension Director {
    /// - Parameter wishes: what was asked for before, when this replaces an earlier scan.
    func startScan(again wishes: [String]? = nil) {
        guard mode == .free else { return }
        stopAsking()
        cards = nil
        chosenFrom = nil
        hasPicture = false
        mode = .scanning
        let request = ShotRequest(kind: kind, wishes: wishes ?? (wish.isEmpty ? [] : [wish]))
        scanning = Task { await findCards(for: request) }
    }

    /// Asks about the same scan again. Without a wish, it repeats the last request.
    func ask(for wish: String? = nil) {
        guard var set = cards, !isAsking else { return }
        if let wish {
            set.request.wishes.append(wish)
            set.request.shown = set.cards.filter { !$0.isBuiltIn }.map(\.shot)
        }
        isAsking = true
        asking = Task {
            let answered = await finder.answer(set)
            guard !Task.isCancelled else { return }
            isAsking = false
            // The cards may have been closed meanwhile.
            if cards?.id == set.id { cards = answered }
        }
    }

    func stopAsking() {
        asking?.cancel()
        isAsking = false
    }

    private func findCards(for request: ShotRequest) async {
        do {
            let scan = try await takeScan()
            guard !Task.isCancelled else { return }
            hasPicture = true
            camera.setZoom(1)
            let found = await finder.answer(CardSet(scan: scan, request: request))
            // Going to the background or pressing Cancel ends a scan.
            guard !Task.isCancelled else { return }
            mode = .free
            // Each wish is about one place.
            wish = ""
            cards = found
        } catch {
            guard !Task.isCancelled else { return }
            camera.setZoom(1)
            camera.report("Scan", error)
            mode = .free
        }
    }

    private func takeScan() async throws -> Scan {
        guard let range = camera.zoomRange else { throw CameraError.notRunning }
        let zoom = range.forScanning
        camera.setZoom(zoom)
        await camera.settle()
        try Task.checkCancellation()

        // From here on, turning is measured from where the scan points.
        motion.resetTurn()
        let view = range.view(pitch: pitch, at: zoom)
        let photo = try await camera.capturePhoto()
        let isSelfie = kind == .selfie
        let picture = await Task.detached {
            let picture = uprightImage(from: photo, longestSide: 2048)
            return isSelfie ? picture.flatMap(PhotoFinish.mirrored) : picture
        }.value
        guard let picture else { throw CameraError.noPhotoData }
        log.add("Scanned at \(zoom)x, tilted \(Int(view.pitch.rounded()))°")
        return Scan(picture: picture, view: view, zoom: zoom)
    }

    #if DEBUG
    /// Shows cards on a simulator, which has no camera. Only the launch check uses this.
    /// Selfies show a conversation, and people show what happens without a key.
    func showSampleCards(for kind: PhotoKind) async {
        let size = CGSize(width: 1536, height: 2048)
        let stripes = UIGraphicsImageRenderer(size: size).image { context in
            for row in 0..<32 {
                UIColor(hue: Double(row) / 32, saturation: 0.6, brightness: row % 2 == 0 ? 0.8 : 0.4, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: Double(row) * 64, width: size.width, height: 64))
            }
        }
        // A smear here should show near the top left of each card.
        let face = Box(top: 300, left: 300, bottom: 400, right: 450)
        guard let picture = stripes.cgImage,
              let safe = try? UploadPicture.hiding([face], in: picture, longestSide: 1024)
        else { return }
        let view = ScanView(pitch: 0, horizontalFieldOfView: 90, verticalFieldOfView: 106)
        let scan = Scan(picture: safe, view: view, zoom: kind == .selfie ? 1 : 0.5)
        var set = CardSet(scan: scan, request: ShotRequest(kind: kind))
        if kind == .selfie {
            set.request.wishes = ["Me and the place behind me"]
            set.cards = finder.builtInCards(for: set)
            set.reply = "The green stripes are the calmest part, so keep them behind you and let the light come from the side."
            set.source = "Balanced (3.6 Flash), 6.2 s"
            cards = set
        } else {
            cards = await finder.answer(set)
        }
    }

    /// Shows a finished photo: a green "person" that must stay sharp and must not glow
    /// into the blurred stripes, all of it slightly warm.
    func showSampleResult() {
        let size = CGSize(width: 1512, height: 2016), all = CGRect(origin: .zero, size: size)
        let person = UIBezierPath(ovalIn: CGRect(x: 456, y: 500, width: 600, height: 1800))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let photo = renderer.image { context in
            for column in 0..<24 {
                (column % 2 == 0 ? UIColor.white : .darkGray).setFill()
                context.fill(CGRect(x: Double(column) * 63, y: 0, width: 63, height: size.height))
            }
            UIColor.systemGreen.setFill()
            person.fill()
        }
        let mask = renderer.image { context in
            UIColor.black.setFill()
            context.fill(all)
            UIColor.white.setFill()
            person.fill()
        }
        guard let picture = CIImage(image: photo), let people = CIImage(image: mask) else { return }
        let blurred = PhotoFinish.blurringBackground(of: picture, around: people)
        let finished = PhotoFinish.render(PhotoFinish.tinted(blurred, warmth: 0.5)).map { UIImage(cgImage: $0) }
        result = ShotResult(photo: photo, finished: finished, message: "Both saved to Photos")
    }
    #endif
}

// MARK: - Guided shots

extension Director {
    /// A shot that does not depend on the scene.
    func begin(_ shot: ShotPlan) {
        chosenFrom = nil
        start(Attempt(shot: shot, kind: kind, pose: shot.poseId.flatMap(poses.pose), scan: nil, zoom: 1))
    }

    func choose(_ card: Card, from set: CardSet) {
        stopAsking()
        cards = nil
        chosenFrom = set
        // In a selfie the holder turns together with the phone, so there is nothing to aim at.
        let isAimed = !card.isBuiltIn && set.request.kind != .selfie
        start(Attempt(
            shot: card.shot, kind: set.request.kind, pose: card.pose, scan: isAimed ? set.scan.view : nil,
            zoom: card.shot.zoom(scannedAt: set.scan.zoom)
        ))
    }

    func beginAgain() {
        if let attempt { start(attempt) }
    }

    private func start(_ attempt: Attempt) {
        self.attempt = attempt
        shotNumber += 1
        isFinishing = false
        camera.setZoom(attempt.zoom)
        camera.prepare(for: attempt.shot)
        guidance = nil
        engine = GuidanceEngine(shot: attempt.shot, pose: attempt.pose, scan: attempt.scan, rules: rules.rules)
        recording = GuidanceRecording(
            shot: attempt.shot, pose: attempt.pose, scan: attempt.scan, rules: rules.rules
        )
        log.add("Guiding: \(attempt.shot.title) at \(camera.zoom)x")
        mode = .guiding
    }

    /// Stands in for a real scan: the frame is about 22 degrees right and 11 up from here.
    func beginAimTest() {
        motion.resetTurn()
        chosenFrom = nil
        start(Attempt(
            shot: ShotPlan(title: "Aim test", frameBox: Box(top: 200, left: 500, bottom: 600, right: 900)),
            kind: .scenery, pose: nil,
            scan: ScanView(pitch: motion.pitch, horizontalFieldOfView: 90, verticalFieldOfView: 90),
            zoom: 1
        ))
    }

    /// The whole person, centred, in a recorded pose.
    func begin(copying pose: Pose) {
        let place = Box(top: 120, left: 0, bottom: 880, right: 1000)
        begin(ShotPlan(title: pose.name, subjectBox: pose.body.placed(in: place).box, poseId: pose.id))
    }

    private func guide(with sighting: Sighting) {
        guard var engine else { return }
        let reading = Reading(
            time: sighting.time, turn: motion.turn, pitch: pitch, bodies: sighting.bodies
        )
        // About a minute and a half, which is far longer than a shot should take.
        if let count = recording?.readings.count, count < 1200 {
            recording?.readings.append(reading)
        }

        let next = engine.update(reading)
        self.engine = engine
        if next.instruction != guidance?.instruction {
            let turn = Int(motion.turn.rounded()), tilt = Int(pitch.rounded())
            log.add("\(next.instruction.cue), turned \(turn)°, tilted \(tilt)°, \(sighting.bodies.count) seen")
        }
        guidance = next
        if let subject = next.subject {
            let chest = PhotoPoint(x: subject.box.center.x, y: subject.box.top + subject.box.height * 0.2)
            camera.setFocus(on: subject.head?.center ?? chest)
        }
        if next.isReady, let attempt {
            mode = .capturing
            Task { await captureBest(of: attempt.shot, number: shotNumber) }
        }
    }

    private func captureBest(of shot: ShotPlan, number: Int) async {
        // The holder may cancel or start another shot meanwhile. The photo is still kept.
        var isCurrent: Bool { mode == .capturing && shotNumber == number }
        do {
            let photos = try await camera.takeBurst(of: 3)
            if isCurrent { isFinishing = true }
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
            guard isCurrent else { return }
            let finished = await finish(best, for: shot)
            guard isCurrent else { return }
            if finished != nil, message == "Saved to Photos" { message = "Both saved to Photos" }
            mode = .free
            result = ShotResult(photo: photo, finished: finished, message: message)
        } catch {
            camera.report("Auto-capture", error)
            if isCurrent { mode = .free }
        }
    }

    /// Saves a second copy with the shot's blur and colour. The original is already safe.
    private func finish(_ photo: Data, for shot: ShotPlan) async -> UIImage? {
        do {
            let start = ContinuousClock.now
            guard let copy = try await PhotoFinish.copy(of: photo, for: shot), let image = UIImage(data: copy) else {
                return nil
            }
            try await PhotoLibrary.save(copy)
            log.add("Finished in \((ContinuousClock.now - start).formatted(.units(fractionalPart: .show(length: 1))))")
            return image
        } catch {
            camera.report("Finishing", error)
            return nil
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
                // A cancelled countdown must not carry on in a newer one.
                guard mode == .recordingPose, countdown == second else { return }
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
