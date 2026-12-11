// Web counterpart: CameraPreview in frontend/src/lib/components/PostComposer.tsx.
@preconcurrency import AVFoundation
import SwiftUI
import SocialHubKit

@MainActor
private final class PostCameraSession: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    private let session: AVCaptureSession
    let preview: AVCaptureVideoPreviewLayer
    private let queue = DispatchQueue(label: "dev.socialhub.post-camera")
    private let output = AVCapturePhotoOutput()
    private var didCapture: ((Data) -> Void)?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var previewRotation: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []
    @Published var ready = false
    @Published var error = ""

    override init() {
        let session = AVCaptureSession()
        self.session = session
        self.preview = AVCaptureVideoPreviewLayer(session: session)
        super.init()
        preview.videoGravity = .resizeAspectFill
    }

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            error = "The camera couldn’t be opened. You can choose a photo instead."
            return
        }
        guard !Task.isCancelled else { return }
        do {
            #if os(iOS)
            let selected = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video)
            #else
            let selected = AVCaptureDevice.default(for: .video)
            #endif
            guard let device = selected else { throw PostMediaError.unreadableImage }
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input), session.canAddOutput(output) else { throw PostMediaError.unreadableImage }
            session.beginConfiguration()
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            session.addInput(input)
            session.addOutput(output)
            session.commitConfiguration()
            observeSession()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                queue.async { [session] in
                    session.startRunning()
                    continuation.resume()
                }
            }
            guard !Task.isCancelled else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            rotation = coordinator
            previewRotation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                [weak self] _, change in
                guard let angle = change.newValue else { return }
                Task { @MainActor in
                    if let connection = self?.preview.connection, connection.isVideoRotationAngleSupported(angle) {
                        connection.videoRotationAngle = angle
                    }
                }
            }
            ready = session.isRunning
        } catch {
            self.error = "The camera couldn’t be opened. You can choose a photo instead."
        }
    }

    /// A runtime error or an interruption (another app took the camera, the lid closed …)
    /// clears `ready`, so Capture is disabled until the session runs again.
    private func observeSession() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [Notification.Name.AVCaptureSessionRuntimeError, .AVCaptureSessionWasInterrupted, .AVCaptureSessionDidStopRunning] {
            observers.append(center.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.ready = false
                    self?.didCapture = nil
                }
            })
        }
        for name in [Notification.Name.AVCaptureSessionInterruptionEnded, .AVCaptureSessionDidStartRunning] {
            observers.append(center.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.rotation != nil else { return }
                    self.ready = self.session.isRunning
                }
            })
        }
    }

    func stop() {
        ready = false
        didCapture = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        previewRotation = nil
        rotation = nil
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func capture(_ completion: @escaping (Data) -> Void) {
        guard ready, didCapture == nil else { return }
        // capturePhoto raises an exception without an active, enabled video connection.
        guard session.isRunning, let connection = output.connection(with: .video), connection.isActive, connection.isEnabled else {
            ready = false
            error = "Couldn’t capture a photo. Try again or choose a photo."
            return
        }
        didCapture = completion
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let bytes = photo.fileDataRepresentation()
        Task { @MainActor in
            let callback = didCapture
            didCapture = nil
            if let bytes, error == nil { callback?(bytes) }
            else { self.error = "Couldn’t capture a photo. Try again or choose a photo." }
        }
    }
}

@MainActor
struct PostCamera: View {
    @Environment(\.theme) private var theme
    @StateObject private var camera = PostCameraSession()
    let onPhoto: (Data) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if camera.error.isEmpty {
                PostCameraSurface(cameraLayer: camera.preview)
                    .frame(height: 200)
                    .background(theme.surfaceStrong)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text(camera.error).font(.lexend(14)).foregroundStyle(theme.accent)
            }
            HStack(spacing: 6) {
                if camera.error.isEmpty {
                    Button(L10n.Composer.capturePhoto) { camera.capture(onPhoto) }
                        .buttonStyle(.pressable)
                        .disabled(!camera.ready)
                }
                Button(L10n.Composer.closeCamera, action: onClose).buttonStyle(.pressable)
            }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
    }
}

#if os(iOS)
import UIKit

private struct PostCameraSurface: UIViewRepresentable {
    let cameraLayer: AVCaptureVideoPreviewLayer

    func makeUIView(context: Context) -> Preview {
        Preview(cameraLayer: cameraLayer)
    }

    func updateUIView(_ view: Preview, context: Context) {}

    final class Preview: UIView {
        private let cameraLayer: AVCaptureVideoPreviewLayer

        init(cameraLayer: AVCaptureVideoPreviewLayer) {
            self.cameraLayer = cameraLayer
            super.init(frame: .zero)
            layer.addSublayer(cameraLayer)
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            cameraLayer.frame = bounds
        }
    }
}
#elseif os(macOS)
import AppKit

private struct PostCameraSurface: NSViewRepresentable {
    let cameraLayer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> Preview {
        let view = Preview()
        view.wantsLayer = true
        view.layer = cameraLayer
        return view
    }

    func updateNSView(_ view: Preview, context: Context) {}

    final class Preview: NSView {}
}
#endif
