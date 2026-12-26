/// Turns what the phone senses into one instruction at a time. Feed it observations in
/// time order, and make a new one for each attempt at a shot.
public struct GuidanceEngine: Sendable {
    /// Pass no `scan` when the shot plan does not come from one. Aim is then skipped.
    public init(shot: ShotPlan, pose: Pose?, scan: ScanView?, rules: Rules) {}

    public mutating func update(_ observation: Observation) -> Guidance {
        Guidance(instruction: Instruction(.holdStill), isReady: false)
    }
}
