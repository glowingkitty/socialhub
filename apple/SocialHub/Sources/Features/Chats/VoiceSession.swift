// The voice message being recorded, kept at app level (docs/specs/chat-files.md "Recording while
// you move around"): it starts in a chat, keeps running while you switch tabs or open other chats
// (and, with the `audio` background mode, while the app is in the background, with iOS's red
// recording indicator), and the recording pill (VoiceRecordingPill) shows it on every screen. One
// recording at a time; starting a call or another recording asks to finish this one first.
//
// The recording is written to Application Support/VoiceDrafts as it goes (CAF), with a small JSON
// note of its chat; the stopped recording stays there until it is sent or deleted. Closing the app
// mid-recording leaves it as a draft that comes back in that chat. Drafts never leave the device;
// sending encrypts them like any voice message. Signing out or deleting the account removes them.
//
// Web counterpart: frontend/src/lib/voice-session.ts
import AVFoundation
import Foundation
import SocialHubKit

@MainActor
@Observable
final class VoiceSession {
    enum Phase: Equatable { case starting, recording, paused, finishing }
    struct Live: Equatable {
        var chatId: String
        var title: String
        var phase: Phase
        var elapsed: TimeInterval = 0
        var levels: [Double] = []
        /// The system took the microphone away (a call, Siri): the recording paused itself.
        var interrupted = false
    }
    struct Preview: Equatable {
        var upload: ChatFileUpload
        /// Restored from a draft after the app was closed mid-recording.
        var recovered: Bool
    }

    private(set) var live: Live?
    private(set) var previews: [String: Preview] = [:]
    /// The "finish your voice message first" dialog.
    var blocked: VoiceSessionLogic.Block?
    /// Chats whose composer is on screen (the pill hides while its own chat's controls show).
    private(set) var shown: [String] = []

    @ObservationIgnored private var source: VoiceSource?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private var restoring: Set<String> = []
    /// Toasts (AppModel.notify).
    @ObservationIgnored var notify: (String) -> Void = { _ in }
    /// A recording became sendable (Stop, or a draft restored): the sender's device transcribes it
    /// at once (TranscriptStore.beginSender; docs/specs/voice-transcription.md "C").
    @ObservationIgnored var onRecorded: (String, ChatFileUpload) -> Void = { _, _ in }
    let folder: URL
    private let synthetic: Bool

    init(folder: URL, synthetic: Bool = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")) {
        self.folder = folder
        self.synthetic = synthetic
        #if os(iOS)
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            guard began else { return }
            MainActor.assumeIsolated { self?.interrupted() }
        }
        #endif
    }

    /// The pill shows: a recording runs and its chat isn't on screen.
    var pillVisible: Bool { live.map { !shown.contains($0.chatId) } ?? false }

    // MARK: Drafts on this device

    private func audioURL(_ chatId: String) -> URL { folder.appendingPathComponent("\(VoiceSessionLogic.draftName(chatId: chatId)).caf") }
    private func metaURL(_ chatId: String) -> URL { folder.appendingPathComponent("\(VoiceSessionLogic.draftName(chatId: chatId)).json") }
    private func writeMeta(_ meta: VoiceSessionLogic.DraftMeta) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(meta).write(to: metaURL(meta.chatId), options: .atomic)
    }
    private func dropDraft(_ chatId: String) {
        try? FileManager.default.removeItem(at: audioURL(chatId))
        try? FileManager.default.removeItem(at: metaURL(chatId))
    }

    // MARK: Recording

    /// Start recording in a chat. Another chat's recording asks to finish first and nothing starts.
    func start(chatId: String, title: String) {
        if let live {
            if live.chatId != chatId { blocked = .recording }
            return
        }
        live = Live(chatId: chatId, title: title, phase: .starting)
        dropDraft(chatId)
        let source: VoiceSource = synthetic ? SyntheticVoiceSource() : VoiceRecorder(url: audioURL(chatId))
        self.source = source
        Task { @MainActor in
            do {
                try await source.start()
            } catch {
                self.source = nil
                self.live = nil
                notify((error as? LocalizedError)?.errorDescription ?? "Recording didn’t start.")
                return
            }
            // Cancelled while the microphone was starting.
            guard self.source === source, var current = self.live, current.chatId == chatId else { source.cancel(); return }
            current.phase = .recording
            self.live = current
            writeMeta(.init(chatId: chatId, title: title, complete: false, elapsed: 0))
            startTicker()
        }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            var beats = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                self.tick()
                beats += 1
                // Note the length now and then (a recovered draft's fallback length).
                if beats % 20 == 0, let live = self.live { self.writeMeta(.init(chatId: live.chatId, title: live.title, complete: false, elapsed: live.elapsed)) }
            }
        }
    }

    private func tick() {
        guard var current = live, let source, current.phase == .recording || current.phase == .paused else { return }
        current.elapsed = source.elapsed
        // The soft limit: what was recorded stays as the preview, ready to send.
        if current.elapsed >= ChatFilesLogic.maxVoiceSeconds {
            Task { if await stop() != nil { notify(VoiceSessionLogic.limitNote) } }
            return
        }
        if !source.isPaused { current.levels = Array((current.levels + [source.level()]).suffix(40)) }
        current.phase = source.isPaused ? .paused : .recording
        live = current
    }

    func pause() {
        guard let source, var current = live, current.phase == .recording else { return }
        source.pause()
        current.phase = .paused
        live = current
    }
    func resume() {
        guard let source, var current = live, current.phase == .paused else { return }
        // Optimistic: the strip shows recording at once; the session wakes off the main thread.
        current.phase = .recording
        current.interrupted = false
        live = current
        Task { @MainActor in
            do {
                try await source.resume()
            } catch {
                if var again = live, self.source === source { again.phase = .paused; live = again }
                notify((error as? LocalizedError)?.errorDescription ?? "Recording didn’t continue.")
            }
        }
    }
    private func interrupted() {
        guard var current = live, current.phase == .recording else { return }
        source?.pause()
        current.phase = .paused
        current.interrupted = true
        live = current
    }

    private func endLive() {
        ticker?.cancel()
        ticker = nil
        source = nil
        live = nil
    }

    /// Stop: the recording becomes that chat's preview (play, delete or send).
    /// Stop: the recording becomes the chat's preview (play, delete or send); nil if it failed.
    @discardableResult
    func stop() async -> Preview? {
        guard var current = live, let source, current.phase == .recording || current.phase == .paused else { return nil }
        current.phase = .finishing
        live = current
        do {
            let upload = try await source.stop()
            endLive()
            let preview = Preview(upload: upload, recovered: false)
            previews[current.chatId] = preview
            onRecorded(current.chatId, upload)
            writeMeta(.init(chatId: current.chatId, title: current.title, complete: true, elapsed: upload.duration ?? current.elapsed))
            return preview
        } catch {
            // The CAF file stays as the draft.
            endLive()
            notify("The recording couldn’t be prepared.")
            return nil
        }
    }

    /// Cancel: the recording is discarded (nothing kept).
    func cancel() {
        guard let current = live else { return }
        source?.cancel()
        endLive()
        dropDraft(current.chatId)
    }

    /// The preview was sent or deleted: forget it and its draft.
    func clearPreview(_ chatId: String) {
        previews[chatId] = nil
        dropDraft(chatId)
    }

    /// A draft left by a closed app becomes this chat's preview again.
    func restoreDraft(_ chatId: String) {
        guard live?.chatId != chatId, previews[chatId] == nil, !restoring.contains(chatId), !synthetic,
              let data = try? Data(contentsOf: metaURL(chatId)),
              let meta = try? JSONDecoder().decode(VoiceSessionLogic.DraftMeta.self, from: data) else { return }
        let audio = audioURL(chatId)
        guard FileManager.default.fileExists(atPath: audio.path) else { dropDraft(chatId); return }
        restoring.insert(chatId)
        Task { @MainActor in
            defer { restoring.remove(chatId) }
            do {
                let upload = try await Task.detached { try VoiceRecorder.prepare(audio, fallback: meta.elapsed) }.value
                guard live?.chatId != chatId, previews[chatId] == nil else { return }
                previews[chatId] = Preview(upload: upload, recovered: !meta.complete)
                onRecorded(chatId, upload)
            } catch {
                dropDraft(chatId)
                notify(VoiceSessionLogic.unrecoverable)
            }
        }
    }

    /// Sign-out or "Delete account": drafts belong to the account.
    func discardAll() {
        cancel()
        previews = [:]
        try? FileManager.default.removeItem(at: folder)
    }

    func showing(_ chatId: String) { shown.append(chatId) }
    func hidden(_ chatId: String) { if let index = shown.firstIndex(of: chatId) { shown.remove(at: index) } }

    /// Asked before a call starts or is answered: false (and the dialog) while a recording runs.
    func callAllowed() -> Bool {
        guard live != nil else { return true }
        blocked = .call
        return false
    }
}
