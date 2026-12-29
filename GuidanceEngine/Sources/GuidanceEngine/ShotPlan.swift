import Foundation

/// A side of the photo, not of the person in it.
public enum Side: String, Codable, Sendable { case left, right }

/// One photo worth taking.
public struct ShotPlan: Codable, Equatable, Sendable {
    public var title: String
    /// What makes the shot good, in a few words.
    public var why: String
    /// What people do that the app cannot check, such as leaning on a railing. May be empty.
    public var action: String
    /// The part of the scan that becomes the photo.
    public var frameBox: Box
    /// The subject's place inside the final photo, or nil for a photo of the scene. In a
    /// selfie it covers only the head, because the rest is always cut off.
    public var subjectBox: Box?
    public var poseId: String?
    /// Degrees from level, positive when tilted up. Used only with a `subjectBox`.
    public var phonePitch: Double
    /// 0 is normal, -1 is half as bright, 1 is twice as bright.
    public var exposureBias: Double
    /// 0 keeps the camera's colours, 1 is clearly warmer, -1 clearly cooler.
    public var warmth: Double
    /// Keeps movement sharp. The photo gets grainier in low light.
    public var freezesMotion: Bool
    /// Only for people the photo cuts off, because a blurred floor looks wrong around feet.
    public var blursBackground: Bool
    /// The side soft light comes from, when the subject should turn towards it.
    public var lightSide: Side?

    public init(
        title: String, why: String = "", action: String = "", frameBox: Box = .full, subjectBox: Box? = nil,
        poseId: String? = nil, phonePitch: Double = 0, exposureBias: Double = 0, warmth: Double = 0,
        freezesMotion: Bool = false, blursBackground: Bool = false, lightSide: Side? = nil
    ) {
        self.title = title
        self.why = why
        self.action = action
        self.frameBox = frameBox
        self.subjectBox = subjectBox
        self.poseId = poseId
        self.phonePitch = phonePitch
        self.exposureBias = exposureBias
        self.warmth = warmth
        self.freezesMotion = freezesMotion
        self.blursBackground = blursBackground
        self.lightSide = lightSide
    }

    /// The zoom that turns `frameBox` into the whole photo.
    public func zoom(scannedAt scanZoom: Double) -> Double { scanZoom * 1000 / frameBox.width }

    /// The same shot in the middle of a scan, at 1x.
    public func centered(inScanAt scanZoom: Double) -> ShotPlan {
        let half = min(scanZoom, 1) * 500
        var shot = self
        shot.frameBox = Box(top: 500 - half, left: 500 - half, bottom: 500 + half, right: 500 + half)
        return shot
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

    /// - Parameters:
    ///   - longSide: degrees the camera sees along the photo's long side at its widest.
    ///   - zoomFactor: the camera's own factor, 1 at its widest.
    public init(pitch: Double, longSide: Double, zoomFactor: Double) {
        let half = tan(longSide / 2 * .pi / 180) / zoomFactor
        self.init(
            pitch: pitch,
            horizontalFieldOfView: 2 * atan(half * photoWidthToHeight) * 180 / .pi,
            verticalFieldOfView: 2 * atan(half) * 180 / .pi
        )
    }

    /// Where to point the phone to centre a place in the scan. Exact for wide lenses,
    /// where simply adding angles would be several degrees off.
    func direction(of point: PhotoPoint) -> (turn: Double, pitch: Double) {
        let right = (point.x - 500) / 500 * tan(horizontalFieldOfView / 2 * .pi / 180)
        let up = (500 - point.y) / 500 * tan(verticalFieldOfView / 2 * .pi / 180)
        let tilt = pitch * .pi / 180
        let ahead = cos(tilt) - up * sin(tilt)
        let height = up * cos(tilt) + sin(tilt)
        return (
            atan2(right, ahead) * 180 / .pi,
            atan2(height, (right * right + ahead * ahead).squareRoot()) * 180 / .pi
        )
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
