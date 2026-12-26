import Foundation

/// One photo worth taking.
public struct ShotPlan: Codable, Equatable, Sendable {
    public var title: String
    /// The part of the scan that becomes the photo.
    public var frameBox: Box
    /// The subject's place inside the final photo, or nil for a photo of the scene.
    public var subjectBox: Box?
    public var poseId: String?
    /// Degrees from level, positive when tilted up. Used only with a `subjectBox`.
    public var phonePitch: Double
    public var exposureBias: Double

    public init(
        title: String, frameBox: Box = .full, subjectBox: Box? = nil, poseId: String? = nil,
        phonePitch: Double = 0, exposureBias: Double = 0
    ) {
        self.title = title
        self.frameBox = frameBox
        self.subjectBox = subjectBox
        self.poseId = poseId
        self.phonePitch = phonePitch
        self.exposureBias = exposureBias
    }
}

/// How the phone was held when the scan was taken, and how much of the world it showed.
public struct ScanView: Codable, Equatable, Sendable {
    /// Degrees from level, positive when tilted up.
    public var pitch: Double
    public var horizontalFieldOfView: Double
    public var verticalFieldOfView: Double

    public init(pitch: Double, horizontalFieldOfView: Double, verticalFieldOfView: Double) {
        self.pitch = pitch
        self.horizontalFieldOfView = horizontalFieldOfView
        self.verticalFieldOfView = verticalFieldOfView
    }
}

/// What the phone senses at one moment.
public struct Reading: Codable, Equatable, Sendable {
    /// Seconds on any steady clock.
    public var time: Double
    /// Degrees turned sideways since the scan, positive to the right.
    public var turn: Double
    /// Degrees from level, positive when tilted up.
    public var pitch: Double
    public var bodies: [Figure]

    public init(time: Double, turn: Double, pitch: Double, bodies: [Figure]) {
        self.time = time
        self.turn = turn
        self.pitch = pitch
        self.bodies = bodies
    }
}
