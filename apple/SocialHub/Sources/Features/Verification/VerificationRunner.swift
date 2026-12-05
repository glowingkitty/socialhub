// One profile verification on this device: consent → camera with the liveness prompts → face
// match with the private photo → signed result. The camera frames are read and dropped; the five
// aligned frontal faces and the aligned photo stay in memory for the match (the shared Rust crate
// socialhub-face through `sh_face_compare`, the same model as the web) and are cleared after it.
// Only `verification_submit` (photo hash, method, prompt count) reaches the server.
//
// Web counterparts: frontend/src/lib/verification/session.ts, frontend/src/lib/verification/face.worker.ts,
// frontend/src/lib/components/VerificationFlow.tsx (flow steps)
import CoreImage
import CryptoKit
import Foundation
import Observation
import SocialHubKit
import Vision
#if canImport(SocialHubCore)
import SocialHubCore
#endif

/// A camera frame handed from the camera queue to the main actor.
struct CameraFrame: @unchecked Sendable {
    let reading: FaceReading
    let image: CIImage
}

enum FaceMatch {
    /// The packed SFace model and YuNet (apple/scripts/fetch-face-model.sh; the web's files).
    static let modelFile = "face_recognition_sface_2021dec"
    static let modelExtension = "shface"
    static let detectorFile = "face_detection_yunet_2023mar"

    /// RGBA pixels of a picture, scaled to at most `max` px (web `picturePixels`).
    static func rgba(_ data: Data, max: CGFloat = 1024) -> (pixels: [UInt8], width: Int, height: Int)? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              let cg = FaceVision.cgImage(image) else { return nil }
        let scale = min(1, max / CGFloat(Swift.max(cg.width, cg.height)))
        let w = Swift.max(1, Int((CGFloat(cg.width) * scale).rounded())), h = Swift.max(1, Int((CGFloat(cg.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? (pixels, w, h) : nil
    }

    /// A verified person replaces their private picture: "same", "different" or "unsure" (any
    /// failure). YuNet + SFace in the shared Rust crate, exactly as on the web.
    static func comparePhotos(old: Data, new: Data) async -> String {
        if FakeHead.enabled { return FakeHead.photo }
        guard let model = Bundle.main.url(forResource: modelFile, withExtension: modelExtension, subdirectory: "FaceModels"),
              let detector = Bundle.main.url(forResource: detectorFile, withExtension: "onnx", subdirectory: "FaceModels") else {
            return "unsure"
        }
        return await Task.detached(priority: .userInitiated) { () -> String in
            #if canImport(SocialHubCore)
            guard var a = rgba(old), var b = rgba(new) else { return "unsure" }
            defer {
                for i in a.pixels.indices { a.pixels[i] = 0 }
                for i in b.pixels.indices { b.pixels[i] = 0 }
            }
            let text: String? = detector.path.withCString { d in
                model.path.withCString { m in
                    a.pixels.withUnsafeBufferPointer { p in
                        b.pixels.withUnsafeBufferPointer { q in
                            guard let pointer = sh_face_compare_photos(d, m, p.baseAddress, a.width, a.height,
                                                                       q.baseAddress, b.width, b.height) else { return nil }
                            defer { sh_string_free(pointer) }
                            return String(cString: pointer)
                        }
                    }
                }
            }
            guard let text, let json = try? JSONValue.parse(text), let outcome = json["outcome"].string else { return "unsure" }
            return outcome
            #else
            return "unsure"
            #endif
        }.value
    }

    /// "match" / "no_match" / "inconsistent"; throws `models_unavailable` when the model or the
    /// core is missing. Runs off the main thread.
    static func compare(profile: [Float], live: [[Float]]) async throws -> String {
        if FakeHead.enabled { return FakeHead.match }
        guard let url = Bundle.main.url(forResource: modelFile, withExtension: modelExtension, subdirectory: "FaceModels") else {
            throw CoreError("models_unavailable")
        }
        let all = live.flatMap { $0 }
        return try await Task.detached(priority: .userInitiated) {
            #if canImport(SocialHubCore)
            let text: String? = url.path.withCString { path in
                profile.withUnsafeBufferPointer { p in
                    all.withUnsafeBufferPointer { l in
                        guard let pointer = sh_face_compare(path, p.baseAddress, p.count, l.baseAddress, l.count) else { return nil }
                        defer { sh_string_free(pointer) }
                        return String(cString: pointer)
                    }
                }
            }
            guard let text, let json = try? JSONValue.parse(text) else { throw CoreError("models_unavailable") }
            if let outcome = json["outcome"].string { return outcome }
            if json["error"].string == "face_unclear" { throw CoreError("face_unclear") }
            throw CoreError("models_unavailable")
            #else
            throw CoreError("models_unavailable")
            #endif
        }.value
    }
}

/// The flow's steps (web `FlowStep`).
enum VerificationStep: Equatable {
    case intro
    case status
    case preparing
    case camera
    case matching
    case done(verifiedAt: Date, expiresAt: Date, demo: Bool)
    case error(String)

    var name: String {
        switch self {
        case .intro: "intro"
        case .status: "status"
        case .preparing: "preparing"
        case .camera: "camera"
        case .matching: "matching"
        case .done: "done"
        case .error: "error"
        }
    }
}

@MainActor
@Observable
final class VerificationRunner {
    var step: VerificationStep
    /// The liveness check while the camera step runs.
    var check: LivenessCheck?
    /// The synthetic head drawn instead of the camera (UI tests).
    var fakeHead: FakeHead?
    @ObservationIgnored let camera = FaceCamera()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fakeTimer: Task<Void, Never>?
    @ObservationIgnored private var captured: [[Float]] = []
    @ObservationIgnored private var lastFrame: (image: CIImage, landmarks: FivePoints?)?

    init(initial: VerificationStep) { step = initial }

    var progress: Double { check?.progress ?? 0 }

    func start(model: AppModel) {
        task?.cancel()
        task = Task { await run(model: model) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        finishWaiting(.failure(CancellationError()))
        stopCamera()
        clear()
    }

    private func clear() {
        for i in captured.indices { captured[i] = [] }
        captured = []
        lastFrame = nil
    }

    private func stopCamera() {
        fakeTimer?.cancel()
        fakeTimer = nil
        camera.onFrame = nil
        camera.stop()
    }

    private func run(model: AppModel) async {
        if model.verificationBlocker == "no_private_photo" { step = .error("no_private_photo"); return }
        step = .preparing
        do {
            // The private photo first (live accounts): exactly one face, aligned.
            var photo: (pixels: [Float], sha256: String)?
            if !model.verificationIsDemo, let live = model.guest.live {
                let data = try await live.verificationPhoto()
                let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if FakeHead.enabled {
                    photo = ([Float](repeating: 0, count: 3 * 112 * 112), sha)
                } else {
                    guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
                          let cg = FaceVision.cgImage(image) else { throw CoreError("photo_no_face") }
                    let reading = FaceVision.read(image)
                    if reading.faces > 1 { throw CoreError("photo_many_faces") }
                    guard reading.faces == 1, let marks = reading.landmarks else { throw CoreError("photo_no_face") }
                    photo = (try FaceVision.aligned(cg, landmarks: marks), sha)
                }
            }
            try Task.checkCancellation()
            let check = try await liveness()
            stopCamera()
            if case let .failed(reason, _) = check.phase {
                clear()
                step = .error(reason.rawValue)
                return
            }
            step = .matching
            if let photo {
                let outcome = try await FaceMatch.compare(profile: photo.pixels, live: captured)
                clear()
                guard outcome == "match" else { step = .error(outcome); return }
            } else {
                clear()
            }
            let status = try await model.saveVerification(imageSha256: photo?.sha256, challenges: check.challenges.count)
            step = .done(verifiedAt: status.verifiedAt ?? Date(), expiresAt: status.expiresAt ?? Date(), demo: photo == nil)
        } catch is CancellationError {
            stopCamera()
            clear()
        } catch {
            stopCamera()
            clear()
            step = .error(Self.code(error))
        }
    }

    static func code(_ error: Error) -> String {
        let raw = String(describing: error)
        for code in ["camera_denied", "camera_missing", "camera_failed", "models_unavailable", "no_private_photo",
                     "photo_no_face", "photo_many_faces", "face_unclear", "invalid_face_pixels"] where raw.contains(code) {
            return code == "invalid_face_pixels" ? "camera_failed" : code
        }
        if raw.contains("verification_picture_changed") || raw.contains("verification_no_private_image") { return "picture_changed" }
        return "submit_failed"
    }

    /// The camera step: until the check passes or fails.
    private func liveness() async throws -> LivenessCheck {
        let started = Date()
        func now() -> Double { Date().timeIntervalSince(started) * 1000 }
        check = LivenessCheck(now: 0)
        captured = []
        if FakeHead.enabled {
            if FakeHead.cameraDenied { throw CoreError("camera_denied") }
            step = .camera
            return try await fakeLiveness(now: now)
        }
        guard await FaceCamera.requestAccess() else { throw CoreError("camera_denied") }
        try camera.start()
        step = .camera
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<LivenessCheck, Error>) in
                waiting = continuation
                camera.onFrame = { [weak self] reading, image in
                    let frame = CameraFrame(reading: reading, image: image)
                    Task { @MainActor in self?.cameraFrame(frame, at: now()) }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finishWaiting(.failure(CancellationError())) }
        }
    }

    @ObservationIgnored private var waiting: CheckedContinuation<LivenessCheck, Error>?

    private func cameraFrame(_ frame: CameraFrame, at: Double) {
        guard waiting != nil else { return }
        feed(frame.reading, image: frame.image, at: at)
        if let check, check.finished { finishWaiting(.success(check)) }
    }

    private func finishWaiting(_ result: Result<LivenessCheck, Error>) {
        guard let continuation = waiting else { return }
        waiting = nil
        camera.onFrame = nil
        continuation.resume(with: result)
    }

    /// Feed one reading; align the frame when the check keeps it.
    private func feed(_ reading: FaceReading, image: CIImage?, at: Double) {
        guard var current = check else { return }
        let before = current.captures.count
        current.step(FaceObservation(at: at, faces: reading.faces, landmarks: reading.landmarks,
                                     brightness: reading.brightness, width: reading.width))
        if current.captures.count > before, let marks = reading.landmarks {
            if let image, let cg = FaceVision.cgImage(image), let pixels = try? FaceVision.aligned(cg, landmarks: marks) {
                captured.append(pixels)
            } else if image == nil {
                captured.append([Float](repeating: 0, count: 3 * 112 * 112))
            }
        }
        check = current
    }

    /// UI tests: the synthetic head at 30 fps.
    private func fakeLiveness(now: @escaping () -> Double) async throws -> LivenessCheck {
        var promptSince: Double?
        var lastPrompt: Int?
        var wrong = FakeHead.wrongFirst
        while true {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(33))
            guard let current = check else { throw CancellationError() }
            let at = now()
            if case let .prompt(index, _, _, _) = current.phase {
                if lastPrompt != index {
                    if lastPrompt != nil { wrong = false }
                    lastPrompt = index
                    promptSince = at / 1000
                }
            }
            let head = FakeHead.pose(elapsed: at / 1000, check: current, promptSince: promptSince, wrong: wrong)
            fakeHead = head
            feed(head.reading, image: nil, at: at)
            if let check, check.finished { return check }
        }
    }
}
