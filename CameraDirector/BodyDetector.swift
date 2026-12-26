import GuidanceEngine
import ImageIO
import Vision

/// Finds people and their joints in one picture.
enum BodyDetector {
    private static let minimumConfidence: Float = 0.3

    /// Works on a photo file, whichever way up it was saved.
    static func bodies(inPhoto data: Data) async throws -> [Figure] {
        guard let image = uprightImage(from: data, longestSide: 1600) else { throw CameraError.noPhotoData }
        return try bodies(with: VNImageRequestHandler(cgImage: image, orientation: .up))
    }

    static func bodies(with handler: VNImageRequestHandler) throws -> [Figure] {
        let poses = VNDetectHumanBodyPoseRequest()
        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        try handler.perform([poses, people])

        let outlines = (people.results ?? []).map { Box($0.boundingBox) }
        return try (poses.results ?? []).compactMap { person in
            let points = try person.recognizedPoints(.all)
            var joints: [BodyJoint: PhotoPoint] = [:]
            for (joint, name) in names {
                guard let point = points[name], point.confidence >= minimumConfidence else { continue }
                joints[joint] = PhotoPoint(point.location)
            }
            // Fewer joints than this is usually a false alarm.
            guard joints.count >= 5, let frame = Box(around: Array(joints.values)) else { return nil }

            // Joints stop at the eyes and ankles, so the outline adds the head and feet.
            let outline = outlines.max { $0.overlap(with: frame) < $1.overlap(with: frame) }
            if let outline, outline.overlap(with: frame) > 0.3 {
                return Figure(box: outline.including(frame), joints: joints)
            }
            return Figure(box: frame.padded, joints: joints)
        }
    }

    /// Every head whose face might be recognised. Two methods, because each misses some.
    static func heads(in picture: CGImage) throws -> [Box] {
        let handler = VNImageRequestHandler(cgImage: picture, orientation: .up)
        let faces = VNDetectFaceRectanglesRequest()
        try handler.perform([faces])
        // Face rectangles stop at the forehead and chin.
        let found = (faces.results ?? []).map {
            Box($0.boundingBox.insetBy(dx: -$0.boundingBox.width * 0.25, dy: -$0.boundingBox.height * 0.25))
        }
        return try found + bodies(with: handler).compactMap(\.head)
    }

    private static let names: [BodyJoint: VNHumanBodyPoseObservation.JointName] = [
        .nose: .nose, .leftEye: .leftEye, .rightEye: .rightEye, .leftEar: .leftEar, .rightEar: .rightEar,
        .neck: .neck, .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder,
        .leftElbow: .leftElbow, .rightElbow: .rightElbow, .leftWrist: .leftWrist, .rightWrist: .rightWrist,
        .root: .root, .leftHip: .leftHip, .rightHip: .rightHip, .leftKnee: .leftKnee, .rightKnee: .rightKnee,
        .leftAnkle: .leftAnkle, .rightAnkle: .rightAnkle,
    ]
}

/// Decodes a photo the right way up, small enough to analyse quickly.
func uprightImage(from data: Data, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ] as CFDictionary)
}

// Vision measures 0-1 from the bottom left corner.
private func thousandths(_ value: CGFloat) -> Double { (value * 10_000).rounded() / 10 }

private extension PhotoPoint {
    init(_ point: CGPoint) {
        self.init(x: thousandths(point.x), y: thousandths(1 - point.y))
    }
}

private extension Box {
    init(_ rect: CGRect) {
        self.init(
            top: thousandths(1 - rect.maxY), left: thousandths(rect.minX),
            bottom: thousandths(1 - rect.minY), right: thousandths(rect.maxX)
        )
    }

    init?(around points: [PhotoPoint]) {
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(),
              left < right, top < bottom
        else { return nil }
        self.init(top: top, left: left, bottom: bottom, right: right)
    }

    func including(_ other: Box) -> Box {
        Box(
            top: max(0, min(top, other.top)), left: max(0, min(left, other.left)),
            bottom: min(1000, max(bottom, other.bottom)), right: min(1000, max(right, other.right))
        )
    }

    var padded: Box {
        Box(
            top: max(0, top - height * 0.08), left: max(0, left - width * 0.1),
            bottom: min(1000, bottom + height * 0.05), right: min(1000, right + width * 0.1)
        )
    }
}
