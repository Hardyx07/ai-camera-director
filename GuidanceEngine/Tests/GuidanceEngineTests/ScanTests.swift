import Foundation
import Testing
@testable import GuidanceEngine

@Suite struct ReadingShotPlans {
    private func plans(_ shots: String..., kind: PhotoKind = .person) throws -> [ShotPlan] {
        let json = "{\"shots\": [\(shots.joined(separator: ","))]}"
        let pose = Pose(id: "arm-up", name: "Arm up", body: Figure.standing().leftArmUp)
        return try ShotPlanReader.ideas(from: Data(json.utf8), kind: kind, poses: [pose]).shots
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

    @Test func readsTheCameraSettings() throws {
        let plan = try #require(try plans("""
        {"title": "Window seat", "why": "Soft light on one side of the face and a dark wall behind it all",
         "frameBox": [200, 100, 700, 600], "subjectBox": [150, 200, 1000, 700], "poseId": null, "phonePitch": 0,
         "exposureBias": 0, "warmth": 4, "freezesMotion": true, "blursBackground": true, "lightSide": "left"}
        """).first)
        #expect(plan.why == "Soft light on one side of the face and a dark wall")
        #expect(plan.warmth == 1)
        #expect(plan.freezesMotion)
        #expect(plan.blursBackground)
        #expect(plan.lightSide == .left)
    }

    @Test func dropsSettingsThatDoNotSuitTheShot() throws {
        func plan(subject: String, light: String, kind: PhotoKind = .person) throws -> ShotPlan {
            try #require(try plans("""
            {"title": "A", "frameBox": [200, 100, 700, 600], "subjectBox": \(subject), "blursBackground": true,
             "lightSide": "\(light)"}
            """, kind: kind).first)
        }
        // Feet in view: a blurred floor would look wrong.
        #expect(try plan(subject: "[150, 300, 900, 600]", light: "left").blursBackground == false)
        #expect(try plan(subject: "[150, 300, 900, 600]", light: "above").lightSide == nil)
        // Nobody to blur around or to turn.
        let scene = try plan(subject: "null", light: "left", kind: .scenery)
        #expect(!scene.blursBackground && scene.lightSide == nil)
    }

    @Test func leavesPeopleOutOfScenery() throws {
        let plan = try #require(try plans(shot(pose: "\"arm-up\""), kind: .scenery).first)
        #expect(plan.subjectBox == nil && plan.poseId == nil)
        #expect(plan.frameBox == Box(top: 200, left: 100, bottom: 700, right: 600))
    }

    @Test func wantsSomebodyInPhotosOfPeople() throws {
        #expect(try plans(shot(subject: "null"), shot(title: "Good")).map(\.title) == ["Good"])
        #expect(try plans(shot(subject: "null"), kind: .selfie).isEmpty)
    }

    /// At 50 cm the front camera sees about 75 cm from top to bottom, and a head is 24 cm.
    @Test func keepsSelfiesWithinArmsReach() throws {
        func head(_ subject: String) throws -> Box {
            let plan = try #require(try plans(shot(frame: "[200, 100, 700, 600]", subject: subject), kind: .selfie).first)
            #expect(plan.frameBox == .full)
            return try #require(plan.subjectBox)
        }
        // Too small and too large to reach, but centred where Gemini wanted them.
        let far = try head("[300, 400, 400, 500]")
        #expect(abs(far.height - 230) < 0.1 && abs(far.center.x - 450) < 0.1 && abs(far.center.y - 350) < 0.1)
        let near = try head("[100, 100, 900, 900]")
        #expect(abs(near.height - 420) < 0.1)
        // Pushed back inside the photo.
        let corner = try head("[0, 0, 300, 300]")
        #expect(corner.top >= 39 && corner.left >= 39)
        // 24 cm tall and 17 cm wide, where the photo is 3 wide and 4 tall.
        #expect(abs(corner.width * 3 / (corner.height * 4) - 17.0 / 24) < 0.02)
    }

    @Test func blursBehindSelfies() throws {
        let plan = try #require(try plans("""
        {"title": "A", "subjectBox": [200, 300, 500, 600], "blursBackground": true}
        """, kind: .selfie).first)
        #expect(plan.blursBackground)
    }

    @Test func readsTheReplyAndWhatToDo() throws {
        let json = """
        {"reply": "The steps are the best thing here.",
         "shots": [{"title": "Last step", "action": "Sit on the last step and look up at the window",
                    "frameBox": [200, 100, 700, 600], "subjectBox": [150, 300, 900, 600]}]}
        """
        let ideas = try ShotPlanReader.ideas(from: Data(json.utf8), kind: .person, poses: [])
        #expect(ideas.reply == "The steps are the best thing here.")
        #expect(ideas.shots.first?.action == "Sit on the last step and look up at the window")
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
            try ShotPlanReader.ideas(from: Data("Sorry, I cannot help.".utf8), kind: .person, poses: [])
        }
    }
}

@Suite struct TalkingToGemini {
    @Test func sendsOnePictureAndAsksGoogleNotToKeepIt() throws {
        let body = try Gemini.requestBody(
            model: Gemini.Model(name: "some-model", label: "Some", thinking: "low"),
            prompt: "Suggest \"good\" shots\n", schema: Data("{\"type\": \"object\"}".utf8), jpeg: Data([1, 2, 3])
        )
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["model"] as? String == "some-model")
        #expect(sent["store"] as? Bool == false)
        let input = try #require(sent["input"] as? [[String: Any]])
        #expect(input.map { $0["type"] as? String } == ["text", "image"])
        #expect(input[0]["text"] as? String == "Suggest \"good\" shots\n")
        #expect(input[1]["data"] as? String == "AQID")
        #expect((sent["generation_config"] as? [String: Any])?["thinking_level"] as? String == "low")
        #expect(input[1]["mime_type"] as? String == "image/jpeg")
        let format = try #require(sent["response_format"] as? [String: Any])
        #expect((format["schema"] as? [String: Any])?["type"] as? String == "object")
    }

    @Test func keepsTheOrderOfTheSchema() throws {
        let schema = try Data(contentsOf: Shared.folder.appending(path: "shot.schema.json"))
        let body = try Gemini.requestBody(
            model: Gemini.Model(name: "a", label: "A", thinking: "low"), prompt: "", schema: schema, jpeg: Data()
        )
        let text = String(decoding: body, as: UTF8.self)
        // The model looks at the scene before planning, and says why before drawing boxes.
        let places = try ["\"scene\"", "\"reply\"", "\"shots\"", "\"why\"", "\"frameBox\""].map {
            try #require(text.range(of: $0)).lowerBound
        }
        #expect(places == places.sorted())
    }

    @Test func triesTheChosenModelFirst() {
        let models = ["a", "b", "c"].map { Gemini.Model(name: $0, label: $0, thinking: "low") }
        let settings = Gemini.Settings(models: models, patience: 8, timeout: 20)
        #expect(settings.models(startingWith: "b").map(\.name) == ["b", "a", "c"])
        #expect(settings.models(startingWith: nil).map(\.name) == ["a", "b", "c"])
        #expect(settings.models(startingWith: "retired").map(\.name) == ["a", "b", "c"])
    }

    @Test func triesAnotherModelOnlyWhenThatCanHelp() {
        func helps(_ code: String) -> Bool { Gemini.Problem(code: code, message: "").isWorthAnotherModel }
        #expect(helps("quota_exceeded") && helps("service_unavailable") && helps("model_not_found"))
        #expect(helps("incomplete") && helps("http_503") && helps(Gemini.Problem.noIdeas))
        #expect(!helps("authentication") && !helps("invalid_request"))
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

@Suite struct WaitingForGemini {
    private static let models = ["a", "b", "c"].map { Gemini.Model(name: $0, label: $0, thinking: "low") }

    private actor Asked {
        private(set) var names: [String] = []
        func add(_ name: String) { names.append(name) }
    }

    /// Runs one scan. Each model answers with its own name, unless `behaviour` throws.
    private func run(
        patience: Duration, _ behaviour: @escaping @Sendable (String) async throws -> Void
    ) async -> (answer: Result<String, any Error>, asked: [String]) {
        let asked = Asked()
        do {
            let answer = try await Gemini.firstAnswer(from: Self.models, patience: patience) { model in
                await asked.add(model.name)
                try await behaviour(model.name)
                return model.name
            }
            return (.success(answer), await asked.names)
        } catch {
            return (.failure(error), await asked.names)
        }
    }

    @Test func asksOnlyOneModelWhenItIsQuick() async throws {
        let run = await run(patience: .seconds(20)) { _ in }
        #expect(try run.answer.get() == "a")
        #expect(run.asked == ["a"])
    }

    /// The reason scans used to fail: one slow model used up all the time.
    @Test func asksTheNextModelWhenTheFirstIsSlow() async throws {
        let start = ContinuousClock.now
        let run = await run(patience: .milliseconds(50)) { if $0 == "a" { try await Task.sleep(for: .seconds(20)) } }
        #expect(try run.answer.get() == "b")
        #expect(run.asked == ["a", "b"])
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func stillTakesALateAnswerFromTheFirst() async throws {
        let run = await run(patience: .milliseconds(50)) {
            try await Task.sleep(for: $0 == "a" ? .milliseconds(400) : .seconds(20))
        }
        #expect(try run.answer.get() == "a")
    }

    @Test func asksTheNextModelAtOnceAfterARefusal() async throws {
        let start = ContinuousClock.now
        let run = await run(patience: .seconds(20)) {
            if $0 != "c" { throw Gemini.Problem(code: "quota_exceeded", message: "") }
        }
        #expect(try run.answer.get() == "c")
        #expect(run.asked == ["a", "b", "c"])
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func stopsWhenNoModelCanHelp() async {
        let refused = Gemini.Problem(code: "authentication", message: "")
        let run = await run(patience: .seconds(20)) { _ in throw refused }
        #expect(run.asked == ["a"])
        #expect(throws: refused) { try run.answer.get() }
    }

    @Test func reportsTheProblemWhenEveryModelFails() async {
        let busy = Gemini.Problem(code: "unavailable", message: "")
        let run = await run(patience: .seconds(20)) { _ in throw busy }
        #expect(run.asked == ["a", "b", "c"])
        #expect(throws: busy) { try run.answer.get() }
    }
}

@Suite struct ScanFiles {
    @Test func promptIsCompletelyFilledIn() throws {
        for kind in PhotoKind.allCases {
            let prompt = try prompt(ShotRequest(kind: kind))
            #expect(prompt.contains("tilted -5 degrees"))
            #expect(prompt.contains("arm-up") == (kind == .person))
            #expect(!prompt.contains("{{"))
        }
    }

    private func prompt(_ request: ShotRequest) throws -> String {
        func text(_ file: String) throws -> String {
            try String(contentsOf: Shared.folder.appending(path: file), encoding: .utf8)
        }
        return try Gemini.prompt(
            template: text("prompt.md"), kind: text("prompt-\(request.kind.rawValue).md"), request: request,
            pitch: -4.6, poses: Shared.load([Pose].self, "poses.json")
        )
    }

    @Test func passesOnWishesAndTheShotsTheyAreAbout() throws {
        let long = String(repeating: "x", count: 900)
        let shown = [ShotPlan(title: "By the door", frameBox: Box(top: 10, left: 20, bottom: 510, right: 520))]
        let prompt = try prompt(ShotRequest(
            kind: .person, wishes: ["Me on\nthe stairs", "Closer, {{poses}}", long], shown: shown
        ))
        #expect(prompt.contains("1. Me on the stairs"))
        // Typed words are never filled in.
        #expect(prompt.contains("2. Closer, {{poses}}"))
        #expect(prompt.contains("By the door") && prompt.contains("[10,20,510,520]"))
        #expect(!prompt.contains(String(repeating: "x", count: 301)))
    }

    /// The schema is what Gemini fills in, so it must match what the app reads.
    @Test func schemaAsksForEveryFieldOfAShotPlan() throws {
        let data = try Data(contentsOf: Shared.folder.appending(path: "shot.schema.json"))
        let schema = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let shots = try #require((schema["properties"] as? [String: Any])?["shots"] as? [String: Any])
        let item = try #require(shots["items"] as? [String: Any])
        let example = try JSONEncoder().encode(ShotPlan(title: "A", subjectBox: .full, poseId: "b", lightSide: .left))
        let fields = try #require(try JSONSerialization.jsonObject(with: example) as? [String: Any])
        #expect(Set(try #require(item["required"] as? [String])) == Set(fields.keys))
        #expect(Set(try #require(item["properties"] as? [String: Any]).keys) == Set(fields.keys))
    }

    @Test func settingsNameModels() throws {
        let settings = try Shared.load(Gemini.Settings.self, "gemini.json")
        #expect(settings.models.count == 3)
        #expect(Set(settings.models.map(\.name)).count == 3)
        #expect(settings.patience * 2 < settings.timeout && settings.timeout <= 60)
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
