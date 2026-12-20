// Every change of the app's audio session goes through here, OFF the main thread.
//
// Marco, 5 Dec 2026: TestFlight 202612041029 hung the UI for 971 ms when a play button called
// AVAudioPlayer.play() on the main thread; the implicit session activation is a synchronous XPC
// call to the audio server (AudioSessionSetActive → mach_msg). So: callers ask for a use, this
// sets the category and activates on its own serial queue, and only then do they start playback
// or recording. The UI updates optimistically meanwhile.
//
// Uses:
// - `.voice`: voice message playback (spoken audio, plays through the silent switch like other
//   messengers).
// - `.recording`: voice message recording (play and record, speaker, Bluetooth).
// - `.video`: the full-screen viewer, with sound (like Instagram: plays through the silent switch).
// Muted players use the ambient category. They never explicitly activate the session.
// - The voice recorder itself (VoiceRecorder) is created, started, paused and stopped on the same
//   queue: a mic tap hung for 588 ms with AVAudioRecorder.prepareToRecord()/record() on the main
//   thread (Marco, 7 Dec 2026). A chat with the mic button reads the permission ahead of time.
// Calls are not here: CallKit owns their session (CallKitController's didActivate/didDeactivate).
import AVFoundation
import Foundation

/// The UI can keep an opaque handle. Only the audio queue can read or release its recorder.
final class RecorderHandle: @unchecked Sendable {
    fileprivate var recorder: AVAudioRecorder?
    fileprivate init(_ recorder: AVAudioRecorder) { self.recorder = recorder }
}

enum AudioSessionGate {
    enum Use: Equatable, Sendable { case voice, readAloud, recording, video, chatVideo }
    enum RecordAccess: Sendable { case granted, denied, undetermined }

    struct RecorderSample: Sendable {
        var elapsed: TimeInterval
        var level: Double
        var recording: Bool
    }

    private static let queue = DispatchQueue(label: "dev.socialhub.audio-session", qos: .userInitiated)
    /// Only read and written on `queue`: the session was activated by the gate and not released.
    nonisolated(unsafe) private static var activeUse: Use?
    nonisolated(unsafe) private static var callActive = false
    nonisolated(unsafe) private static var recorderInUse: RecorderHandle?

    /// Run `work` on the gate's queue, after every session change asked for before it.
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            queue.async { continuation.resume(with: Result { try autoreleasepool(invoking: work) }) }
        }
    }

    #if os(iOS)
    /// Set the category for `use`, skipping the call to the audio server when it is already set.
    private static func configure(_ use: Use) throws {
        let session = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions
        switch use {
        case .voice, .readAloud: (category, mode, options) = (.playback, .spokenAudio, [])
        case .recording: (category, mode, options) = (.playAndRecord, .spokenAudio, [.defaultToSpeaker, .allowBluetooth])
        case .video, .chatVideo: (category, mode, options) = (.playback, .moviePlayback, [])
        }
        guard session.category != category || session.mode != mode || session.categoryOptions != options else { return }
        try session.setCategory(category, mode: mode, options: options)
    }

    private static func configureAmbientIfIdle() {
        guard activeUse == nil, !callActive, !callPending else { return }
        let session = AVAudioSession.sharedInstance()
        guard session.category != .ambient || session.mode != .default else { return }
        try? session.setCategory(.ambient, mode: .default)
    }

    static func setCallActive(_ active: Bool) {
        queue.async {
            callActive = active
            if !active { configureAmbientIfIdle() }
        }
    }

    /// A call is being started or answered (CallKitController set its category, CallKit has not
    /// activated the session yet): nothing here may switch back to ambient meanwhile (owner,
    /// 13 Dec 2026: a call answered on the lock screen had an ambient session, no audio).
    nonisolated(unsafe) private static var callPending = false
    static func setCallPending(_ pending: Bool) {
        // Marked before the caller sets the call category, so an ambient switch queued earlier
        // cannot undo it; cleared asynchronously.
        if pending { queue.sync { callPending = true } } else { queue.async { callPending = false; configureAmbientIfIdle() } }
    }
    #endif

    static func configureAtLaunch() {
        #if os(iOS)
        queue.async { configureAmbientIfIdle() }
        #endif
    }

    static func prepareMutedPlayback() async {
        #if os(iOS)
        try? await run { configureAmbientIfIdle() }
        #endif
    }

    /// Set the category for `use` and activate the session, off the main thread.
    static func activate(_ use: Use) async throws {
        #if os(iOS)
        try Task.checkCancellation()
        try await run {
            guard recorderInUse == nil, !callActive, !callPending else { return }
            try configure(use)
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                activeUse = use
            } catch {
                configureAmbientIfIdle()
                throw error
            }
        }
        #endif
    }

    /// Like `activate`, ignoring failures (playback still works with the session as it is).
    static func prepare(_ use: Use) async { try? await activate(use) }

    /// Give the audio back to other apps when the recorder does not own it.
    static func release(_ use: Use? = nil) {
        #if os(iOS)
        queue.async { releaseOnQueue(use) }
        #endif
    }

    private static func releaseOnQueue(_ use: Use? = nil) {
        #if os(iOS)
        guard recorderInUse == nil, let activeUse, use == nil || use == activeUse else { return }
        if !callActive && !callPending {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
        self.activeUse = nil
        configureAmbientIfIdle()
        #endif
    }

    // MARK: Voice recording

    /// The microphone permission, read off the main thread (it is a call to the audio server).
    static func recordAccess() async -> RecordAccess {
        #if os(iOS)
        let value = (try? await run { () -> RecordAccess in
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            default: return .undetermined
            }
        }) ?? .undetermined
        return value
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .undetermined
        }
        #endif
    }

    /// Read microphone permission ahead of a tap without changing the app's audio category.
    static func prewarmRecording() {
        #if os(iOS)
        queue.async { _ = AVAudioApplication.shared.recordPermission }
        #endif
    }

    /// Activate the session for recording, then create the recorder and start it, all on the
    /// gate's queue: none of it may block the main thread.
    static func startRecorder(url: URL, settings: [String: Any]) async throws -> RecorderHandle {
        nonisolated(unsafe) let settings = settings
        #if os(iOS)
        // A call that has just ended (or was cancelled) tears CallKit and WebRTC down in the
        // background; the recorder takes the audio session only after that, never in the middle
        // of it (leave a voice message right after an unanswered call). It waits at most 4 s.
        CallTonePlayer.shared.suspend(true)
        var waited = 0
        while waited < 40, (try? await run { callActive || callPending }) == true {
            try await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        #endif
        do {
            return try await startRecorderNow(url: url, settings: settings)
        } catch {
            #if os(iOS)
            CallTonePlayer.shared.suspend(false)
            #endif
            throw error
        }
    }

    private static func startRecorderNow(url: URL, settings: [String: Any]) async throws -> RecorderHandle {
        nonisolated(unsafe) let settings = settings
        return try await run {
            guard recorderInUse == nil else { throw VoiceRecorder.RecorderError.failed }
            #if os(iOS)
            guard !callActive, !callPending else { throw VoiceRecorder.RecorderError.failed }
            try configure(.recording)
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                activeUse = .recording
            } catch {
                configureAmbientIfIdle()
                throw error
            }
            #endif
            do {
                // Protected and excluded from backups; sealed into the drafts when it pauses or stops.
                try VoiceSession.prepareWorkingFolder(url.deletingLastPathComponent())
                let recorder = try AVAudioRecorder(url: url, settings: settings)
                recorder.isMeteringEnabled = true
                recorder.prepareToRecord()
                guard recorder.record() else { throw VoiceRecorder.RecorderError.failed }
                let handle = RecorderHandle(recorder)
                recorderInUse = handle
                return handle
            } catch {
                releaseOnQueue()
                throw error
            }
        }
    }

    static func recorderSample(_ handle: RecorderHandle) async -> RecorderSample? {
        try? await run { () -> RecorderSample? in
            guard let recorder = handle.recorder else { return nil }
            let elapsed = recorder.currentTime
            guard recorder.isRecording else { return RecorderSample(elapsed: elapsed, level: 0, recording: false) }
            recorder.updateMeters()
            let level = max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 50) / 50))
            return RecorderSample(elapsed: elapsed, level: level, recording: true)
        }
    }

    /// Enqueue closing before the UI can request another recording or read the finished file.
    static func closeRecorder(_ handle: RecorderHandle, discard: Bool = false) {
        queue.async {
            autoreleasepool {
                guard recorderInUse === handle, let recorder = handle.recorder else { return }
                recorder.stop()
                if discard { recorder.deleteRecording() }
                handle.recorder = nil
                recorderInUse = nil
                releaseOnQueue()
                #if os(iOS)
                CallTonePlayer.shared.suspend(false)
                #endif
            }
        }
    }
}
