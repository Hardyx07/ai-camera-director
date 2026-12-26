import Foundation
import Testing
@testable import GuidanceEngine

@Suite struct ReadingShotPlans {
    private func plans(_ shots: String...) throws -> [ShotPlan] {
        let json = "{\"shots\": [\(shots.joined(separator: ","))]}"
        let pose = Pose(id: "arm-up", name: "Arm up", body: Figure.standing().leftArmUp)
        return try ShotPlanReader.plans(from: Data(json.utf8), poses: [pose])
    }

    private func shot(
        title: String = "By the window", frame: String = "[200, 100, 700, 600]",
        subject: String = "[150, 300, 900, 600]", pose: String = "null",
        pitch: String = "5", exposure: String = "0.5"
    ) -> String {
        """
        {"title": "\(title)", "frameBox": \(frame), "subjectBox": \(subject), "poseId": \(pose),
         "phonePitch": \(pitch), "exposureBias": \(exposure)}
        """
    }

    @Test func keepsAGoodPlanAsItIs() throws {
        #expect(try plans(shot(pose: "\"arm-up\"")) == [ShotPlan(
            title: "By the window",
            frameBox: Box(top: 200, left: 100, bottom: 700, right: 600),
            subjectBox: Box(top: 150, left: 300, bottom: 900, right: 600),
            poseId: "arm-up", phonePitch: 5, exposureBias: 0.5
        )])
    }

    @Test func givesTheFrameThePhotosShape() throws {
        // 600 tall and 300 wide around (500, 400) becomes 600 by 600.
        let tall = try plans(shot(frame: "[100, 350, 700, 650]"))
        #expect(tall.first?.frameBox == Box(top: 100, left: 200, bottom: 700, right: 800))
        // Beside the edge it slides back inside instead of shrinking.
        let edge = try plans(shot(frame: "[0, 800, 500, 1000]"))
        #expect(edge.first?.frameBox == Box(top: 0, left: 500, bottom: 500, right: 1000))
    }

    @Test func widensAFrameThatNeedsTooMuchZoom() throws {
        let tight = try plans(shot(frame: "[400, 400, 600, 600]"))
        #expect(tight.first?.frameBox == Box(top: 300, left: 300, bottom: 700, right: 700))
    }

    @Test func dropsPosesItCannotUse() throws {
        #expect(try plans(shot(pose: "\"handstand\"")).first?.poseId == nil)
        let scene = try plans(shot(subject: "null", pose: "\"arm-up\""))
        #expect(scene.count == 1)
        #expect(scene.first?.subjectBox == nil)
        #expect(scene.first?.poseId == nil)
        // Too close to the edge for this pose, which needs about 280 across.
        let edge = try plans(shot(subject: "[150, 0, 900, 200]", pose: "\"arm-up\""))
        #expect(edge.count == 1)
        #expect(edge.first?.poseId == nil)
    }

    @Test func limitsWordsTiltAndExposure() throws {
        let plan = try #require(try plans(shot(title: "A very long shot title", pitch: "-80", exposure: "3")).first)
        #expect(plan.title == "A very long shot")
        #expect(plan.phonePitch == -30)
        #expect(plan.exposureBias == 1)
    }

    @Test func dropsOnlyTheBrokenPlans() throws {
        let broken = [
            shot(frame: "[1, 2, 3]"),
            shot(frame: "[700, 100, 200, 600]"),
            shot(subject: "[500, 500, 510, 510]"),
            shot(title: "  "),
            "{\"title\": 7}",
        ]
        for plan in broken {
            #expect(try plans(plan, shot(title: "Good")).map(\.title) == ["Good"], "\(plan)")
        }
    }

    @Test func returnsAtMostThree() throws {
        #expect(try plans(shot(), shot(), shot(), shot()).count == 3)
    }

    @Test func rejectsAnAnswerThatIsNotPlans() {
        #expect(throws: (any Error).self) {
            try ShotPlanReader.plans(from: Data("Sorry, I cannot help.".utf8), poses: [])
        }
    }
}

@Suite struct TalkingToGemini {
    private let settings = Gemini.Settings(model: "some-model", timeout: 8)

    @Test func sendsOnePictureAndAsksGoogleNotToKeepIt() throws {
        let body = try Gemini.requestBody(
            settings: settings, prompt: "Suggest shots", schema: Data("{\"type\": \"object\"}".utf8), jpeg: Data([1, 2, 3])
        )
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["model"] as? String == "some-model")
        #expect(sent["store"] as? Bool == false)
        let input = try #require(sent["input"] as? [[String: Any]])
        #expect(input.map { $0["type"] as? String } == ["text", "image"])
        #expect(input[1]["data"] as? String == "AQID")
        #expect(input[1]["mime_type"] as? String == "image/jpeg")
        let format = try #require(sent["response_format"] as? [String: Any])
        #expect((format["schema"] as? [String: Any])?["type"] as? String == "object")
    }

    /// The reply shape from Google's reference, with a thought before the answer.
    @Test func findsTheAnswerInTheReply() throws {
        let reply = """
        {"id": "v1_abc", "object": "interaction", "status": "completed", "model": "some-model",
         "steps": [{"type": "thought", "signature": "x"},
                   {"type": "model_output", "content": [{"type": "text", "text": "{\\"shots\\": []}"}]}],
         "usage": {"total_tokens": 79}}
        """
        #expect(try Gemini.answer(in: Data(reply.utf8)) == Data("{\"shots\": []}".utf8))
    }

    @Test func refusesAnUnfinishedAnswer() {
        let reply = "{\"status\": \"incomplete\", \"steps\": []}"
        #expect(throws: Gemini.Problem(code: "incomplete", message: "The answer was not finished")) {
            try Gemini.answer(in: Data(reply.utf8))
        }
    }

    @Test func readsGooglesErrors() {
        let reply = "{\"error\": {\"code\": \"quota_exceeded\", \"message\": \"Daily quota\"}}"
        #expect(Gemini.problem(in: Data(reply.utf8)) == Gemini.Problem(code: "quota_exceeded", message: "Daily quota"))
        #expect(Gemini.problem(in: Data("<html>".utf8)) == nil)
    }

    /// Copied from Google's real reply to a made-up key on 2026-12-26.
    @Test func recognisesARefusedKey() {
        let reply = """
        [{"error": {"code": 400, "message": "API key not valid. Please pass a valid API key.",
                    "status": "INVALID_ARGUMENT", "details": []}}]
        """
        #expect(Gemini.problem(in: Data(reply.utf8))?.cause == .key)
    }

    @Test func tellsProblemsApart() {
        let causes = ["authentication", "quota_exceeded", "service_unavailable", "invalid_request"].map {
            Gemini.Problem(code: $0, message: "").cause
        }
        #expect(causes == [.key, .limit, .busy, .other])
    }
}

@Suite struct ScanFiles {
    @Test func promptIsCompletelyFilledIn() throws {
        let template = try String(contentsOf: Shared.folder.appending(path: "prompt.md"), encoding: .utf8)
        let poses = try Shared.load([Pose].self, "poses.json")
        let prompt = Gemini.prompt(template: template, pitch: -4.6, poses: poses)
        #expect(prompt.contains("tilted -5 degrees"))
        #expect(prompt.contains("arm-up"))
        #expect(!prompt.contains("{{"))
    }

    /// The schema is what Gemini fills in, so it must match what the app reads.
    @Test func schemaAsksForEveryFieldOfAShotPlan() throws {
        let data = try Data(contentsOf: Shared.folder.appending(path: "shot.schema.json"))
        let schema = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let shots = try #require((schema["properties"] as? [String: Any])?["shots"] as? [String: Any])
        let item = try #require(shots["items"] as? [String: Any])
        let example = try JSONEncoder().encode(ShotPlan(title: "A", subjectBox: .full, poseId: "b"))
        let fields = try #require(try JSONSerialization.jsonObject(with: example) as? [String: Any])
        #expect(Set(try #require(item["required"] as? [String])) == Set(fields.keys))
        #expect(Set(try #require(item["properties"] as? [String: Any]).keys) == Set(fields.keys))
    }

    @Test func settingsNameAModel() throws {
        let settings = try Shared.load(Gemini.Settings.self, "gemini.json")
        #expect(!settings.model.isEmpty)
        #expect(settings.timeout == 8)
    }
}

@Suite struct ScanGeometry {
    @Test func worksOutZoomFromTheFrame() {
        let half = ShotPlan(title: "A", frameBox: Box(top: 0, left: 0, bottom: 500, right: 500))
        #expect(half.zoom(scannedAt: 0.5) == 1)
        #expect(half.zoom(scannedAt: 1) == 2)
        #expect(ShotPlan(title: "A").centered(inScanAt: 0.5).frameBox == Box(top: 250, left: 250, bottom: 750, right: 750))
        #expect(ShotPlan(title: "A").centered(inScanAt: 1).frameBox == .full)
    }

    @Test func worksOutTheFieldOfView() {
        // tan(45) = 1 tall, so 0.75 wide: 2 x atan(0.75) = 73.7 degrees.
        let wide = ScanView(pitch: 0, longSide: 90, zoomFactor: 1)
        #expect(abs(wide.verticalFieldOfView - 90) < 0.1)
        #expect(abs(wide.horizontalFieldOfView - 73.7) < 0.1)
        // At 2x everything is half as large: 2 x atan(0.5) = 53.1 degrees.
        #expect(abs(ScanView(pitch: 0, longSide: 90, zoomFactor: 2).verticalFieldOfView - 53.1) < 0.1)
    }

    /// Looking 45 degrees up, the bottom edge of a 90 degree view is the horizon.
    @Test func pointsCorrectlyWhenTheScanWasTilted() {
        let view = ScanView(pitch: 45, horizontalFieldOfView: 90, verticalFieldOfView: 90)
        let bottom = view.direction(of: PhotoPoint(x: 500, y: 1000))
        #expect(abs(bottom.pitch) < 0.1 && abs(bottom.turn) < 0.1)
        // Its bottom right corner is on the horizon too: atan(1 / 1.414) = 35.3 degrees.
        let corner = view.direction(of: PhotoPoint(x: 1000, y: 1000))
        #expect(abs(corner.pitch) < 0.1 && abs(corner.turn - 35.3) < 0.1)
    }
}

@Suite struct HidingHeads {
    /// Someone 800 tall has a head of about 800 / 7.5 = 107, so it ends near 207.
    @Test func coversTheHeadOfAWholeBody() throws {
        let head = try #require(Figure.standing().head)
        #expect(head.top <= 100 && head.bottom >= 207)
        #expect(head.left <= 460 && head.right >= 540)
        #expect(head.height < 200)
    }

    /// From nose to ear is about 11 cm and a head is about 23 cm tall.
    @Test func coversAHeadCloseUpFromTheSide() throws {
        let figure = Figure(box: .full, joints: [.nose: PhotoPoint(x: 600, y: 400), .leftEar: PhotoPoint(x: 450, y: 400)])
        let head = try #require(figure.head)
        #expect(head.height >= 112 * 23 / 11)
        #expect(head.right > 600 && head.left < 450)
    }

    @Test func leavesAHiddenFaceAlone() {
        var figure = Figure.standing()
        for joint in [BodyJoint.nose, .leftEar, .rightEar] { figure.joints[joint] = nil }
        #expect(figure.head == nil)
    }
}
