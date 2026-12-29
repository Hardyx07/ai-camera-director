import Foundation

/// Reads the shot plans a model wrote. Repairs small mistakes and drops plans the app
/// could not guide anyone into.
public enum ShotPlanReader {
    /// Smaller frames would need so much zoom that the photo loses detail.
    static let smallestFrame = 400.0
    static let steepestPitch = 30.0

    /// Returns at most 3 plans. Throws only when the JSON as a whole cannot be read.
    public static func plans(from json: Data, poses: [Pose]) throws -> [ShotPlan] {
        let reply = try JSONDecoder().decode(Reply.self, from: json)
        return Array(reply.shots.compactMap { $0.draft?.plan(poses: poses) }.prefix(3))
    }

    private struct Reply: Decodable { let shots: [Entry] }

    /// Lets one unreadable plan fail without losing the others.
    private struct Entry: Decodable {
        let draft: Draft?
        init(from decoder: Decoder) throws { draft = try? Draft(from: decoder) }
    }

    private struct Draft: Decodable {
        let title: String
        let why: String?
        let frameBox: [Double]
        let subjectBox: [Double]?
        let poseId: String?
        let phonePitch: Double?
        let exposureBias: Double?
        let warmth: Double?
        let freezesMotion: Bool?
        let blursBackground: Bool?
        let lightSide: String?

        func plan(poses: [Pose]) -> ShotPlan? {
            let title = title.keepingWords(4)
            guard !title.isEmpty, let frame = Box(checking: frameBox, minimumSize: 50) else { return nil }

            var subject: Box?
            if let subjectBox {
                guard let box = Box(checking: subjectBox, minimumSize: 50), box.height >= 150 else { return nil }
                subject = box
            }
            let pose = poses.first { $0.id == poseId }
            let fits = subject.flatMap { place in pose.map { $0.body.placed(in: place).box.isInsidePhoto } } ?? false

            return ShotPlan(
                title: title,
                why: (why ?? "").keepingWords(12),
                frameBox: frame.asFrame,
                subjectBox: subject,
                poseId: fits ? poseId : nil,
                phonePitch: (phonePitch ?? 0).limited(to: steepestPitch),
                exposureBias: (exposureBias ?? 0).limited(to: 1),
                warmth: (warmth ?? 0).limited(to: 1),
                freezesMotion: freezesMotion ?? false,
                blursBackground: blursBackground == true && subject?.isCutOff == true,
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
    init?(checking values: [Double], minimumSize: Double) {
        guard values.count == 4 else { return nil }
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
}
