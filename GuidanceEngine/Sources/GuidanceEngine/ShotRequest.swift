import Foundation

/// What the holder wants a photo of.
public enum PhotoKind: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case person, scenery, selfie
}

/// What the holder asks Gemini for.
public struct ShotRequest: Equatable, Sendable {
    public var kind: PhotoKind
    /// In the holder's own words, oldest first.
    public var wishes: [String]
    /// The shots a new wish may be about.
    public var shown: [ShotPlan]

    public init(kind: PhotoKind, wishes: [String] = [], shown: [ShotPlan] = []) {
        self.kind = kind
        self.wishes = wishes
        self.shown = shown
    }
}

/// What Gemini answers.
public struct Ideas: Equatable, Sendable {
    /// A sentence or two for the holder.
    public var reply: String
    public var shots: [ShotPlan]

    public init(reply: String, shots: [ShotPlan]) {
        self.reply = reply
        self.shots = shots
    }
}

/// Wishes to tap instead of typing. Lives in `shared/wishes.json`.
public struct WishIdeas: Codable, Sendable {
    /// Before a scan.
    public let first: [PhotoKind: [String]]
    /// For changing the shots on screen.
    public let changes: [String]
}
