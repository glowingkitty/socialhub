// The camera of a call (one-to-one and group media share it). Owner, 12 Dec 2026: turning the
// camera on during a call crashed the app in WebRTC's capturer (`-[AVCaptureSession
// addConnection:]` from `reconfigureCaptureSessionInput`). LiveKit's capturer:
//   - shares one AVCaptureMultiCamSession between every capturer of the app, and keeps each
//     capturer's output (and any other camera's input) in it after the capturer is gone;
//   - on a restart with another camera (front ⇄ back) leaves the old camera's connection to its
//     video output, so adding the new one throws.
// So: each capturer gets its own plain AVCaptureSession, a camera switch stops the capture before
// starting the other camera, there is one capturer at a time, and turning on, switching and
// turning off run one after another (two quick taps never start two captures).
import AVFoundation
import Foundation
import LiveKitWebRTC
import SocialHubKit

@MainActor
final class CallCamera {
    private let factory: LKRTCPeerConnectionFactory
    private let width: Int
    private let height: Int
    private let maxFps: Double
    private var capturer: LKRTCCameraVideoCapturer?
    private(set) var device: AVCaptureDevice?
    private(set) var track: LKRTCVideoTrack?

    init(factory: LKRTCPeerConnectionFactory, width: Int, height: Int, maxFps: Double) {
        self.factory = factory
        self.width = width
        self.height = height
        self.maxFps = maxFps
    }

    // MARK: one operation at a time

    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private func lock() async {
        if busy { await withCheckedContinuation { waiting.append($0) } } else { busy = true }
    }
    private func unlock() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }

    // MARK: devices

    static var canSwitch: Bool {
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        #if os(iOS)
        return devices.contains { $0.position == .front } && devices.contains { $0.position == .back }
        #else
        return devices.count > 1
        #endif
    }
    static func device(_ facing: CameraFacing) -> AVCaptureDevice? {
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        #if os(iOS)
        let position: AVCaptureDevice.Position = facing == .front ? .front : .back
        return devices.first { $0.position == position } ?? devices.first
        #else
        return devices.first
        #endif
    }
    /// The format nearest the wanted size.
    private func format(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        LKRTCCameraVideoCapturer.supportedFormats(for: device).min { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return abs(Int(da.width) - width) + abs(Int(da.height) - height)
                < abs(Int(db.width) - width) + abs(Int(db.height) - height)
        }
    }
    private func capture(_ capturer: LKRTCCameraVideoCapturer, _ device: AVCaptureDevice) async -> Bool {
        guard let format = format(for: device) else { return false }
        let deviceMax = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? maxFps
        let fps = Int(min(maxFps, deviceMax))
        return await withCheckedContinuation { done in
            capturer.startCapture(with: device, format: format, fps: fps) { error in done.resume(returning: error == nil) }
        }
    }
    private func halt(_ capturer: LKRTCCameraVideoCapturer) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in capturer.stopCapture { done.resume() } }
    }

    // MARK: on, switch, off

    /// The camera's track, filming; the running one when it already is. Nil without permission
    /// or a camera.
    func start(_ facing: CameraFacing) async -> LKRTCVideoTrack? {
        await lock()
        defer { unlock() }
        if let track, capturer != nil { return track }
        guard await AVCaptureDevice.requestAccess(for: .video), let device = Self.device(facing) else { return nil }
        let source = factory.videoSource()
        // Its own session, never LiveKit's shared multi-camera one (see the top of this file).
        let capturer = LKRTCCameraVideoCapturer(delegate: source, captureSession: AVCaptureSession())
        WebRTCCallMedia.enableBackgroundCamera(capturer)
        self.capturer = capturer
        guard await capture(capturer, device) else {
            await halt(capturer)
            self.capturer = nil
            return nil
        }
        self.device = device
        let track = factory.videoTrack(with: source, trackId: "camera")
        self.track = track
        return track
    }

    /// Films with the other camera. Nil when there is none or the camera is off.
    func switchFacing() async -> CameraFacing? {
        await lock()
        defer { unlock() }
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        guard devices.count > 1, let current = device, let capturer else { return nil }
        #if os(iOS)
        let facing: CameraFacing = current.position == .front ? .back : .front
        let position: AVCaptureDevice.Position = facing == .front ? .front : .back
        guard let next = devices.first(where: { $0.position == position }) else { return nil }
        #else
        let next = devices[((devices.firstIndex(of: current) ?? 0) + 1) % devices.count]
        let facing: CameraFacing = .front
        #endif
        // Stop first: it removes this camera's input and connection, so the other camera's can be added.
        await halt(capturer)
        if await capture(capturer, next) {
            device = next
            return facing
        }
        // The other camera failed: back to this one.
        _ = await capture(capturer, current)
        return nil
    }

    func stop() async {
        await lock()
        defer { unlock() }
        if let capturer { await halt(capturer) }
        capturer = nil
        device = nil
        track = nil
    }
}
