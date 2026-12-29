import Foundation
@testable import GuidanceEngine

enum Shared {
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../shared").standardized

    static func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: folder.appending(path: name)))
    }
}

extension Rules {
    static func shared() throws -> Rules { try Shared.load(Rules.self, "rules.json") }
}

extension Box {
    /// Where the subject belongs in these tests.
    static let target = Box(top: 100, left: 350, bottom: 900, right: 650)

    func moved(x: Double = 0, y: Double = 0) -> Box {
        Box(top: top + y, left: left + x, bottom: bottom + y, right: right + x)
    }

    func scaled(_ factor: Double) -> Box {
        let halfWidth = width * factor / 2, halfHeight = height * factor / 2
        return Box(
            top: center.y - halfHeight, left: center.x - halfWidth,
            bottom: center.y + halfHeight, right: center.x + halfWidth
        )
    }
}

extension Figure {
    /// Someone standing straight, arms down, facing the camera.
    static func standing(in box: Box = .target) -> Figure {
        let places: [BodyJoint: (Double, Double)] = [
            .nose: (0.50, 0.07), .leftEar: (0.60, 0.07), .rightEar: (0.40, 0.07), .neck: (0.50, 0.17),
            .leftShoulder: (0.78, 0.19), .rightShoulder: (0.22, 0.19),
            .leftElbow: (0.86, 0.36), .rightElbow: (0.14, 0.36),
            .leftWrist: (0.90, 0.51), .rightWrist: (0.10, 0.51),
            .leftHip: (0.66, 0.52), .rightHip: (0.34, 0.52),
            .leftKnee: (0.66, 0.74), .rightKnee: (0.34, 0.74),
            .leftAnkle: (0.66, 0.95), .rightAnkle: (0.34, 0.95),
        ]
        return Figure(box: box, joints: places.mapValues {
            PhotoPoint(x: box.left + $0.0 * box.width, y: box.top + $0.1 * box.height)
        })
    }

    func with(_ changes: [BodyJoint: PhotoPoint]) -> Figure {
        Figure(box: box, joints: joints.merging(changes) { $1 })
    }

    /// The left arm held straight up beside the head.
    var leftArmUp: Figure {
        with([.leftElbow: PhotoPoint(x: 600, y: 150), .leftWrist: PhotoPoint(x: 605, y: 60)])
    }

    /// The same for the right arm.
    var rightArmUp: Figure {
        with([.rightElbow: PhotoPoint(x: 400, y: 150), .rightWrist: PhotoPoint(x: 395, y: 60)])
    }
}

/// Runs one attempt at a shot, ten readings a second.
struct Attempt {
    var engine: GuidanceEngine
    var time = 0.0

    init(
        subjectBox: Box? = .target, frameBox: Box = .full, pose: Figure? = nil,
        phonePitch: Double = 0, lightSide: Side? = nil, scan: ScanView? = nil
    ) throws {
        engine = GuidanceEngine(
            shot: ShotPlan(
                title: "Test", frameBox: frameBox, subjectBox: subjectBox, phonePitch: phonePitch, lightSide: lightSide
            ),
            pose: pose.map { Pose(id: "test", name: "Test", body: $0) },
            scan: scan,
            rules: try .shared()
        )
    }

    /// Holds one situation for a while and returns what was shown each tenth of a second.
    @discardableResult
    mutating func hold(
        _ bodies: Figure..., turn: Double = 0, pitch: Double = 0, seconds: Double = 2
    ) -> [Guidance] {
        (0..<Int((seconds * 10).rounded())).map { _ in
            defer { time += 0.1 }
            return engine.update(Reading(time: time, turn: turn, pitch: pitch, bodies: bodies))
        }
    }
}

extension [Guidance] {
    var cue: Cue? { last?.instruction.cue }
    var limb: Limb? { last?.instruction.limb }
    /// Each instruction once, in the order shown.
    var cues: [Cue] {
        reduce(into: []) { if $0.last != $1.instruction.cue { $0.append($1.instruction.cue) } }
    }
}
