import Foundation

/// Left and right are the person's own sides, not the photo's.
public enum BodyJoint: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case nose, leftEye, rightEye, leftEar, rightEar, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case root, leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

public enum Limb: String, Codable, CaseIterable, Sendable {
    case leftArm, rightArm, leftLeg, rightLeg

    /// From the body outwards.
    public var joints: [BodyJoint] {
        switch self {
        case .leftArm: [.leftShoulder, .leftElbow, .leftWrist]
        case .rightArm: [.rightShoulder, .rightElbow, .rightWrist]
        case .leftLeg: [.leftHip, .leftKnee, .leftAnkle]
        case .rightLeg: [.rightHip, .rightKnee, .rightAnkle]
        }
    }
}

/// One person as seen in the photo area. Joints that cannot be seen are missing.
public struct Figure: Codable, Equatable, Sendable {
    public var box: Box
    public var joints: [BodyJoint: PhotoPoint]

    public init(box: Box, joints: [BodyJoint: PhotoPoint]) {
        self.box = box
        self.joints = joints
    }

    /// The same body moved and resized to stand in `target`, keeping its shape.
    public func placed(in target: Box) -> Figure {
        let scale = target.isCutOff ? target.width / box.width : target.height / box.height
        // A cut-off body lines up at the head, because its feet are outside the photo.
        let top = target.isCutOff ? target.top : target.center.y - box.height * scale / 2
        func move(_ point: PhotoPoint) -> PhotoPoint {
            PhotoPoint(
                x: target.center.x + (point.x - box.center.x) * scale,
                y: top + (point.y - box.top) * scale
            )
        }
        let topLeft = move(PhotoPoint(x: box.left, y: box.top))
        let bottomRight = move(PhotoPoint(x: box.right, y: box.bottom))
        return Figure(
            box: Box(top: topLeft.y, left: topLeft.x, bottom: bottomRight.y, right: bottomRight.x),
            joints: joints.mapValues(move)
        )
    }

    /// The area the head fills, on the generous side. Nil when no part of the face is seen.
    /// Hides faces that a face detector misses.
    public var head: Box? {
        let face = [.nose, .leftEye, .rightEye, .leftEar, .rightEar].compactMap { (joint: BodyJoint) in joints[joint] }
        guard !face.isEmpty else { return nil }
        let count = Double(face.count)
        let center = PhotoPoint(x: face.map(\.x).reduce(0, +) / count, y: face.map(\.y).reduce(0, +) / count)

        func distance(_ a: PhotoPoint, _ b: PhotoPoint) -> Double { hypot((a.x - b.x) * photoWidthToHeight, a.y - b.y) }
        let faceSize = face.flatMap { a in face.map { distance(a, $0) } }.max() ?? 0
        var shoulders = 0.0
        if let left = joints[.leftShoulder], let right = joints[.rightShoulder] { shoulders = distance(left, right) }

        // Each measure fails in some view: height when the legs are cut off, shoulders from
        // the side, and face size from far away.
        let half = max(box.height * 0.16, shoulders * 0.9, faceSize * 2.5) / 2
        let halfAcross = half / photoWidthToHeight
        return Box(top: center.y - half, left: center.x - halfAcross, bottom: center.y + half, right: center.x + halfAcross)
    }

    /// The bend at `vertex` in degrees, 180 when straight.
    func angle(_ first: BodyJoint, _ vertex: BodyJoint, _ second: BodyJoint) -> Double? {
        guard let a = joints[first], let v = joints[vertex], let b = joints[second] else { return nil }
        let toA = atan2(a.y - v.y, (a.x - v.x) * photoWidthToHeight)
        let toB = atan2(b.y - v.y, (b.x - v.x) * photoWidthToHeight)
        let degrees = abs(toA - toB) * 180 / .pi
        return degrees > 180 ? 360 - degrees : degrees
    }

    /// How far the face is turned, in degrees. 0 faces the camera, positive faces the
    /// photo's right edge. Nil when the face cannot be seen.
    var faceTurn: Double? {
        guard let nose = joints[.nose] else { return nil }
        switch (joints[.leftEar], joints[.rightEar]) {
        case let (left?, right?):
            // On a round head the nose sticks out slightly further than the ears.
            let halfWidth = abs(left.x - right.x) / 2
            let offset = nose.x - (left.x + right.x) / 2
            return atan2(offset, halfWidth * 1.1) * 180 / .pi
        case let (ear?, nil), let (nil, ear?):
            return nose.x > ear.x ? 60 : -60
        case (nil, nil):
            return nil
        }
    }
}

/// A named body position to copy, kept where it stood in its own photo.
public struct Pose: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var body: Figure

    public init(id: String, name: String, body: Figure) {
        self.id = id
        self.name = name
        self.body = body
    }
}
