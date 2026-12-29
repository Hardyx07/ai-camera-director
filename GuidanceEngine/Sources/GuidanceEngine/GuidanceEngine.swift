/// Turns what the phone senses into one instruction at a time. Feed it readings in
/// time order, and make a new one for each attempt at a shot.
public struct GuidanceEngine: Sendable {
    private let rules: Rules
    private let shot: ShotPlan
    private let pose: Pose?
    private let aim: (turn: Double, pitch: Double)?

    private var failing: Set<Check> = []
    private var lastSubjectBox: Box?
    private var poseMatcher = PoseMatcher()

    private var startTime: Double?
    private var passingSince: Double?
    private var shown: (instruction: Instruction, since: Double)?
    private var waiting: (instruction: Instruction, since: Double)?

    private enum Check { case turn, distance, position, pitch, height, pose, face, light }

    /// Pass no `scan` when the shot plan does not come from one. Aim is then skipped.
    public init(shot: ShotPlan, pose: Pose?, scan: ScanView?, rules: Rules) {
        self.shot = shot
        self.pose = pose
        self.rules = rules
        aim = scan.map { $0.direction(of: shot.frameBox.center) }
    }

    public mutating func update(_ reading: Reading) -> Guidance {
        let time = reading.time
        let start = startTime ?? time
        startTime = start
        let slack = time - start >= rules.relaxAfter ? rules.relaxFactor : 1

        var subject: Figure?
        if let target = shot.subjectBox { subject = self.subject(among: reading.bodies, near: target) }
        let correction = self.correction(for: reading, subject: subject, slack: slack)
        passingSince = correction == nil ? passingSince ?? time : nil

        let instruction = steady(correction ?? Instruction(.holdStill), at: time)
        let hasPassedLongEnough = passingSince.map { time - $0 >= rules.readyDelay } ?? false
        return Guidance(
            instruction: instruction,
            subject: subject,
            isReady: hasPassedLongEnough && instruction.cue == .holdStill
        )
    }

    /// Keeps a line up long enough to read, and ignores changes that do not last.
    private mutating func steady(_ latest: Instruction, at time: Double) -> Instruction {
        guard let current = shown else {
            shown = (latest, time)
            return latest
        }
        guard latest != current.instruction else {
            waiting = nil
            return latest
        }
        var since = time
        if let waiting, waiting.instruction == latest { since = waiting.since }
        waiting = (latest, since)
        guard time - since >= rules.changeDelay, time - current.since >= rules.minimumDisplay else {
            return current.instruction
        }
        shown = (latest, time)
        waiting = nil
        return latest
    }
}

// MARK: - Checks, in the order the spec gives

private extension GuidanceEngine {
    /// The first thing that is wrong, or nil when the shot is right.
    mutating func correction(for now: Reading, subject: Figure?, slack: Double) -> Instruction? {
        if let aim, fails(.turn, by: now.turn - aim.turn, rules.aim, slack) {
            return Instruction(now.turn > aim.turn ? .turnLeft : .turnRight)
        }
        guard let target = shot.subjectBox else {
            guard let aim, fails(.pitch, by: now.pitch - aim.pitch, rules.aim, slack) else { return nil }
            return Instruction(now.pitch > aim.pitch ? .tiltDown : .tiltUp)
        }
        guard let body = subject else { return Instruction(.stepIn) }
        if let placement = self.placement(of: body.box, target: target, pitch: now.pitch, slack: slack) {
            return placement
        }
        guard let pose else { return facingLight(body, slack: slack) }
        return copying(pose, body: body, slack: slack)
    }

    mutating func placement(of box: Box, target: Box, pitch: Double, slack: Double) -> Instruction? {
        // A body cut off by the photo's edge has a meaningless height, so compare widths.
        let isCutOff = box.isCutOff || target.isCutOff
        let size = isCutOff ? box.width / target.width : box.height / target.height
        if fails(.distance, by: size - 1, rules.distance, slack) {
            return Instruction(size > 1 ? .stepBack : .stepCloser)
        }

        let across = box.center.x - target.center.x
        if fails(.position, by: across, rules.position, slack) {
            return Instruction(across > 0 ? .moveLeft : .moveRight)
        }

        let tilt = pitch - shot.phonePitch
        if fails(.pitch, by: tilt, rules.pitch, slack) {
            return Instruction(tilt > 0 ? .tiltDown : .tiltUp)
        }

        // Lowering the phone moves the subject up in the photo.
        let down = isCutOff ? box.top - target.top : box.center.y - target.center.y
        if fails(.height, by: down, rules.height, slack) {
            return Instruction(down > 0 ? .lowerPhone : .raisePhone)
        }
        return nil
    }

    mutating func copying(_ pose: Pose, body: Figure, slack: Double) -> Instruction? {
        let match = poseMatcher.compare(body, with: pose.body)
        if let worst = match.worst, fails(.pose, by: worst.error, rules.pose, slack) {
            return Instruction(worst.cue, limb: worst.limb)
        }
        guard let wanted = match.faceTurn, let turn = body.faceTurn,
              fails(.face, by: turn - wanted, rules.face, slack)
        else { return nil }
        if abs(wanted) < 15 { return Instruction(.faceCamera) }
        return Instruction(turn > wanted ? .lookLeft : .lookRight)
    }

    /// Soft light from the side flatters a face turned a little towards it. A pose has its
    /// own face direction, so this is only for shots without one.
    mutating func facingLight(_ body: Figure, slack: Double) -> Instruction? {
        guard let side = shot.lightSide, let turn = body.faceTurn else { return nil }
        let towardsLight = side == .right ? turn : -turn
        guard fails(.light, by: towardsLight - rules.lightTurn, rules.light, slack) else { return nil }
        if towardsLight > rules.lightTurn { return Instruction(.faceCamera) }
        return Instruction(side == .right ? .faceLightRight : .faceLightLeft)
    }

    /// A failing check must come back within the stricter exit tolerance to pass.
    private mutating func fails(_ check: Check, by error: Double, _ tolerance: Tolerance, _ slack: Double) -> Bool {
        let limit = failing.contains(check) ? tolerance.exit : tolerance.enter
        if abs(error) > limit * slack {
            failing.insert(check)
            return true
        }
        failing.remove(check)
        return false
    }

    /// Stays with the person already being guided. Otherwise picks the best match.
    mutating func subject(among bodies: [Figure], near target: Box) -> Figure? {
        let followed = lastSubjectBox.flatMap { last in
            bodies.max { $0.box.overlap(with: last) < $1.box.overlap(with: last) }
                .flatMap { $0.box.overlap(with: last) > 0.3 ? $0 : nil }
        }
        func mismatch(_ box: Box) -> Double {
            abs(box.center.x - target.center.x) + abs(box.center.y - target.center.y)
                + abs(box.height - target.height)
        }
        let body = followed ?? bodies.min { mismatch($0.box) < mismatch($1.box) }
        lastSubjectBox = body?.box
        return body
    }
}
