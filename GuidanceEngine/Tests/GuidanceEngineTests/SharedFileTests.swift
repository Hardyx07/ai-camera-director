import Testing
@testable import GuidanceEngine

@Suite struct SharedFiles {
    @Test func everyCueHasShortWords() throws {
        let words = try Shared.load([Cue: String].self, "instructions.json")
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
        let shots = try Shared.load([ShotPlan].self, "builtin-shots.json")
        let poses = try Shared.load([Pose].self, "poses.json")
        #expect(shots.count == 3)
        #expect(Set(poses.map(\.id)).count == poses.count)
        for shot in shots {
            #expect(shot.title.split(separator: " ").count <= 4)
            if let id = shot.poseId { #expect(poses.contains { $0.id == id }, "\(id)") }
        }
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
