// Picture in Picture for video calls (docs/specs/calls.md "Picture in Picture"), iOS and iPadOS:
// leaving the app during a video call shrinks it to a floating window, like FaceTime
// (AVPictureInPictureController with a video call content source). The window shows the other
// person's camera (or their shared screen), or their name while their camera is off; tapping it
// comes back to the full call screen.
// The own camera keeps filming while the window shows: the call's capture session turns on
// multitasking camera access (iOS 18+ apps with the `voip` background mode need no entitlement;
// WebRTCCallMedia.enableBackgroundCamera) and the engine stops pausing the camera in the
// background (`CallEngine.setBackgroundCamera`). Where the device can't film in the background,
// the camera pauses as before and comes back when the person returns.
// WebRTC's Metal view isn't drawn inside the system window, so the frames go through an
// AVSampleBufferDisplayLayer (`PiPFrameRenderer`): CVPixelBuffers from the hardware decoder pass
// straight through, I420 frames (VP8) are copied into NV12 buffers.
//
// The Mac has no Picture in Picture for calls (its call window stays open beside other windows);
// the web keeps its in-page call view (docs/specs/calls.md "Differences").
#if os(iOS)
import AVKit
import AVFoundation
import SwiftUI
import UIKit
import LiveKitWebRTC
import SocialHubKit

/// Draws WebRTC frames into an AVSampleBufferDisplayLayer (works inside the PiP window).
final class PiPFrameRenderer: NSObject, LKRTCVideoRenderer, @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    private let lock = NSLock()
    private var pool: CVPixelBufferPool?
    private var poolSize = (width: 0, height: 0)
    private var rotation = 0
    var onRotation: ((Int) -> Void)?

    override init() {
        super.init()
        layer.videoGravity = .resizeAspectFill
    }

    func setSize(_ size: CGSize) {}

    func renderFrame(_ frame: LKRTCVideoFrame?) {
        guard let frame else { return }
        let buffer: CVPixelBuffer
        if let native = frame.buffer as? LKRTCCVPixelBuffer {
            buffer = native.pixelBuffer
        } else {
            let i420 = frame.buffer.toI420()
            let planes = Planes(y: i420.dataY, u: i420.dataU, v: i420.dataV,
                                strideY: Int(i420.strideY), strideU: Int(i420.strideU), strideV: Int(i420.strideV),
                                width: Int(i420.width), height: Int(i420.height),
                                chromaWidth: Int(i420.chromaWidth), chromaHeight: Int(i420.chromaHeight))
            guard let copied = withExtendedLifetime(i420, { nv12(planes) }) else { return }
            buffer = copied
        }
        let degrees = frame.rotation.rawValue
        lock.lock()
        let turned = degrees != rotation
        rotation = degrees
        lock.unlock()
        if turned { onRotation?(degrees) }
        guard let sample = Self.sample(buffer) else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }

    /// An I420 frame's planes (valid while its buffer lives).
    private struct Planes {
        let y: UnsafePointer<UInt8>, u: UnsafePointer<UInt8>, v: UnsafePointer<UInt8>
        let strideY: Int, strideU: Int, strideV: Int
        let width: Int, height: Int, chromaWidth: Int, chromaHeight: Int
    }

    /// An I420 frame copied into a pooled NV12 pixel buffer.
    private func nv12(_ i420: Planes) -> CVPixelBuffer? {
        let width = i420.width, height = i420.height
        guard width > 0, height > 0 else { return nil }
        lock.lock()
        if pool == nil || poolSize.width != width || poolSize.height != height {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            var created: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &created)
            pool = created
            poolSize = (width, height)
        }
        let pool = self.pool
        lock.unlock()
        guard let pool else { return nil }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return nil }
        CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []) }
        guard let yDest = CVPixelBufferGetBaseAddressOfPlane(out, 0)?.assumingMemoryBound(to: UInt8.self),
              let uvDest = CVPixelBufferGetBaseAddressOfPlane(out, 1)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let yDestStride = CVPixelBufferGetBytesPerRowOfPlane(out, 0)
        let uvDestStride = CVPixelBufferGetBytesPerRowOfPlane(out, 1)
        let ySrc = i420.y, uSrc = i420.u, vSrc = i420.v
        let yStride = i420.strideY, uStride = i420.strideU, vStride = i420.strideV
        for row in 0..<height {
            (yDest + row * yDestStride).update(from: ySrc + row * yStride, count: width)
        }
        let chromaWidth = i420.chromaWidth, chromaHeight = i420.chromaHeight
        for row in 0..<chromaHeight {
            let dest = uvDest + row * uvDestStride
            let u = uSrc + row * uStride, v = vSrc + row * vStride
            for column in 0..<chromaWidth {
                dest[2 * column] = u[column]
                dest[2 * column + 1] = v[column]
            }
        }
        return out
    }

    private static func sample(_ buffer: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

/// The floating window's content: the other side's video, or their name while it is off.
final class CallPiPContentController: AVPictureInPictureVideoCallViewController {
    let renderer = PiPFrameRenderer()
    private let videoView = UIView()
    private let nameLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
        nameLabel.textColor = .white
        nameLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        nameLabel.textAlignment = .center
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.5
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nameLabel)
        NSLayoutConstraint.activate([
            nameLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            nameLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            nameLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
        ])
        videoView.frame = view.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        videoView.layer.addSublayer(renderer.layer)
        view.addSubview(videoView)
        renderer.onRotation = { [weak self] degrees in
            DispatchQueue.main.async { self?.rotate(degrees) }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        renderer.layer.frame = videoView.bounds
    }

    private func rotate(_ degrees: Int) {
        videoView.transform = CGAffineTransform(rotationAngle: CGFloat(degrees) * .pi / 180)
        videoView.frame = view.bounds
    }

    func show(name: String, video: Bool, fill: Bool) {
        loadViewIfNeeded()
        nameLabel.text = name
        videoView.isHidden = !video
        renderer.layer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        if !video { renderer.layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil) }
    }
}

/// One video call's Picture in Picture: set up while the call screen shows a video call; starts
/// by itself when the person leaves the app.
@MainActor
final class CallPictureInPicture: NSObject, AVPictureInPictureControllerDelegate {
    static let shared = CallPictureInPicture()

    private var controller: AVPictureInPictureController?
    private let content = CallPiPContentController()
    private weak var source: UIView?
    private var track: LKRTCVideoTrack?
    weak var engine: CallEngine?

    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func attach(_ view: UIView) {
        guard Self.supported, source !== view else { return }
        source = view
        content.preferredContentSize = CGSize(width: 9, height: 16)
        let contentSource = AVPictureInPictureController.ContentSource(activeVideoCallSourceView: view,
                                                                       contentViewController: content)
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        self.controller = controller
    }

    func detach(_ view: UIView) {
        guard source === view else { return }
        if controller?.isPictureInPictureActive == true { return }
        controller = nil
        source = nil
        show(track: nil, name: "", fill: true)
    }

    /// What the floating window shows: the other side's screen or camera, else their name.
    func show(track: LKRTCVideoTrack?, name: String, fill: Bool) {
        if self.track !== track {
            self.track?.remove(content.renderer)
            track?.add(content.renderer)
            self.track = track
        }
        content.show(name: name, video: track != nil, fill: fill)
    }

    /// The call ended: close the window.
    func stop() {
        controller?.stopPictureInPicture()
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            engine?.setBackgroundCamera(WebRTCCallMedia.backgroundCameraSupported)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            engine?.setBackgroundCamera(false)
            if source == nil || source?.window == nil {
                show(track: nil, name: "", fill: true)
                self.controller = nil
                source = nil
            }
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        MainActor.assumeIsolated { engine?.setBackgroundCamera(false) }
    }

    /// Tapping the window: back to the full call screen.
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated {
            engine?.restore()
            completionHandler(true)
        }
    }
}

/// Behind the call screen's video: the view Picture in Picture grows out of and returns to.
struct CallPiPSource: UIViewRepresentable {
    let track: LKRTCVideoTrack?
    let name: String
    let fill: Bool
    let engine: CallEngine?

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        CallPictureInPicture.shared.engine = engine
        CallPictureInPicture.shared.attach(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        CallPictureInPicture.shared.engine = engine
        CallPictureInPicture.shared.show(track: track, name: name, fill: fill)
    }

    static func dismantleUIView(_ view: UIView, coordinator: ()) {
        CallPictureInPicture.shared.detach(view)
    }
}
#endif
