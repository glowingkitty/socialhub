// Profile verification, the camera side: the front camera (AVFoundation), Vision face landmarks
// reduced to the five points the shared liveness logic uses, the brightness of the face, and the
// face alignment (112×112) for the match. Frames are read and dropped; nothing is recorded.
// `-SHFakeFace` replaces camera and Vision with a synthetic head for UI tests (no real face).
//
// Web counterparts: frontend/src/lib/verification/tracker.ts (MediaPipe → five points, brightness),
// frontend/src/lib/verification/align.ts (alignedPixels), frontend/tests/verification-helpers.ts (synthetic head)
import AVFoundation
import CoreImage
import CoreGraphics
import Foundation
import SocialHubKit
import Vision

/// One frame reduced to what the liveness check needs.
struct FaceReading: Sendable {
    var faces: Int
    var landmarks: FivePoints?
    var brightness: Double
    var width: Double
    var height: Double
}

enum FaceVision {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// Faces in an image (raw, unmirrored, up orientation) → reading. Landmarks: the eye centres
    /// sorted by image x (image-left first, the person's right eye), the lowest point of the nose
    /// crest as the nose tip, and the outer-lip corners.
    static func read(_ image: CIImage) -> FaceReading {
        let extent = image.extent
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: image, orientation: .up, options: [:])
        try? handler.perform([request])
        let faces = request.results ?? []
        let width = extent.width, height = extent.height
        guard faces.count == 1, let face = faces.first, let marks = face.landmarks,
              let points = fivePoints(marks, size: CGSize(width: width, height: height)) else {
            return FaceReading(faces: faces.count, landmarks: nil, brightness: brightness(image, rect: extent), width: width, height: height)
        }
        // Vision boxes are normalized with a lower-left origin.
        let box = VNImageRectForNormalizedRect(face.boundingBox, Int(width), Int(height))
        return FaceReading(faces: 1, landmarks: points, brightness: brightness(image, rect: box.intersection(extent)), width: width, height: height)
    }

    static func fivePoints(_ marks: VNFaceLandmarks2D, size: CGSize) -> FivePoints? {
        // `pointsInImage` uses a lower-left origin: flip to y down like the web.
        func pts(_ region: VNFaceLandmarkRegion2D?) -> [FacePoint] {
            (region?.pointsInImage(imageSize: size) ?? []).map { FacePoint(x: Double($0.x), y: Double(size.height - $0.y)) }
        }
        func centre(_ p: [FacePoint]) -> FacePoint? {
            p.isEmpty ? nil : FacePoint(x: p.map(\.x).reduce(0, +) / Double(p.count), y: p.map(\.y).reduce(0, +) / Double(p.count))
        }
        let pupilA = centre(pts(marks.leftPupil)) ?? centre(pts(marks.leftEye))
        let pupilB = centre(pts(marks.rightPupil)) ?? centre(pts(marks.rightEye))
        let crest = pts(marks.noseCrest)
        let nose = crest.max(by: { $0.y < $1.y }) ?? centre(pts(marks.nose))
        let lips = pts(marks.outerLips)
        guard let a = pupilA, let b = pupilB, let nose, let ml = lips.min(by: { $0.x < $1.x }),
              let mr = lips.max(by: { $0.x < $1.x }) else { return nil }
        let eyes = a.x <= b.x ? [a, b] : [b, a]
        return [eyes[0], eyes[1], nose, ml, mr]
    }

    /// Mean luminance 0–255 of `rect` (CIAreaAverage).
    static func brightness(_ image: CIImage, rect: CGRect) -> Double {
        guard !rect.isEmpty, let filter = CIFilter(name: "CIAreaAverage") else { return 0 }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: rect), forKey: kCIInputExtentKey)
        guard let output = filter.outputImage else { return 0 }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        return 0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])
    }

    static func cgImage(_ image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent)
    }

    /// The aligned 112×112 face as planar RGB floats (web `alignedPixels`).
    static func aligned(_ image: CGImage, landmarks: FivePoints) throws -> [Float] {
        let size = FaceAlignment.size
        let m = try FaceAlignment.similarity(from: landmarks)
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let drawn: Bool = rgba.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            // Work in y-down coordinates like the web canvas: flip the context, apply the
            // similarity transform, then draw the image upright in its own pixel space.
            ctx.translateBy(x: 0, y: CGFloat(size))
            ctx.scaleBy(x: 1, y: -1)
            ctx.concatenate(CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]))
            let h = CGFloat(image.height)
            ctx.translateBy(x: 0, y: h)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: h))
            return true
        }
        guard drawn else { throw CoreError("invalid_face_pixels") }
        return FaceAlignment.planarRGB(rgba)
    }
}

/// The front camera: frames to `onFrame` on a background queue (the image is raw, unmirrored,
/// rotated upright). The preview is mirrored by the view.
final class FaceCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dev.socialhub.face-camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    /// Called per frame (on the camera queue) with the reading and the frame.
    var onFrame: ((FaceReading, CIImage) -> Void)?

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start() throws {
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)
        guard let device else { throw CoreError("camera_missing") }
        session.beginConfiguration()
        session.sessionPreset = .vga640x480
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw CoreError("camera_failed") }
            session.addInput(input)
        } catch let error as CoreError {
            session.commitConfiguration()
            throw error
        } catch {
            session.commitConfiguration()
            throw CoreError("camera_failed")
        }
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { session.commitConfiguration(); throw CoreError("camera_failed") }
        session.addOutput(output)
        if let connection = output.connection(with: .video) {
            #if os(iOS)
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            #endif
            if connection.isVideoMirroringSupported { connection.automaticallyAdjustsVideoMirroring = false; connection.isVideoMirrored = false }
        }
        session.commitConfiguration()
        queue.async { [session] in session.startRunning() }
    }

    func stop() {
        output.setSampleBufferDelegate(nil, queue: nil)
        queue.async { [session] in
            session.stopRunning()
            for input in session.inputs { session.removeInput(input) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        onFrame?(FaceVision.read(image), image)
    }
}

/// UI tests: a synthetic head (web tests/verification-helpers.ts) that follows the on-screen
/// prompts by itself. The five points are projected from a 3D face; the head is drawn by the view.
struct FakeHead: Sendable, Equatable {
    var yaw = 0.0
    var pitch = 0.0
    var faces = 1

    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("-SHFakeFace") }
    static var wrongFirst: Bool { ProcessInfo.processInfo.arguments.contains("-SHFakeFaceWrong") }
    static var cameraDenied: Bool { argument("-SHFakeFaceCamera") == "denied" }
    static var match: String { argument("-SHFakeFaceMatch") ?? "match" }
    /// A replaced private picture compared with the verified one: same / different / unsure.
    static var photo: String { argument("-SHFakePhotoMatch") ?? "same" }
    private static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }

    /// The projected five points (raw image, 640×480 frame).
    var reading: FaceReading {
        let pts: [(Double, Double, Double)] = [(-0.5, 0, 0), (0.5, 0, 0), (0, 0.55, 0.55), (-0.4, 1.1, 0.1), (0.4, 1.1, 0.1)]
        let ry = yaw * .pi / 180, rx = pitch * .pi / 180
        let marks = pts.map { x, y, z -> FacePoint in
            let x1 = x * cos(ry) + z * sin(ry), z1 = -x * sin(ry) + z * cos(ry)
            let y2 = y * cos(rx) - z1 * sin(rx)
            return FacePoint(x: 320 + x1 * 90, y: 200 + y2 * 90)
        }
        return FaceReading(faces: faces, landmarks: faces == 1 ? marks : nil, brightness: 130, width: 640, height: 480)
    }

    /// Where the scripted person looks at `elapsed` seconds, given the check's state.
    static func pose(elapsed: Double, check: LivenessCheck, promptSince: Double?, wrong: Bool) -> FakeHead {
        if case .warmup = check.phase {
            // A slow circle with the nose.
            let t = elapsed * 2.2
            return FakeHead(yaw: 17 * sin(t), pitch: 12 * cos(t))
        }
        guard let prompt = check.prompt, let since = promptSince else { return FakeHead() }
        // React after 250 ms, hold for 500 ms, then look straight again.
        let held = elapsed - since
        guard held > 0.25, held < 0.9 else { return FakeHead() }
        let direction = wrong ? prompt.opposite : prompt
        switch direction {
        case .left: return FakeHead(yaw: 28)
        case .right: return FakeHead(yaw: -28)
        case .up: return FakeHead(pitch: 24)
        case .down: return FakeHead(pitch: -24)
        }
    }
}
