import Testing
@testable import GuidanceEngine

@Suite struct SharedFiles {
    @Test(arguments: ["instructions.json", "instructions-selfie.json"])
    func everyCueHasShortWords(file: String) throws {
        let words = try Shared.load([Cue: String].self, file)
        for cue in Cue.allCases {
            let text = try #require(words[cue], "\(cue) has no words")
            let spoken = text.replacing("Tell them: ", with: "")
            #expect(spoken.split(separator: " ").count <= 4, "\(text)")
            if text.hasPrefix("Tell them:") {
                #expect(!spoken.contains("left") && !spoken.contains("right"), "\(text)")
            }
        }
    }

    @Test func builtInShotsUseKnownPoses() throws {
        let shots = try Shared.load([PhotoKind: [ShotPlan]].self, "builtin-shots.json")
        let poses = try Shared.load([Pose].self, "poses.json")
        // Scenery has none, because a shot without a scan cannot know the scene.
        #expect(Set(shots.keys) == [.person, .selfie])
        #expect(Set(poses.map(\.id)).count == poses.count)
        for shot in shots.values.joined() {
            #expect(shot.title.split(separator: " ").count <= 4)
            if let id = shot.poseId { #expect(poses.contains { $0.id == id }, "\(id)") }
        }
    }

    /// Built-in selfies must be as reachable as Gemini's.
    @Test func builtInSelfiesAreWithinArmsReach() throws {
        let shots = try Shared.load([PhotoKind: [ShotPlan]].self, "builtin-shots.json")
        for shot in try #require(shots[.selfie]) {
            let head = try #require(shot.subjectBox)
            #expect(ShotPlanReader.selfieHeads.contains(head.height), "\(shot.title)")
        }
    }

    @Test func suggestsWishesForEveryKind() throws {
        let wishes = try Shared.load(WishIdeas.self, "wishes.json")
        for kind in PhotoKind.allCases { #expect(wishes.first[kind]?.isEmpty == false, "\(kind)") }
        #expect(!wishes.changes.isEmpty)
    }

    @Test func rulesLeaveRoomBetweenEnterAndExit() throws {
        let rules = try Rules.shared()
        for tolerance in [rules.aim, rules.distance, rules.position, rules.pitch, rules.height, rules.pose, rules.face, rules.light] {
            #expect(tolerance.exit < tolerance.enter)
        }
    }
}

@Suite struct PhotoSharpness {
    @Test func prefersCrispEdgesOverSoftOnes() {
        // The same black-to-white edge, sudden in one picture and gradual in the other.
        let crisp = (0..<8).flatMap { _ in [0, 0, 0, 0, 255, 255, 255, 255] as [UInt8] }
        let soft = (0..<8).flatMap { _ in [0, 36, 73, 109, 146, 182, 219, 255] as [UInt8] }
        #expect(sharpness(of: crisp, width: 8) > sharpness(of: soft, width: 8) * 5)
    }
}
