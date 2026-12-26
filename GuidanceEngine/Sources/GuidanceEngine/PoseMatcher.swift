/// Compares a body with a pose or its mirror image, whichever is closer.
struct PoseMatcher: Sendable {
    struct Mismatch {
        let cue: Cue
        let limb: Limb
        /// Degrees.
        let error: Double
    }

    struct Match {
        /// The joint that is furthest off, or nil when no joint can be compared.
        let worst: Mismatch?
        /// Where the face should point for the side being matched.
        let faceTurn: Double?
    }

    private var isMirrored = false

    /// One bend to compare, and what to say when it is too small or too large.
    private struct Bend {
        let outer: BodyJoint, vertex: BodyJoint, inner: BodyJoint
        let limb: Limb
        let tooSmall: Cue, tooLarge: Cue
    }

    private static let bends: [Bend] = [
        Bend(outer: .leftElbow, vertex: .leftShoulder, inner: .leftHip, limb: .leftArm, tooSmall: .raiseArm, tooLarge: .lowerArm),
        Bend(outer: .rightElbow, vertex: .rightShoulder, inner: .rightHip, limb: .rightArm, tooSmall: .raiseArm, tooLarge: .lowerArm),
        Bend(outer: .leftWrist, vertex: .leftElbow, inner: .leftShoulder, limb: .leftArm, tooSmall: .straightenArm, tooLarge: .bendArm),
        Bend(outer: .rightWrist, vertex: .rightElbow, inner: .rightShoulder, limb: .rightArm, tooSmall: .straightenArm, tooLarge: .bendArm),
        Bend(outer: .leftKnee, vertex: .leftHip, inner: .leftShoulder, limb: .leftLeg, tooSmall: .lowerLeg, tooLarge: .raiseLeg),
        Bend(outer: .rightKnee, vertex: .rightHip, inner: .rightShoulder, limb: .rightLeg, tooSmall: .lowerLeg, tooLarge: .raiseLeg),
        Bend(outer: .leftAnkle, vertex: .leftKnee, inner: .leftHip, limb: .leftLeg, tooSmall: .straightenLeg, tooLarge: .bendKnee),
        Bend(outer: .rightAnkle, vertex: .rightKnee, inner: .rightHip, limb: .rightLeg, tooSmall: .straightenLeg, tooLarge: .bendKnee),
    ]

    mutating func compare(_ body: Figure, with pose: Figure) -> Match {
        let same = Self.mismatches(body, pose)
        let mirroredPose = pose.mirrored
        let mirrored = Self.mismatches(body, mirroredPose)

        // Changing sides halfway would reverse the instructions, so it takes a clear win.
        let sameTotal = same.reduce(0) { $0 + $1.error }
        let mirroredTotal = mirrored.reduce(0) { $0 + $1.error }
        isMirrored = isMirrored ? mirroredTotal <= sameTotal * 1.25 : mirroredTotal * 1.25 < sameTotal

        return Match(
            worst: (isMirrored ? mirrored : same).max { $0.error < $1.error },
            faceTurn: (isMirrored ? mirroredPose : pose).faceTurn
        )
    }

    private static func mismatches(_ body: Figure, _ pose: Figure) -> [Mismatch] {
        bends.compactMap { bend in
            guard let actual = body.angle(bend.outer, bend.vertex, bend.inner),
                  let wanted = pose.angle(bend.outer, bend.vertex, bend.inner)
            else { return nil }
            return Mismatch(
                cue: actual < wanted ? bend.tooSmall : bend.tooLarge,
                limb: bend.limb,
                error: abs(actual - wanted)
            )
        }
    }
}

private extension BodyJoint {
    var mirrored: BodyJoint {
        if rawValue.hasPrefix("left") { return BodyJoint(rawValue: "right" + rawValue.dropFirst(4))! }
        if rawValue.hasPrefix("right") { return BodyJoint(rawValue: "left" + rawValue.dropFirst(5))! }
        return self
    }
}

private extension Figure {
    var mirrored: Figure {
        Figure(
            box: Box(top: box.top, left: 1000 - box.right, bottom: box.bottom, right: 1000 - box.left),
            joints: Dictionary(uniqueKeysWithValues: joints.map {
                ($0.mirrored, PhotoPoint(x: 1000 - $1.x, y: $1.y))
            })
        )
    }
}
