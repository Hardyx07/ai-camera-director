import Foundation

/// Reads the shot plans a model wrote. Repairs small mistakes and drops plans the app
/// could not guide anyone into.
public enum ShotPlanReader {
    /// Smaller frames would need so much zoom that the photo loses detail.
    static let smallestFrame = 400.0
    static let steepestPitch = 30.0

    /// How tall a head is at arm's length, in thousandths of the photo.
    static let selfieHeads = 230.0...420.0

    /// Returns at most 3 shots. Throws only when the JSON as a whole cannot be read.
    public static func ideas(from json: Data, kind: PhotoKind, poses: [Pose]) throws -> Ideas {
        let answer = try JSONDecoder().decode(Answer.self, from: json)
        return Ideas(
            reply: (answer.reply ?? "").keepingWords(40),
            shots: Array(answer.shots.compactMap { $0.draft?.plan(kind: kind, poses: poses) }.prefix(3))
        )
    }

    private struct Answer: Decodable {
        let reply: String?
        let shots: [Entry]
    }

    /// Lets one unreadable plan fail without losing the others.
    private struct Entry: Decodable {
        let draft: Draft?
        init(from decoder: Decoder) throws { draft = try? Draft(from: decoder) }
    }

    private struct Draft: Decodable {
        let title: String
        let why: String?
        let action: String?
        let frameBox: [Double]?
        let subjectBox: [Double]?
        let poseId: String?
        let phonePitch: Double?
        let exposureBias: Double?
        let warmth: Double?
        let freezesMotion: Bool?
        let blursBackground: Bool?
        let lightSide: String?

        func plan(kind: PhotoKind, poses: [Pose]) -> ShotPlan? {
            let title = title.keepingWords(4)
            guard !title.isEmpty else { return nil }

            // The background of a selfie moves with the phone, so there is no part to choose.
            var frame = Box.full
            if kind != .selfie {
                guard let box = Box(checking: frameBox, minimumSize: 50) else { return nil }
                frame = box.asFrame
            }

            var subject: Box?
            if kind != .scenery {
                guard let box = Box(checking: subjectBox, minimumSize: 50) else { return nil }
                guard kind == .selfie || box.height >= 150 else { return nil }
                subject = kind == .selfie ? box.asSelfieHead : box
            }
            let pose = poses.first { $0.id == poseId }
            let fits = subject.flatMap { place in pose.map { $0.body.placed(in: place).box.isInsidePhoto } } ?? false

            return ShotPlan(
                title: title,
                why: (why ?? "").keepingWords(12),
                action: (action ?? "").keepingWords(16),
                frameBox: frame,
                subjectBox: subject,
                poseId: fits && kind == .person ? poseId : nil,
                phonePitch: (phonePitch ?? 0).limited(to: steepestPitch),
                exposureBias: (exposureBias ?? 0).limited(to: 1),
                warmth: (warmth ?? 0).limited(to: 1),
                freezesMotion: freezesMotion ?? false,
                blursBackground: blursBackground == true && (kind == .selfie || subject?.isCutOff == true),
                lightSide: subject == nil ? nil : lightSide.flatMap(Side.init)
            )
        }
    }
}

private extension String {
    func keepingWords(_ count: Int) -> String {
        split(whereSeparator: \.isWhitespace).prefix(count).joined(separator: " ")
    }
}

private extension Double {
    func limited(to size: Double) -> Double { Swift.min(Swift.max(self, -size), size) }
}

private extension Box {
    init?(checking values: [Double]?, minimumSize: Double) {
        guard let values, values.count == 4 else { return nil }
        let inside = values.map { min(max($0, 0), 1000) }
        self.init(top: inside[0], left: inside[1], bottom: inside[2], right: inside[3])
        guard width >= minimumSize, height >= minimumSize else { return nil }
    }

    /// The bottom may reach outside, because a shot can cut someone off at the waist.
    var isInsidePhoto: Bool { top >= -20 && left >= -20 && right <= 1020 }

    /// The nearest area with the photo's shape. Grows rather than cutting anything off.
    var asFrame: Box {
        let side = min(max(width, height, ShotPlanReader.smallestFrame), 1000)
        let left = min(max(center.x - side / 2, 0), 1000 - side)
        let top = min(max(center.y - side / 2, 0), 1000 - side)
        return Box(top: top, left: left, bottom: top + side, right: left + side)
    }

    /// The nearest place a head can have at arm's length. A head is about 0.7 times as wide
    /// as it is tall, and one step across the photo is shorter than one step down.
    var asSelfieHead: Box {
        let range = ShotPlanReader.selfieHeads
        let height = min(max(self.height, range.lowerBound), range.upperBound)
        let width = height * 0.7 / photoWidthToHeight
        let x = min(max(center.x, width / 2 + 40), 960 - width / 2)
        let y = min(max(center.y, height / 2 + 40), 960 - height / 2)
        return Box(top: y - height / 2, left: x - width / 2, bottom: y + height / 2, right: x + width / 2)
    }
}
