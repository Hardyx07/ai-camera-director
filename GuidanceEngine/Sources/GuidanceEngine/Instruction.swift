/// Everything the app can say. The words live in `shared/instructions.json`.
/// "Left" and "right" are the photo's sides.
public enum Cue: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    // For the holder
    case turnLeft, turnRight, tiltUp, tiltDown
    case stepBack, stepCloser, raisePhone, lowerPhone
    case holdStill
    // For the subject
    case stepIn, moveLeft, moveRight
    case raiseArm, lowerArm, bendArm, straightenArm
    case raiseLeg, lowerLeg, bendKnee, straightenLeg
    case faceCamera, lookLeft, lookRight
    case faceLightLeft, faceLightRight
}

public struct Instruction: Equatable, Sendable {
    public let cue: Cue
    /// The subject's limb to highlight, when the cue is about one.
    public let limb: Limb?

    public init(_ cue: Cue, limb: Limb? = nil) {
        self.cue = cue
        self.limb = limb
    }
}

public struct Guidance: Equatable, Sendable {
    /// The one instruction to show now.
    public let instruction: Instruction
    /// The person being guided, when the shot has a subject and they are in view.
    public let subject: Figure?
    /// True once every check has passed for long enough to take the photo.
    public let isReady: Bool
}
