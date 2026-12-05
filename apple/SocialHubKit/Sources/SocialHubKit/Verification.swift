// Optional profile verification (docs/specs/profile-verification.md): the liveness check's pure
// logic, identical to the web: random prompt order and pauses, head pose from five landmarks, the
// per-frame state machine and the face alignment for the match. The app feeds it Vision
// landmarks from the front camera; the face match runs in the shared Rust crate socialhub-face.
//
// Web counterparts: frontend/src/lib/verification/challenge.ts, pose.ts, align.ts
import Foundation

// MARK: - Pose

public struct FacePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// Left eye, right eye (as they appear in the raw image), nose tip, mouth left, mouth right; pixels, y down.
public typealias FivePoints = [FacePoint]

public struct HeadPose: Equatable, Sendable {
    /// > 0: turned to the person's own left.
    public var yaw: Double
    /// Nose between eye line (0) and mouth line (1).
    public var noseDrop: Double
    public var roll: Double
    public var eyeDistance: Double

    /// Web `poseFromLandmarks`.
    public init(landmarks p: FivePoints) {
        precondition(p.count == 5, "five landmarks")
        let eyes = FacePoint(x: (p[0].x + p[1].x) / 2, y: (p[0].y + p[1].y) / 2)
        let mouth = FacePoint(x: (p[3].x + p[4].x) / 2, y: (p[3].y + p[4].y) / 2)
        let dx = p[1].x - p[0].x, dy = p[1].y - p[0].y
        let distance = hypot(dx, dy) > 0 ? hypot(dx, dy) : 1
        let roll = atan2(dy, dx)
        let c = cos(-roll), s = sin(-roll)
        func rot(_ q: FacePoint) -> FacePoint {
            FacePoint(x: (q.x - eyes.x) * c - (q.y - eyes.y) * s, y: (q.x - eyes.x) * s + (q.y - eyes.y) * c)
        }
        let n = rot(p[2]), m = rot(mouth)
        yaw = n.x / distance
        noseDrop = m.y != 0 ? n.y / m.y : 0.5
        self.roll = roll
        eyeDistance = distance
    }

    /// > 0 looking up, relative to the person's neutral nose position.
    public func pitch(neutral: Double) -> Double { (neutral - noseDrop) * 2 }
}

// MARK: - Prompts

public enum HeadDirection: String, CaseIterable, Sendable {
    case left, right, up, down
    public var opposite: HeadDirection {
        switch self { case .left: .right; case .right: .left; case .up: .down; case .down: .up }
    }
}

/// Web `LIVENESS`.
public enum Liveness {
    public static let prompts = 4
    public static let turnYaw = 0.18
    public static let nodPitch = 0.22
    public static let centerYaw = 0.08
    public static let centerPitch = 0.1
    public static let holdMs = 250.0
    public static let centerHoldMs = 300.0
    public static let minDelayMs = 400.0
    public static let maxDelayMs = 1200.0
    public static let promptTimeoutMs = 5000.0
    public static let warmupYawSpan = 0.24
    public static let warmupDropSpan = 0.06
    public static let warmupMinFrames = 12
    public static let warmupCenterFrames = 3
    public static let warmupTimeoutMs = 20000.0
    public static let lostFaceMs = 1500.0
    public static let multipleFacesMs = 600.0
    public static let darkBelow = 45.0
    public static let brightAbove = 235.0
    public static let minEyeShare = 0.08
    public static let maxEyeShare = 0.45
}

public struct HeadChallenge: Equatable, Sendable {
    public var direction: HeadDirection
    public var delayMs: Double
    public init(direction: HeadDirection, delayMs: Double) { self.direction = direction; self.delayMs = delayMs }
}

/// Uniform in [0, 1) from the system's secure generator.
public func secureRandom() -> Double {
    var g = SystemRandomNumberGenerator()
    return Double(g.next() >> 11) / Double(1 << 53)
}

/// Web `makeChallenges`: every direction once (Fisher–Yates), each with a random pause.
public func makeChallenges(count: Int = Liveness.prompts, random: () -> Double = secureRandom) -> [HeadChallenge] {
    var order = HeadDirection.allCases
    for i in stride(from: order.count - 1, to: 0, by: -1) {
        let j = Int(floor(random() * Double(i + 1)))
        order.swapAt(i, j)
    }
    var out: [HeadChallenge] = []
    for i in 0..<count {
        var direction = order[i % order.count]
        if i >= order.count, direction == out[i - 1].direction { direction = order[(i + 1) % order.count] }
        let delay = (Liveness.minDelayMs + random() * (Liveness.maxDelayMs - Liveness.minDelayMs)).rounded()
        out.append(HeadChallenge(direction: direction, delayMs: delay))
    }
    return out
}

// MARK: - State machine

public struct FaceObservation: Sendable {
    public var at: Double
    public var faces: Int
    public var landmarks: FivePoints?
    public var brightness: Double
    public var width: Double
    public init(at: Double, faces: Int, landmarks: FivePoints?, brightness: Double, width: Double) {
        self.at = at; self.faces = faces; self.landmarks = landmarks; self.brightness = brightness; self.width = width
    }
}

public enum LivenessHint: String, Sendable {
    case noFace = "no_face", multipleFaces = "multiple_faces", tooDark = "too_dark", tooBright = "too_bright"
    case tooFar = "too_far", tooClose = "too_close"
}

public enum LivenessFailure: String, Sendable, Error {
    case warmupTimeout = "warmup_timeout", timeout, wrongDirection = "wrong_direction"
    case lostFace = "lost_face", multipleFaces = "multiple_faces"
}

public enum LivenessPhase: Equatable, Sendable {
    case warmup(startedAt: Double, frames: Int, yawMin: Double, yawMax: Double, dropMin: Double, dropMax: Double, neutral: [Double], progress: Double)
    case center(index: Int, since: Double?)
    case waiting(index: Int, showAt: Double)
    case prompt(index: Int, shownAt: Double, holdSince: Double?, wrongSince: Double?)
    case passed(at: Double)
    case failed(LivenessFailure, at: Double)
}

public struct LivenessCapture: Sendable {
    public var landmarks: FivePoints
    public var at: Double
}

public struct LivenessCheck: Sendable {
    public var challenges: [HeadChallenge]
    public var neutral = 0.5
    public var phase: LivenessPhase
    public var hint: LivenessHint?
    public var captures: [LivenessCapture] = []
    var noFaceSince: Double?
    var manyFacesSince: Double?

    public init(now: Double, challenges: [HeadChallenge] = makeChallenges()) {
        self.challenges = challenges
        phase = .warmup(startedAt: now, frames: 0, yawMin: .infinity, yawMax: -.infinity, dropMin: .infinity, dropMax: -.infinity, neutral: [], progress: 0)
    }

    /// Web `directionOf`: `nil` for "neither centre nor clearly one way".
    public static func direction(of pose: HeadPose, neutral: Double) -> (center: Bool, direction: HeadDirection?) {
        let pitch = pose.pitch(neutral: neutral)
        if abs(pose.yaw) < Liveness.centerYaw, abs(pitch) < Liveness.centerPitch { return (true, nil) }
        let yawShare = abs(pose.yaw) / Liveness.turnYaw
        let pitchShare = abs(pitch) / Liveness.nodPitch
        if yawShare >= 1, yawShare >= pitchShare { return (false, pose.yaw > 0 ? .left : .right) }
        if pitchShare >= 1 { return (false, pitch > 0 ? .up : .down) }
        return (false, nil)
    }

    static func hint(_ o: FaceObservation, _ pose: HeadPose?) -> LivenessHint? {
        if o.faces > 1 { return .multipleFaces }
        if o.brightness < Liveness.darkBelow { return .tooDark }
        if o.brightness > Liveness.brightAbove { return .tooBright }
        guard let pose, o.faces == 1 else { return .noFace }
        let share = pose.eyeDistance / max(1, o.width)
        if share < Liveness.minEyeShare { return .tooFar }
        if share > Liveness.maxEyeShare { return .tooClose }
        return nil
    }

    public var finished: Bool {
        switch phase { case .passed, .failed: true; default: false }
    }

    /// Web `stepLiveness`.
    public mutating func step(_ o: FaceObservation) {
        if finished { return }
        let pose = o.faces == 1 ? o.landmarks.map(HeadPose.init(landmarks:)) : nil
        hint = Self.hint(o, pose)
        noFaceSince = o.faces == 0 ? (noFaceSince ?? o.at) : nil
        manyFacesSince = o.faces > 1 ? (manyFacesSince ?? o.at) : nil
        if let since = manyFacesSince, o.at - since >= Liveness.multipleFacesMs { phase = .failed(.multipleFaces, at: o.at); return }

        if case let .warmup(startedAt, frames, yawMin, yawMax, dropMin, dropMax, neutralFrames, _) = phase {
            if o.at - startedAt > Liveness.warmupTimeoutMs { phase = .failed(.warmupTimeout, at: o.at); return }
            var f = frames, y0 = yawMin, y1 = yawMax, d0 = dropMin, d1 = dropMax, n = neutralFrames
            if let pose, hint == nil {
                f += 1
                y0 = min(y0, pose.yaw); y1 = max(y1, pose.yaw)
                d0 = min(d0, pose.noseDrop); d1 = max(d1, pose.noseDrop)
                if abs(pose.yaw) < Liveness.centerYaw { n.append(pose.noseDrop) }
            }
            let yawPart = min(1, max(0, y1 - y0) / Liveness.warmupYawSpan)
            let dropPart = min(1, max(0, d1 - d0) / Liveness.warmupDropSpan)
            let framePart = min(1, Double(f) / Double(Liveness.warmupMinFrames))
            let centerPart = min(1, Double(n.count) / Double(Liveness.warmupCenterFrames))
            let progress = (yawPart + dropPart + framePart + centerPart) / 4
            if progress >= 1 {
                let sorted = n.sorted()
                neutral = sorted.isEmpty ? 0.5 : sorted[sorted.count / 2]
                phase = .center(index: 0, since: nil)
            } else {
                phase = .warmup(startedAt: startedAt, frames: f, yawMin: y0, yawMax: y1, dropMin: d0, dropMax: d1, neutral: n, progress: progress)
            }
            return
        }

        if let since = noFaceSince, o.at - since >= Liveness.lostFaceMs { phase = .failed(.lostFace, at: o.at); return }
        let read = pose.map { Self.direction(of: $0, neutral: neutral) }
        let isCenter = read?.center == true
        let dir = read?.direction

        switch phase {
        case let .center(index, since):
            guard isCenter, hint == nil else { phase = .center(index: index, since: nil); return }
            let start = since ?? o.at
            if o.at - start < Liveness.centerHoldMs { phase = .center(index: index, since: start); return }
            if let landmarks = o.landmarks { captures.append(LivenessCapture(landmarks: landmarks, at: o.at)) }
            if index >= challenges.count { phase = .passed(at: o.at); return }
            phase = .waiting(index: index, showAt: o.at + challenges[index].delayMs)
        case let .waiting(index, showAt):
            if !isCenter, dir != nil { phase = .center(index: index, since: nil); return }
            if o.at < showAt { return }
            phase = .prompt(index: index, shownAt: o.at, holdSince: nil, wrongSince: nil)
        case let .prompt(index, shownAt, holdSince, wrongSince):
            let want = challenges[index].direction
            if o.at - shownAt > Liveness.promptTimeoutMs { phase = .failed(.timeout, at: o.at); return }
            let hold = dir == want ? (holdSince ?? o.at) : nil
            let wrong = dir == want.opposite ? (wrongSince ?? o.at) : nil
            if let wrong, o.at - wrong >= Liveness.holdMs { phase = .failed(.wrongDirection, at: o.at); return }
            if let hold, o.at - hold >= Liveness.holdMs { phase = .center(index: index + 1, since: nil); return }
            phase = .prompt(index: index, shownAt: shownAt, holdSince: hold, wrongSince: wrong)
        default:
            break
        }
    }

    /// Web `livenessProgress`.
    public var progress: Double {
        let n = Double(challenges.count)
        switch phase {
        case .passed: return 1
        case .failed: return 0
        case let .warmup(_, _, _, _, _, _, _, p): return 0.2 * p
        case let .center(index, _): return 0.2 + 0.8 * Double(index) / n
        case let .waiting(index, _): return 0.2 + 0.8 * Double(index) / n
        case let .prompt(index, _, _, _): return 0.2 + 0.8 * Double(index) / n
        }
    }

    /// The prompt on screen, if one is shown.
    public var prompt: HeadDirection? {
        if case let .prompt(index, _, _, _) = phase { return challenges[index].direction }
        return nil
    }
}

// MARK: - Alignment

/// Web `align.ts`: the 112×112 ArcFace/SFace template and the least-squares similarity transform.
public enum FaceAlignment {
    public static let size = 112
    public static let template: FivePoints = [
        FacePoint(x: 38.2946, y: 51.6963), FacePoint(x: 73.5318, y: 51.5014), FacePoint(x: 56.0252, y: 71.7366),
        FacePoint(x: 41.5493, y: 92.3655), FacePoint(x: 70.7299, y: 92.2041),
    ]

    /// `[a, b, c, d, e, f]`: x' = a·x + c·y + e, y' = b·x + d·y + f (maps image points onto `to`).
    public static func similarity(from: FivePoints, to: FivePoints = template) throws -> [Double] {
        let n = Double(from.count)
        var fx = 0.0, fy = 0.0, tx = 0.0, ty = 0.0
        for i in from.indices { fx += from[i].x; fy += from[i].y; tx += to[i].x; ty += to[i].y }
        fx /= n; fy /= n; tx /= n; ty /= n
        var a = 0.0, b = 0.0, norm = 0.0
        for i in from.indices {
            let u = from[i].x - fx, v = from[i].y - fy
            let x = to[i].x - tx, y = to[i].y - ty
            a += u * x + v * y
            b += u * y - v * x
            norm += u * u + v * v
        }
        guard norm > 0 else { throw CoreError("degenerate_landmarks") }
        let sc = a / norm, ss = b / norm
        return [sc, ss, -ss, sc, tx - (sc * fx - ss * fy), ty - (ss * fx + sc * fy)]
    }

    public static func apply(_ m: [Double], _ p: FacePoint) -> FacePoint {
        FacePoint(x: m[0] * p.x + m[2] * p.y + m[4], y: m[1] * p.x + m[3] * p.y + m[5])
    }

    /// Web `planarRGB`: RGBA bytes of the aligned 112×112 face → planar RGB floats 0–255.
    public static func planarRGB(_ rgba: [UInt8]) -> [Float] {
        let plane = size * size
        var out = [Float](repeating: 0, count: 3 * plane)
        for i in 0..<plane {
            out[i] = Float(rgba[i * 4])
            out[plane + i] = Float(rgba[i * 4 + 1])
            out[2 * plane + i] = Float(rgba[i * 4 + 2])
        }
        return out
    }
}

// MARK: - Status and the recommendation card

/// The own verification (times in seconds since 1970 on Apple; the core uses milliseconds).
public struct VerificationStatus: Equatable, Sendable {
    public enum State: String, Sendable { case verified, expired, none }
    public var state: State
    public var verifiedAt: Date?
    public var expiresAt: Date?
    /// A verified private picture that was replaced and couldn't be confirmed as the same person:
    /// kept until `until` (30 days) for "Restore previous picture" (web `VerificationStatus.previous`).
    public var previous: PreviousPicture?
    public init(state: State, verifiedAt: Date? = nil, expiresAt: Date? = nil, previous: PreviousPicture? = nil) {
        self.state = state; self.verifiedAt = verifiedAt; self.expiresAt = expiresAt; self.previous = previous
    }

    public struct PreviousPicture: Equatable, Sendable {
        public var until: Date
        /// Its badge comes back with it.
        public var verified: Bool
        public init(until: Date, verified: Bool) { self.until = until; self.verified = verified }
    }

    /// From the core's `verification_status` / `verification_submit` JSON.
    public init(json: JSONValue) {
        state = State(rawValue: json["state"].string ?? "none") ?? .none
        verifiedAt = json["verified_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) }
        expiresAt = json["expires_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) }
        previous = json["previous"]["until"].double.map {
            PreviousPicture(until: Date(timeIntervalSince1970: $0 / 1000), verified: json["previous"]["verified"].bool == true)
        }
    }
}

/// What happened to the badge when the private picture was replaced (`profile_image_set`):
/// kept (same file), moved (this device confirmed the same person), removed, or none.
public enum PictureVerification: String, Sendable {
    case kept, moved, removed, none
}

/// A person's badge, shown with their private photo (web `Person.verified`).
public struct VerifiedBadge: Codable, Hashable, Sendable {
    public var at: Date
    public var expires: Date
    public init(at: Date, expires: Date) { self.at = at; self.expires = expires }
    public func shown(now: Date = Date()) -> Bool { expires > now }

    /// From `profile_image_status.verified` (`{verified_at, expires_at}` in ms) or nil.
    public init?(json: JSONValue) {
        guard let at = json["verified_at"].double, let expires = json["expires_at"].double else { return nil }
        self.at = Date(timeIntervalSince1970: at / 1000)
        self.expires = Date(timeIntervalSince1970: expires / 1000)
    }
}

/// Web `showVerifyCard` and the hidden-card preference (web localStorage, here UserDefaults).
public enum VerifyCard {
    public static let hiddenKey = "socialhub.verifyCardHidden"
    public static func shown(available: Bool, accountRequired: Bool, hidden: Bool, status: VerificationStatus?) -> Bool {
        available && !accountRequired && !hidden && status?.state != .verified
    }

    /// Web `replacedPicture`: the "Verify again" state (just replaced here, or a kept previous
    /// picture on the server) while not verified.
    public static func replaced(status: VerificationStatus?, justReplaced: Bool) -> Bool {
        guard status?.state != .verified else { return false }
        return justReplaced || status?.previous != nil
    }

    /// Web `pictureReplaced`: whether a private upload brings the hidden card back.
    public static func unhides(after outcome: PictureVerification) -> Bool {
        outcome == .removed || outcome == .none
    }

    /// The card's copy (web VerifyProfileCard.tsx).
    public static func title(expired: Bool, replaced: Bool) -> String {
        replaced ? "Verify your new picture" : expired ? "Renew your verification" : "Verify your profile"
    }
    public static func text(expired: Bool, replaced: Bool) -> String {
        if replaced {
            return "Your check mark was removed because this device couldn’t confirm your new private picture shows you. Verify again with a short face check, or restore your previous picture."
        }
        if expired {
            return "Your check mark ended after 12 months. A short face check shows people you’ve met that your private photo is still you."
        }
        return "This is how you get the check mark that shows people you’ve met it’s really you. A short face check runs on this device; no video or face data is saved."
    }
}

/// The web's wording, shared by the flow view and the tests.
public enum VerificationText {
    public static func prompt(_ d: HeadDirection) -> String {
        switch d {
        case .left: "Turn your head to your left"
        case .right: "Turn your head to your right"
        case .up: "Look up"
        case .down: "Look down"
        }
    }
    public static func arrow(_ d: HeadDirection) -> String {
        switch d { case .left: "←"; case .right: "→"; case .up: "↑"; case .down: "↓" }
    }
    public static func hint(_ h: LivenessHint) -> String {
        switch h {
        case .noFace: "We can’t see your face. Move into the oval."
        case .multipleFaces: "Only you should be in view."
        case .tooDark: "It’s too dark. Face a window or a lamp."
        case .tooBright: "Too much light. Avoid bright light behind or on you."
        case .tooFar: "Come a little closer."
        case .tooClose: "Move back a little."
        }
    }
    public static func error(_ code: String) -> String {
        switch code {
        case "warmup_timeout": "We couldn’t see enough movement. Move your head slowly around at the start."
        case "timeout": "That took too long. Follow each prompt within a few seconds."
        case "wrong_direction": "That was the other direction. Try again and follow the arrow."
        case "lost_face": "We lost sight of your face. Stay inside the oval."
        case "multiple_faces": "Another face was in view. Make sure only you are in the picture."
        case "no_match": "Your face didn’t match your private photo. Use a recent, clear photo of yourself, then try again."
        case "inconsistent": "The check saw more than one person. Try again on your own."
        case "camera_denied": "Camera access is blocked. Allow the camera for SocialHub in Settings, then try again."
        case "camera_missing": "No camera found on this device."
        case "camera_failed": "The camera couldn’t start. Close other apps using it and try again."
        case "models_unavailable": "The face check couldn’t load. Try again."
        case "no_private_photo": "Add a private photo of yourself first: verification compares your face with it."
        case "photo_no_face": "We couldn’t find one clear face in your private photo. Choose a clearer photo first."
        case "photo_many_faces": "Your private photo shows more than one face. Choose a photo of only you first."
        case "picture_changed": "Your private photo changed during the check. Try again."
        case "face_unclear": "We couldn’t see enough detail of your face. Find better light and try again."
        default: "The result couldn’t be saved. Check your connection and try again."
        }
    }
}

// MARK: - Demo store (web fixtures backend: localStorage `socialhub.demoVerification`)

/// The demo's verification: the liveness check ran on this device, the result stays here.
public struct DemoVerificationStore: Sendable {
    public static let key = "socialhub.demoVerification"
    public static let validity: TimeInterval = 365 * 24 * 3600
    /// nil: the standard defaults; tests pass their own suite.
    let suite: String?
    public init(suite: String? = nil) { self.suite = suite }
    func defaults() -> UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public func status(now: Date = Date()) -> VerificationStatus {
        let at = defaults().double(forKey: Self.key)
        guard at > 0 else { return VerificationStatus(state: .none) }
        let verified = Date(timeIntervalSince1970: at)
        let expires = verified.addingTimeInterval(Self.validity)
        return expires > now ? VerificationStatus(state: .verified, verifiedAt: verified, expiresAt: expires)
            : VerificationStatus(state: .expired, expiresAt: expires)
    }
    public func save(now: Date = Date()) -> VerificationStatus {
        defaults().set(now.timeIntervalSince1970, forKey: Self.key)
        return status(now: now)
    }
    public func remove() { defaults().removeObject(forKey: Self.key) }
}
