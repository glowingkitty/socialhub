// Profile verification logic, the same cases as the web (frontend/tests/unit/verification.spec.ts):
// prompt order and timing, pose on a projected synthetic 3D face, the liveness machine, alignment,
// status parsing and the recommendation card. No real faces.
import XCTest
@testable import SocialHubKit

/// mulberry32, as in the web test.
func seeded(_ seed: UInt32) -> () -> Double {
    var a = seed
    return {
        a = a &+ 0x6d2b79f5
        var t = a
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
        return Double(t ^ (t >> 14)) / 4294967296
    }
}

/// Synthetic face (eye-distance units), turned `yaw`° to the person's left and `pitch`° up.
func syntheticFace(yaw: Double = 0, pitch: Double = 0, roll: Double = 0, scale: Double = 80, cx: Double = 320, cy: Double = 240) -> FivePoints {
    let pts: [(Double, Double, Double)] = [(-0.5, 0, 0), (0.5, 0, 0), (0, 0.55, 0.55), (-0.4, 1.1, 0.1), (0.4, 1.1, 0.1)]
    let ry = yaw * .pi / 180, rx = pitch * .pi / 180, rz = roll * .pi / 180
    return pts.map { x, y, z in
        let x1 = x * cos(ry) + z * sin(ry), z1 = -x * sin(ry) + z * cos(ry)
        let y2 = y * cos(rx) - z1 * sin(rx)
        let x3 = x1 * cos(rz) - y2 * sin(rz), y3 = x1 * sin(rz) + y2 * cos(rz)
        return FacePoint(x: cx + x3 * scale, y: cy + y3 * scale)
    }
}

final class VerificationTests: XCTestCase {
    func testEveryDirectionOnceInARandomOrderWithPausesInRange() {
        let random = seeded(7)
        var orders: [String: Int] = [:]
        for _ in 0..<2400 {
            let c = makeChallenges(random: random)
            XCTAssertEqual(Set(c.map(\.direction)), Set(HeadDirection.allCases))
            for x in c { XCTAssert((Liveness.minDelayMs...Liveness.maxDelayMs).contains(x.delayMs)) }
            orders[c.map(\.direction.rawValue).joined(separator: ","), default: 0] += 1
        }
        XCTAssertEqual(orders.count, 24)
        for n in orders.values { XCTAssert(n > 55 && n < 150, "\(n)") }
    }

    func testPausesVaryAndMorePromptsNeverRepeat() {
        XCTAssertGreaterThan(Set((0..<50).map { _ in makeChallenges()[0].delayMs }).count, 20)
        let random = seeded(3)
        for _ in 0..<500 {
            let c = makeChallenges(count: 8, random: random)
            for j in 1..<c.count { XCTAssertNotEqual(c[j].direction, c[j - 1].direction) }
        }
        for _ in 0..<100 { XCTAssert((0..<1).contains(secureRandom())) }
    }

    func testStraightFaceIsCentreAtAnySizePlaceAndRoll() {
        for (scale, roll) in [(40.0, 0.0), (80, 12), (160, -20)] {
            let neutral = HeadPose(landmarks: syntheticFace(scale: scale)).noseDrop
            let pose = HeadPose(landmarks: syntheticFace(roll: roll, scale: scale, cx: 100, cy: 400))
            XCTAssertLessThan(abs(pose.yaw), 1e-9)
            XCTAssertTrue(LivenessCheck.direction(of: pose, neutral: neutral).center)
            XCTAssertEqual(pose.eyeDistance, scale, accuracy: 1e-6)
        }
    }

    func testTurnsAndNodsInThePersonsOwnLeftAndRight() {
        let neutral = HeadPose(landmarks: syntheticFace()).noseDrop
        func read(_ yaw: Double, _ pitch: Double, _ roll: Double = 0) -> HeadDirection? {
            LivenessCheck.direction(of: HeadPose(landmarks: syntheticFace(yaw: yaw, pitch: pitch, roll: roll)), neutral: neutral).direction
        }
        XCTAssertEqual(read(25, 0), .left)
        XCTAssertEqual(read(-25, 0), .right)
        XCTAssertEqual(read(0, 22), .up)
        XCTAssertEqual(read(0, -22), .down)
        XCTAssertEqual(read(25, 0, 15), .left)
        XCTAssertNil(read(10, 0))
        XCTAssertEqual(read(28, 6), .left)
        // Thresholds sit near 20° turns and 15° nods.
        XCTAssertLessThan(HeadPose(landmarks: syntheticFace(yaw: 15)).yaw, Liveness.turnYaw)
        XCTAssertGreaterThan(HeadPose(landmarks: syntheticFace(yaw: 22)).yaw, Liveness.turnYaw)
        XCTAssertGreaterThan(HeadPose(landmarks: syntheticFace(pitch: 18)).pitch(neutral: neutral), Liveness.nodPitch)
    }

    /// Drive the machine at 30 fps.
    func run(_ l: inout LivenessCheck, _ t: inout Double, _ ms: Double, yaw: Double = 0, pitch: Double = 0, faces: Int = 1, brightness: Double = 120, scale: Double = 80) {
        let end = t + ms
        while t < end {
            l.step(FaceObservation(at: t, faces: faces, landmarks: faces == 1 ? syntheticFace(yaw: yaw, pitch: pitch, scale: scale) : nil, brightness: brightness, width: 640))
            t += 33
        }
    }
    func warmUp(_ l: inout LivenessCheck, _ t: inout Double) {
        for (y, p) in [(0.0, 0.0), (18, 0), (-18, 0), (0, 12), (0, -12), (0, 0)] { run(&l, &t, 300, yaw: y, pitch: p) }
    }
    func pose(_ d: HeadDirection) -> (Double, Double) {
        switch d { case .left: (28, 0); case .right: (-28, 0); case .up: (0, 24); case .down: (0, -24) }
    }

    func testALivePersonPassesWithAFrontalFrameBeforeEachPrompt() {
        let challenges = makeChallenges(random: seeded(11))
        var l = LivenessCheck(now: 0, challenges: challenges), t = 0.0
        warmUp(&l, &t)
        XCTAssertEqual(l.phase, .center(index: 0, since: nil))
        for c in challenges {
            run(&l, &t, 400 + c.delayMs + 100)
            XCTAssertEqual(l.prompt, c.direction)
            let (y, p) = pose(c.direction)
            run(&l, &t, 600, yaw: y, pitch: p)
        }
        run(&l, &t, 500)
        guard case .passed = l.phase else { return XCTFail("\(l.phase)") }
        XCTAssertEqual(l.captures.count, challenges.count + 1)
        XCTAssertEqual(l.progress, 1)
    }

    func testStillPhotoWrongDirectionAndTimeout() {
        var still = LivenessCheck(now: 0), t = 0.0
        run(&still, &t, Liveness.warmupTimeoutMs + 500, yaw: 2)
        XCTAssertEqual(still.phase, .failed(.warmupTimeout, at: still.phase.failedAt))

        var l = LivenessCheck(now: 0, challenges: [HeadChallenge(direction: .left, delayMs: 500)] + makeChallenges(random: seeded(1)).dropFirst()), t2 = 0.0
        warmUp(&l, &t2)
        run(&l, &t2, 1000)
        XCTAssertEqual(l.prompt, .left)
        var wrong = l, tw = t2
        run(&wrong, &tw, 500, yaw: -28)
        XCTAssertEqual(wrong.phase, .failed(.wrongDirection, at: wrong.phase.failedAt))
        var slow = l, ts = t2
        run(&slow, &ts, Liveness.promptTimeoutMs + 200)
        XCTAssertEqual(slow.phase, .failed(.timeout, at: slow.phase.failedAt))
    }

    func testHintsAndFaceFailures() {
        func first(_ ms: Double, brightness: Double = 120, faces: Int = 1, scale: Double = 80) -> LivenessCheck {
            var l = LivenessCheck(now: 0), t = 0.0
            run(&l, &t, ms, faces: faces, brightness: brightness, scale: scale)
            return l
        }
        XCTAssertEqual(first(100, brightness: 20).hint, .tooDark)
        XCTAssertEqual(first(100, brightness: 250).hint, .tooBright)
        XCTAssertEqual(first(100, scale: 30).hint, .tooFar)
        XCTAssertEqual(first(100, scale: 400).hint, .tooClose)
        XCTAssertEqual(first(100, faces: 0).hint, .noFace)
        XCTAssertEqual(first(300, faces: 2).hint, .multipleFaces)
        let many = first(Liveness.multipleFacesMs + 100, faces: 2)
        XCTAssertEqual(many.phase, .failed(.multipleFaces, at: many.phase.failedAt))
        var l = LivenessCheck(now: 0), t = 0.0
        warmUp(&l, &t)
        var lost = l, tl = t
        run(&lost, &tl, Liveness.lostFaceMs + 100, faces: 0)
        XCTAssertEqual(lost.phase, .failed(.lostFace, at: lost.phase.failedAt))
        var brief = l, tb = t
        run(&brief, &tb, 500, faces: 0)
        XCTAssertFalse(brief.finished)
    }

    func testAlignmentRecoversAKnownTransform() throws {
        let angle = 0.3, scale = 2.5
        let image = FaceAlignment.template.map { p in
            FacePoint(x: scale * (p.x * cos(angle) - p.y * sin(angle)) + 140, y: scale * (p.x * sin(angle) + p.y * cos(angle)) + 90)
        }
        let m = try FaceAlignment.similarity(from: image)
        for (i, p) in image.enumerated() {
            let q = FaceAlignment.apply(m, p)
            XCTAssertEqual(q.x, FaceAlignment.template[i].x, accuracy: 1e-6)
            XCTAssertEqual(q.y, FaceAlignment.template[i].y, accuracy: 1e-6)
        }
        let p = FacePoint(x: 1, y: 1)
        XCTAssertThrowsError(try FaceAlignment.similarity(from: [p, p, p, p, p]))
        let rgba: [UInt8] = (0..<(112 * 112)).flatMap { _ in [10, 20, 30, 255] as [UInt8] }
        let planar = FaceAlignment.planarRGB(rgba)
        XCTAssertEqual([planar[0], planar[112 * 112], planar[2 * 112 * 112]], [10, 20, 30])
    }

    func testStatusBadgeAndCard() {
        let s = VerificationStatus(json: ["state": "verified", "verified_at": 1_764_288_000_000, "expires_at": 1_795_824_000_000])
        XCTAssertEqual(s.state, .verified)
        XCTAssertEqual(s.expiresAt?.timeIntervalSince1970, 1_795_824_000)
        XCTAssertEqual(VerificationStatus(json: ["state": "expired"]).state, .expired)
        let badge = VerifiedBadge(json: ["verified_at": 1_764_288_000_000, "expires_at": 1_795_824_000_000])!
        XCTAssertTrue(badge.shown(now: Date(timeIntervalSince1970: 1_790_000_000)))
        XCTAssertFalse(badge.shown(now: Date(timeIntervalSince1970: 1_800_000_000)), "after 12 months")
        XCTAssertNil(VerifiedBadge(json: .null))
        XCTAssertTrue(VerifyCard.shown(available: true, accountRequired: false, hidden: false, status: nil))
        XCTAssertFalse(VerifyCard.shown(available: true, accountRequired: false, hidden: true, status: nil), "hidden")
        XCTAssertFalse(VerifyCard.shown(available: true, accountRequired: false, hidden: false, status: s), "verified")
        XCTAssertTrue(VerifyCard.shown(available: true, accountRequired: false, hidden: false, status: VerificationStatus(state: .expired)))
        XCTAssertFalse(VerifyCard.shown(available: true, accountRequired: true, hidden: false, status: nil), "guests")
    }
}

final class VerificationLiveTests: XCTestCase {
    func testImageStatusCarriesTheBadgeOnlyForTheShownPrivatePhoto() {
        let json: JSONValue = ["public": .null, "private": true, "verified": ["verified_at": 1_764_288_000_000, "expires_at": 1_795_824_000_000]]
        let status = ProfileImageStatus(json)
        XCTAssertEqual(status.shownKind, .private)
        XCTAssertNotNil(status.verified)
        XCTAssertNil(ProfileImageStatus(["public": .null, "private": true, "verified": .null]).verified)
        // A live person shows the badge only with a picture.
        var person = LivePerson(id: "acct:p1", coreId: "p1", username: "mika", name: "mika", connected: true, closeFriend: false)
        person.verified = status.verified
        XCTAssertNil(person.asPerson.verified, "no picture, no badge")
        person.picture = "/tmp/p1.jpg"
        XCTAssertEqual(person.asPerson.verified, status.verified)
    }

    func testDemoStoreKeepsTheResultOnThisDeviceForTwelveMonths() {
        let store = DemoVerificationStore(suite: "verification-\(UUID().uuidString)")
        XCTAssertEqual(store.status().state, .none)
        let now = Date(timeIntervalSince1970: 1_764_288_000)
        XCTAssertEqual(store.save(now: now).state, .verified)
        XCTAssertEqual(store.status(now: now.addingTimeInterval(364 * 86400)).state, .verified)
        XCTAssertEqual(store.status(now: now.addingTimeInterval(366 * 86400)).state, .expired)
        store.remove()
        XCTAssertEqual(store.status().state, .none)
    }
}

extension LivenessPhase {
    /// The time of a failure, so tests can compare the reason with `==`.
    var failedAt: Double { if case let .failed(_, at) = self { return at }; return -1 }
}
