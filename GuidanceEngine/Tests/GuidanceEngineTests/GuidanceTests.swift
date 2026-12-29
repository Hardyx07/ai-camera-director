import Testing
@testable import GuidanceEngine

/// Half the scan's width is 45 degrees to each side, which keeps the numbers checkable by hand.
private let wideScan = ScanView(pitch: 10, horizontalFieldOfView: 90, verticalFieldOfView: 90)

@Suite struct Aim {
    /// The frame's centre is halfway to the right edge: atan(0.5) = 26.6 degrees.
    private let frame = Box(top: 250, left: 500, bottom: 750, right: 1000)

    @Test func turnsTowardsTheFrameThenStops() throws {
        var attempt = try Attempt(subjectBox: nil, frameBox: frame, scan: wideScan)
        #expect(attempt.hold(turn: 0, pitch: 10).cue == .turnRight)
        #expect(attempt.hold(turn: 26.6, pitch: 10).cue == .holdStill)
        #expect(attempt.hold(turn: 45, pitch: 10).cue == .turnLeft)
    }

    @Test func alsoControlsTiltWhenThereIsNoSubject() throws {
        var attempt = try Attempt(
            subjectBox: nil, frameBox: Box(top: 0, left: 250, bottom: 500, right: 750), scan: wideScan
        )
        #expect(attempt.hold(pitch: 10).cue == .tiltUp)
        #expect(attempt.hold(pitch: 36.6).cue == .holdStill)
    }

    @Test func leavesTiltToPhonePitchWhenThereIsASubject() throws {
        var attempt = try Attempt(
            frameBox: Box(top: 0, left: 250, bottom: 500, right: 750), phonePitch: -5, scan: wideScan
        )
        #expect(attempt.hold(.standing(), pitch: -5).cues == [.holdStill])
    }

    @Test func isSkippedWithoutAScan() throws {
        var attempt = try Attempt(subjectBox: nil, frameBox: frame)
        #expect(attempt.hold(turn: 90, pitch: 40).cues == [.holdStill])
    }

    @Test func comesBeforeTheSubject() throws {
        var attempt = try Attempt(frameBox: frame, scan: wideScan)
        #expect(attempt.hold(.standing(in: Box.target.scaled(0.5))).cue == .turnRight)
    }
}

@Suite struct SubjectPlacement {
    @Test func asksForAMissingSubject() throws {
        var attempt = try Attempt()
        #expect(attempt.hold().cue == .stepIn)
    }

    @Test func fixesDistance() throws {
        var attempt = try Attempt()
        #expect(attempt.hold(.standing(in: Box.target.scaled(0.6))).cue == .stepCloser)
        #expect(attempt.hold(.standing()).cue == .holdStill)
        #expect(attempt.hold(.standing(in: Box.target.scaled(1.22))).cue == .stepBack)
    }

    /// Right distance, but the phone is tilted so the feet are cut off. Stepping back would be wrong.
    @Test func doesNotMistakeACutOffBodyForAWrongDistance() throws {
        var attempt = try Attempt()
        let low = Box(top: 400, left: 350, bottom: 1000, right: 650)
        #expect(attempt.hold(.standing(in: low), pitch: 20).cue == .tiltDown)
    }

    @Test func movesTheSubjectAcrossThePhoto() throws {
        var attempt = try Attempt()
        #expect(attempt.hold(.standing(in: Box.target.moved(x: -200))).cue == .moveRight)
        #expect(attempt.hold(.standing(in: Box.target.moved(x: 200))).cue == .moveLeft)
    }

    @Test func fixesTiltThenPhoneHeight() throws {
        var attempt = try Attempt(phonePitch: -10)
        #expect(attempt.hold(.standing(), pitch: 5).cue == .tiltDown)
        #expect(attempt.hold(.standing(), pitch: -25).cue == .tiltUp)
        #expect(attempt.hold(.standing(in: Box(top: 220, left: 350, bottom: 980, right: 650)), pitch: -10).cue == .lowerPhone)
        #expect(attempt.hold(.standing(in: Box(top: 20, left: 350, bottom: 780, right: 650)), pitch: -10).cue == .raisePhone)
    }

    @Test func fixesDistanceBeforePosition() throws {
        var attempt = try Attempt()
        #expect(attempt.hold(.standing(in: Box.target.scaled(0.6).moved(x: 250))).cue == .stepCloser)
    }

    @Test func ignoresOtherPeople() throws {
        var attempt = try Attempt()
        let passerBy = Figure.standing(in: Box(top: 300, left: 20, bottom: 700, right: 170))
        let shown = attempt.hold(passerBy, .standing())
        #expect(shown.cues == [.holdStill])
        #expect(shown.last?.subject == .standing())
    }
}

@Suite struct PoseMatching {
    @Test func namesTheLimbToMove() throws {
        var attempt = try Attempt(pose: .standing().leftArmUp)
        let shown = attempt.hold(.standing())
        #expect(shown.cue == .raiseArm)
        #expect(shown.limb != nil)
    }

    @Test func acceptsThePoseAndItsMirrorImage() throws {
        var same = try Attempt(pose: .standing().leftArmUp)
        #expect(same.hold(.standing().leftArmUp).cue == .holdStill)
        var mirrored = try Attempt(pose: .standing().leftArmUp)
        #expect(mirrored.hold(.standing().rightArmUp).cue == .holdStill)
    }

    @Test func lowersAnArmThatShouldBeDown() throws {
        var attempt = try Attempt(pose: .standing())
        let shown = attempt.hold(.standing().rightArmUp)
        #expect(shown.cue == .lowerArm)
        #expect(shown.limb == .rightArm)
    }

    @Test func ignoresJointsThatCannotBeSeen() throws {
        var attempt = try Attempt(pose: .standing().leftArmUp)
        var body = Figure.standing()
        for limb in [Limb.leftArm, .rightArm] { for joint in limb.joints { body.joints[joint] = nil } }
        #expect(attempt.hold(body).cue == .holdStill)
    }

    @Test func fixesTheFaceLast() throws {
        let towardsLeft: [BodyJoint: PhotoPoint] = [.nose: PhotoPoint(x: 470, y: 156)]
        let towardsRight: [BodyJoint: PhotoPoint] = [.nose: PhotoPoint(x: 530, y: 156)]
        var facing = try Attempt(pose: .standing())
        #expect(facing.hold(.standing().with(towardsRight)).cue == .faceCamera)

        // One raised arm settles which way round the pose is.
        var turned = try Attempt(pose: .standing().leftArmUp.with(towardsLeft))
        #expect(turned.hold(.standing().leftArmUp).cue == .lookLeft)
        var mirrored = try Attempt(pose: .standing().leftArmUp.with(towardsLeft))
        #expect(mirrored.hold(.standing().rightArmUp).cue == .lookRight)
    }
}

@Suite struct PoseOutline {
    private let pose = Figure(
        box: Box(top: 100, left: 300, bottom: 900, right: 500),
        joints: [.nose: PhotoPoint(x: 400, y: 150), .leftAnkle: PhotoPoint(x: 420, y: 860)]
    )

    @Test func fillsTheHeightOfAWholeBody() {
        let placed = pose.placed(in: Box(top: 300, left: 600, bottom: 700, right: 800))
        #expect(placed.box == Box(top: 300, left: 650, bottom: 700, right: 750))
        #expect(placed.joints[.nose] == PhotoPoint(x: 700, y: 325))
    }

    @Test func fillsTheWidthWhenThePhotoCutsTheLegsOff() {
        let placed = pose.placed(in: Box(top: 200, left: 300, bottom: 1000, right: 700))
        #expect(placed.joints[.nose] == PhotoPoint(x: 500, y: 300))
        #expect(placed.joints[.leftAnkle] == PhotoPoint(x: 540, y: 1720))
    }
}

@Suite struct Steadiness {
    private let tooFar = Figure.standing(in: Box.target.scaled(0.6))

    @Test func ignoresChangesShorterThanTheDelay() throws {
        var attempt = try Attempt()
        attempt.hold(.standing(), seconds: 3)
        var shown = attempt.hold(tooFar, seconds: 0.3)
        shown += attempt.hold(.standing(), seconds: 1)
        #expect(shown.cues == [.holdStill])
    }

    @Test func showsEachLineForAtLeastASecond() throws {
        var attempt = try Attempt()
        let first = attempt.hold(tooFar, seconds: 0.2)
        let next = attempt.hold(.standing(), seconds: 3)
        #expect(first.cues == [.stepCloser])
        let closer = (first + next).filter { $0.instruction.cue == .stepCloser }
        #expect((10...11).contains(closer.count))
    }

    /// Between the exit (12%) and enter (18%) tolerances, whatever was shown stays.
    @Test func usesSeparateEnterAndExitTolerances() throws {
        let between = Figure.standing(in: Box.target.scaled(0.85))
        var fromGood = try Attempt()
        fromGood.hold(.standing())
        #expect(fromGood.hold(between).cue == .holdStill)
        var fromBad = try Attempt()
        fromBad.hold(tooFar)
        #expect(fromBad.hold(between).cue == .stepCloser)
    }

    @Test func relaxesAfterTwentySeconds() throws {
        var attempt = try Attempt()
        let slightlyFar = Figure.standing(in: Box.target.scaled(0.78))
        #expect(attempt.hold(slightlyFar, seconds: 19).cue == .stepCloser)
        // Relaxed exit tolerance is 12% x 1.6 = 19.2%, so 22% off still fails and 17% passes.
        #expect(attempt.hold(slightlyFar, seconds: 3).cue == .stepCloser)
        #expect(attempt.hold(.standing(in: Box.target.scaled(0.83))).cue == .holdStill)
    }

    @Test func isReadyOnlyAfterEverythingHeldLongEnough() throws {
        var attempt = try Attempt()
        attempt.hold(tooFar)
        let shown = attempt.hold(.standing(), seconds: 2)
        let readyAt = try #require(shown.firstIndex { $0.isReady })
        #expect((6...7).contains(readyAt))
        #expect(shown[readyAt...].allSatisfy { $0.isReady && $0.instruction.cue == .holdStill })
        #expect(attempt.hold(tooFar, seconds: 0.1).last?.isReady == false)
    }
}

@Suite struct FacingTheLight {
    /// The ears are 60 apart. A nose 15 off centre is a turn of about 25 degrees.
    private let turnedLeft = Figure.standing().with([.nose: PhotoPoint(x: 485, y: 156)])
    /// Only one ear shows, so the face is seen from the side.
    private var profileLeft: Figure {
        var figure = Figure.standing().with([.nose: PhotoPoint(x: 470, y: 156)])
        figure.joints[.rightEar] = nil
        return figure
    }

    @Test func asksForASmallTurnTowardsTheLight() throws {
        var left = try Attempt(lightSide: .left)
        #expect(left.hold(.standing()).cue == .faceLightLeft)
        #expect(left.hold(turnedLeft).cue == .holdStill)
        var right = try Attempt(lightSide: .right)
        #expect(right.hold(.standing()).cue == .faceLightRight)
    }

    @Test func bringsBackAFaceTurnedTooFar() throws {
        var attempt = try Attempt(lightSide: .left)
        #expect(attempt.hold(profileLeft).cue == .faceCamera)
    }

    @Test func leavesTheFaceToThePoseWhenThereIsOne() throws {
        var attempt = try Attempt(pose: .standing(), lightSide: .left)
        #expect(attempt.hold(.standing()).cue == .holdStill)
    }

    @Test func comesAfterPlacement() throws {
        var attempt = try Attempt(lightSide: .left)
        #expect(attempt.hold(.standing(in: .target.moved(x: 200))).cue == .moveLeft)
    }

    @Test func staysQuietWithoutSideLightOrAVisibleFace() throws {
        var none = try Attempt()
        #expect(none.hold(.standing()).cue == .holdStill)
        var figure = Figure.standing()
        figure.joints[.nose] = nil
        var hidden = try Attempt(lightSide: .left)
        #expect(hidden.hold(figure).cue == .holdStill)
    }
}
