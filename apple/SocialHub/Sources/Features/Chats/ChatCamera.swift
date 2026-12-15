// The camera button in the chat composer (Signal's layout: emoji/sticker · camera · microphone).
// iPhone and iPad open the system camera straight away (photo and video, front/back, flash: an
// OS-owned flow, the same one the post composer uses). The Mac has no system camera sheet, so it
// gets this in-app camera: shutter (tap for a photo, hold or Video mode for a recording), a
// switch between the cameras it has (no flash on a Mac). The result goes into the normal media
// preview and the end-to-end encrypted send path; nothing is stored or uploaded here.
//
// Web counterpart: frontend/src/lib/components/ChatCamera.tsx
@preconcurrency import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct ChatCameraRequest: Identifiable {
    let id = UUID()
    /// "Leave a video message" after an unanswered video call (LeaveMessage.swift): the front
    /// camera in video mode, at most this many seconds (nil: the normal camera).
    var messageSeconds: Int?
}

enum ChatCameraAccess {
    /// A camera to open: the iPhone's or iPad's, a Mac's built-in or connected one. The simulator
    /// has none (UI tests pass `-SHTestChatCamera`).
    static var available: Bool {
        if ProcessInfo.processInfo.arguments.contains("-SHTestChatCamera") { return true }
        #if os(iOS)
        return UIImagePickerController.isSourceTypeAvailable(.camera)
        #else
        return AVCaptureDevice.default(for: .video) != nil
            || !AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified).devices.isEmpty
        #endif
    }

    static var denied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .denied || status == .restricted
    }

    #if os(iOS)
    static var deniedText: String { L10n.Chats.cameraDeniedIos }
    #else
    static var deniedText: String { L10n.Chats.cameraDeniedMac }
    #endif
}

#if os(iOS)
import UIKit

/// iPhone and iPad: the system camera (photo and video, front/back, flash). The microphone is
/// asked for by the system when a video starts; refused, the video is recorded without sound.
struct ChatCameraView: View {
    let onPhoto: (Data) -> Void
    let onVideo: (URL) -> Void
    let onClose: () -> Void
    var messageSeconds: Int?

    var body: some View {
        SystemPostCamera(onPhoto: onPhoto, onVideo: onVideo, onClose: onClose, videoMessageSeconds: messageSeconds)
            .ignoresSafeArea()
            .accessibilityIdentifier("chat-camera")
    }
}
#elseif os(macOS)
import AppKit
import AVKit

@MainActor
private final class MacCameraSession: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    private let session = AVCaptureSession()
    let preview: AVCaptureVideoPreviewLayer
    private let queue = DispatchQueue(label: "dev.socialhub.chat-camera")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var onPhoto: ((Data) -> Void)?
    private var onVideo: ((URL) -> Void)?
    @Published var ready = false
    @Published var recording = false
    @Published var silent = false
    @Published var error = ""
    @Published var cameras: [AVCaptureDevice] = []
    @Published var current: AVCaptureDevice?

    override init() {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init()
        preview.videoGravity = .resizeAspectFill
    }

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            error = ChatCameraAccess.deniedText
            return
        }
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified).devices
        guard let device = AVCaptureDevice.default(for: .video) ?? cameras.first else {
            error = L10n.Chats.cameraMissingMac
            return
        }
        guard !Task.isCancelled else { return }
        if videoInput == nil { select(device) }
        if !session.outputs.contains(photoOutput) {
            guard session.canAddOutput(photoOutput) else { error = L10n.Chats.cameraOpenFailed; return }
            session.beginConfiguration()
            session.addOutput(photoOutput)
            if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
            session.commitConfiguration()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [session] in
                session.startRunning()
                continuation.resume()
            }
        }
        ready = session.isRunning && videoInput != nil
        if !ready, error.isEmpty { error = L10n.Chats.cameraPossiblyInUse }
    }

    func select(_ device: AVCaptureDevice) {
        guard !recording, let input = try? AVCaptureDeviceInput(device: device) else {
            if videoInput == nil { error = L10n.Chats.cameraPossiblyInUse }
            return
        }
        session.beginConfiguration()
        let previous = videoInput
        if let previous { session.removeInput(previous) }
        if session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
            current = device
        } else if let previous, session.canAddInput(previous) {
            session.addInput(previous)
        }
        session.commitConfiguration()
    }

    func flip() {
        guard cameras.count > 1, let current, let index = cameras.firstIndex(where: { $0.uniqueID == current.uniqueID }) else { return }
        select(cameras[(index + 1) % cameras.count])
    }

    func photo(_ done: @escaping (Data) -> Void) {
        guard ready, !recording, onPhoto == nil, let connection = photoOutput.connection(with: .video), connection.isActive else { return }
        onPhoto = done
        photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let bytes = photo.fileDataRepresentation()
        Task { @MainActor in
            let callback = onPhoto
            onPhoto = nil
            if let bytes, error == nil { callback?(bytes) } else { self.error = L10n.Chats.cameraCaptureFailed }
        }
    }

    /// Sound is asked for only now; refused, the video is recorded without it and the camera says so.
    func startVideo(limit: Int? = nil, _ done: @escaping (URL) -> Void) async {
        guard ready, !recording, session.outputs.contains(movieOutput) else { return }
        if await AVCaptureDevice.requestAccess(for: .audio), let mic = AVCaptureDevice.default(for: .audio),
           let input = try? AVCaptureDeviceInput(device: mic), audioInput == nil, session.canAddInput(input) {
            session.beginConfiguration()
            session.addInput(input)
            session.commitConfiguration()
            audioInput = input
            silent = false
        } else if audioInput == nil {
            silent = true
        }
        guard ready, !Task.isCancelled, !recording else { return }
        onVideo = done
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        movieOutput.maxRecordedDuration = CMTime(seconds: limit.map { Double($0) } ?? PostMediaLimits.maxVideoSeconds, preferredTimescale: 1)
        movieOutput.startRecording(to: file, recordingDelegate: self)
        recording = true
    }

    func finishVideo() {
        if movieOutput.isRecording { movieOutput.stopRecording() }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        // The recording ending at the time limit reports an error too, with the file intact.
        let saved = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        Task { @MainActor in
            recording = false
            let callback = onVideo
            onVideo = nil
            if saved, let callback { callback(outputFileURL) }
            else {
                try? FileManager.default.removeItem(at: outputFileURL)
                if callback != nil { self.error = L10n.Chats.cameraRecordingFailed }
            }
        }
    }

    func stop() {
        ready = false
        onPhoto = nil
        onVideo = nil
        if movieOutput.isRecording { movieOutput.stopRecording() }
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }
}

private struct MacCameraSurface: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.addSublayer(layer)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { layer.frame = view.bounds }
}

/// The Mac's in-app camera: photo and video.
struct ChatCameraView: View {
    @Environment(\.theme) private var theme
    @StateObject private var camera = MacCameraSession()
    @State private var video = false
    @State private var review: URL?
    @State private var player: AVPlayer?
    @State private var elapsed = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var held = false
    let onPhoto: (Data) -> Void
    let onVideo: (URL) -> Void
    let onClose: () -> Void
    /// A video message (LeaveMessage.swift): Video mode with a review and a recording limit.
    var messageSeconds: Int?
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).padding(.bottom, 80)
            } else if camera.error.isEmpty {
                MacCameraSurface(layer: camera.preview).ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Text(camera.error).font(.lexend(15)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .accessibilityIdentifier("chat-camera-error")
                }.padding(24)
            }
            VStack {
                HStack {
                    control("xmark", L10n.Chats.a11yCloseCamera, id: "chat-camera-close") { onClose() }.disabled(messageSeconds == nil && camera.recording)
                    Spacer()
                    if camera.recording {
                        Text("● \(String(format: "%d:%02d", elapsed / 60, elapsed % 60))")
                            .font(.lexend(14, .semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.55)))
                            .accessibilityLabel(L10n.Chats.a11yRecordingTime).accessibilityIdentifier("chat-camera-timer")
                    }
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                Spacer()
                if camera.silent && camera.recording {
                    Text(L10n.Chats.camNoSound).font(.lexend(13)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(.black.opacity(0.55)))
                }
                if let review {
                    HStack(spacing: 12) {
                        Button(L10n.Calls.retakeVideoMessage) {
                            clearReview()
                            Task { await camera.start() }
                        }
                        .buttonStyle(.pressable)
                        Button {
                            player?.pause()
                            player = nil
                            self.review = nil
                            onVideo(review)
                            onClose()
                        } label: {
                            Text(L10n.Calls.useVideoMessage)
                                .foregroundStyle(theme.inverse)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(theme.accent))
                        }
                        .buttonStyle(.pressable)
                    }
                    .font(.lexend(14, .semibold)).foregroundStyle(.white)
                } else if let messageSeconds {
                    Text(L10n.Calls.videoMessageLimit(seconds: messageSeconds)).font(.lexend(13)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(.black.opacity(0.55)))
                        .accessibilityIdentifier("chat-camera-message")
                } else {
                    HStack(spacing: 8) {
                        mode("Photo", on: !video) { video = false }
                        mode("Video", on: video) { video = true }
                    }.disabled(camera.recording)
                }
                if review == nil {
                    HStack {
                        Color.clear.frame(width: 44, height: 44)
                        Spacer()
                        shutter
                        Spacer()
                        if camera.cameras.count > 1 {
                            control("arrow.triangle.2.circlepath.camera", L10n.Chats.a11ySwitchCamera, id: "chat-camera-flip") { camera.flip() }
                                .disabled(camera.recording)
                        } else { Color.clear.frame(width: 44, height: 44) }
                    }.padding(.horizontal, 24)
                }
            }
            .padding(16)
        }
        .task {
            if messageSeconds != nil { video = true }
            await camera.start()
        }
        .onDisappear { holdTask?.cancel(); camera.stop(); clearReview() }
        .onReceive(ticker) { _ in elapsed = camera.recording ? elapsed + 1 : 0 }
        .accessibilityIdentifier("chat-camera")
    }

    private var shutter: some View {
        ZStack {
            Circle().strokeBorder(.white, lineWidth: 4).frame(width: 72, height: 72)
            RoundedRectangle(cornerRadius: camera.recording ? 6 : 27)
                .fill(video || camera.recording ? Color(red: 0.9, green: 0.22, blue: 0.3) : .white)
                .frame(width: camera.recording ? 26 : 54, height: camera.recording ? 26 : 54)
        }
        .opacity(camera.ready ? 1 : 0.5)
        .contentShape(Circle())
        // A tap takes a photo (Video mode: starts or stops a recording); holding records while pressed.
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard messageSeconds == nil, holdTask == nil, !camera.recording, camera.ready else { return }
                held = false
                holdTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    held = true
                    await camera.startVideo(onVideo)
                }
            }
            .onEnded { _ in
                let wasHolding = held
                holdTask?.cancel(); holdTask = nil; held = false
                if wasHolding { camera.finishVideo(); return }
                tap()
            })
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(camera.recording ? L10n.Chats.a11yStopRecording : video ? L10n.Chats.a11yStartRecording : L10n.Chats.a11yTakePhoto)
        .accessibilityAction { tap() }
        .accessibilityIdentifier("chat-camera-shutter")
    }

    private func tap() {
        guard camera.ready else { return }
        if camera.recording { camera.finishVideo() }
        else if video {
            Task {
                await camera.startVideo(limit: messageSeconds) { url in
                    if messageSeconds != nil {
                        camera.stop()
                        review = url
                        player = AVPlayer(url: url)
                    } else {
                        onVideo(url)
                    }
                }
            }
        }
        else { camera.photo(onPhoto) }
    }

    private func clearReview() {
        player?.pause()
        player = nil
        if let review { try? FileManager.default.removeItem(at: review) }
        review = nil
    }

    private func control(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(Circle().fill(.black.opacity(0.5)))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func mode(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.lexend(14, on ? .semibold : .regular)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(Capsule().fill(.black.opacity(on ? 0.6 : 0.3)))
            .buttonStyle(.pressable)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("chat-camera-mode-\(title.lowercased())")
    }
}
#endif
