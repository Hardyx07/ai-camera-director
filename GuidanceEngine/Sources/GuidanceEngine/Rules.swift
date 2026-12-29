/// A check starts failing beyond `enter` and passes again only within `exit`.
public struct Tolerance: Codable, Equatable, Sendable {
    public var enter: Double
    public var exit: Double

    public init(enter: Double, exit: Double) {
        self.enter = enter
        self.exit = exit
    }
}

/// Every threshold the engine uses. Lives in `shared/rules.json`.
public struct Rules: Codable, Equatable, Sendable {
    /// Seconds a new instruction must stay true before it replaces the old one.
    public var changeDelay: Double
    /// Seconds each instruction stays up at least.
    public var minimumDisplay: Double
    /// Seconds every check must pass before the photo is taken.
    public var readyDelay: Double
    /// Seconds of guiding after which tolerances grow by `relaxFactor`.
    public var relaxAfter: Double
    public var relaxFactor: Double

    /// Degrees.
    public var aim: Tolerance
    /// Fraction of the wanted size.
    public var distance: Tolerance
    /// Thousandths of the photo's width.
    public var position: Tolerance
    /// Degrees.
    public var pitch: Tolerance
    /// Thousandths of the photo's height.
    public var height: Tolerance
    /// Degrees.
    public var pose: Tolerance
    /// Degrees.
    public var face: Tolerance
    /// Degrees from `lightTurn`.
    public var light: Tolerance
    /// How far a face should turn towards light from the side, in degrees.
    public var lightTurn: Double
}
