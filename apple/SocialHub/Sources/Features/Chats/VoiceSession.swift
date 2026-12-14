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
        /// What Send sends: the shortened recording, or the original when chosen or nothing was cut.
        var upload: ChatFileUpload
        /// Restored from a draft after the app was closed mid-recording.
        var recovered: Bool
        /// Long pauses were shortened on this device (VoicePauseShortener): both versions, so
        /// "Send original" can switch back (web `VoicePreview.pauses`).
        var pauses: Pauses? = nil

        struct Pauses: Equatable {
            var original: ChatFileUpload
            var shortened: ChatFileUpload
            var from: Double
            var to: Double
            var useOriginal = false
        }
    }

    private(set) var live: Live?
    private(set) var pausedPlayback: ChatFileUpload?
    private(set) var previews: [String: Preview] = [:]
    /// The "finish your voice message first" dialog.
    var blocked: VoiceSessionLogic.Block?
    /// Chats whose composer is on screen (the pill hides while its own chat's controls show).
    private(set) var shown: [String] = []

    @ObservationIgnored private var source: VoiceSource?
    @ObservationIgnored private var transition: Task<Void, Never>?
    @ObservationIgnored private var pendingCleanup: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private var interruptedDuringSetup = false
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
        try? FileManager.default.removeItem(at: VoiceRecorder.segmentsFolder(audioURL(chatId)))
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
        let cleanup = pendingCleanup
        pendingCleanup = nil
        let source: VoiceSource = synthetic ? SyntheticVoiceSource() : VoiceRecorder(url: audioURL(chatId))
        self.source = source
        transition = Task { @MainActor in
            await cleanup?.value
            guard self.source === source, !Task.isCancelled else { return }
            dropDraft(chatId)
            do {
                try await source.start()
            } catch {
                guard self.source === source else { return }
                endLive()
                notify((error as? LocalizedError)?.errorDescription ?? L10n.Voice.startFailed)
                return
            }
            // Cancelled while the microphone was starting.
            guard self.source === source, var current = self.live, current.chatId == chatId else { source.cancel(); return }
            current.phase = .recording
            self.live = current
            if interruptedDuringSetup { pause(interrupted: true) }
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
                await self.tick()
                guard !Task.isCancelled else { return }
                beats += 1
                // Note the length now and then (a recovered draft's fallback length).
                if beats % 20 == 0, let live = self.live { self.writeMeta(.init(chatId: live.chatId, title: live.title, complete: false, elapsed: live.elapsed)) }
            }
        }
    }

    private func tick() async {
        guard live?.phase == .recording, let source,
              let sample = await source.sample(), !Task.isCancelled,
              self.source === source, var current = live, current.phase == .recording else { return }
        current.elapsed = sample.elapsed
        if !sample.recording {
            live = current
            // Some route changes end capture before the interruption notification arrives.
            pause(interrupted: true)
            return
        }
        // The soft limit: what was recorded stays as the preview, ready to send.
        if current.elapsed >= ChatFilesLogic.maxVoiceSeconds {
            live = current
            if await stop() != nil { notify(VoiceSessionLogic.limitNote) }
            return
        }
        current.levels = Array((current.levels + [sample.level]).suffix(40))
        live = current
    }

    func pause() { pause(interrupted: false) }

    private func pause(interrupted: Bool) {
        guard let source, var current = live, current.phase == .recording else { return }
        source.pause()
        current.phase = .paused
        current.interrupted = interrupted
        live = current
        previewTask = Task { @MainActor in
            do {
                let upload = try await source.playback()
                guard !Task.isCancelled, self.source === source, live?.phase == .paused else { return }
                if let duration = upload.duration { live?.elapsed = duration }
                pausedPlayback = upload
            } catch {
                if !Task.isCancelled, self.source === source, live?.phase == .paused {
                    notify(L10n.Voice.prepareFailed)
                }
            }
        }
    }

    func resume() {
        guard let source, var current = live, current.phase == .paused else { return }
        previewTask?.cancel()
        interruptedDuringSetup = false
        current.phase = .starting
        live = current
        transition = Task { @MainActor in
            do {
                try await source.resume()
                guard self.source === source, var again = live else { return }
                pausedPlayback = nil
                again.phase = .recording
                again.interrupted = false
                live = again
                if interruptedDuringSetup { pause(interrupted: true) }
            } catch {
                guard self.source === source, var again = live else { return }
                again.phase = .paused
                live = again
                notify((error as? LocalizedError)?.errorDescription ?? L10n.Voice.continueFailed)
            }
        }
    }

    private func interrupted() {
        if live?.phase == .starting {
            interruptedDuringSetup = true
        } else {
            pause(interrupted: true)
        }
    }

    private func endLive() {
        transition?.cancel()
        transition = nil
        previewTask?.cancel()
        previewTask = nil
        pausedPlayback = nil
        interruptedDuringSetup = false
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
        let prepared = pausedPlayback
        previewTask?.cancel()
        current.phase = .finishing
        live = current
        do {
            let upload: ChatFileUpload
            if let prepared { upload = prepared } else { upload = try await source.stop() }
            guard self.source === source else { return nil }
            // Long pauses are shortened before the recording is shown or sent (still "finishing").
            let preview = await Self.withShortenedPauses(upload, recovered: false)
            guard self.source === source else { return nil }
            endLive()
            previews[current.chatId] = preview
            onRecorded(current.chatId, preview.upload)
            writeMeta(.init(chatId: current.chatId, title: current.title, complete: true, elapsed: upload.duration ?? current.elapsed))
            return preview
        } catch {
            guard self.source === source else { return nil }
            // The CAF files stay as the draft.
            endLive()
            notify(L10n.Voice.prepareFailed)
            return nil
        }
    }

    /// Longest wait for shortening after Stop; then the original.
    private static let shortenWait: Duration = .seconds(15)

    private static func withShortenedPauses(_ upload: ChatFileUpload, recovered: Bool) async -> Preview {
        let shortened = await withTaskGroup(of: VoicePauseShortener.Shortened?.self) { group in
            group.addTask { await VoicePauseShortener.shorten(upload) }
            group.addTask { try? await Task.sleep(for: shortenWait); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let shortened else { return Preview(upload: upload, recovered: recovered) }
        return Preview(upload: shortened.upload, recovered: recovered,
                       pauses: .init(original: upload, shortened: shortened.upload, from: shortened.from, to: shortened.to))
    }

    /// "Send original" / "Send shortened": which version of this chat's recording Send sends.
    func chooseOriginal(_ chatId: String, _ useOriginal: Bool) {
        guard var preview = previews[chatId], var pauses = preview.pauses, pauses.useOriginal != useOriginal else { return }
        pauses.useOriginal = useOriginal
        preview.upload = useOriginal ? pauses.original : pauses.shortened
        preview.pauses = pauses
        previews[chatId] = preview
        // The sender's transcript is made per version (TranscriptStore keys it by the bytes).
        onRecorded(chatId, preview.upload)
    }

    /// Cancel: the recording is discarded (nothing kept).
    func cancel() {
        guard let current = live else { return }
        let pending = current.phase == .starting ? transition : nil
        source?.cancel()
        endLive()
        try? FileManager.default.removeItem(at: metaURL(current.chatId))
        // Close before deleting the CAF or letting another recording reuse its path.
        pendingCleanup = Task { @MainActor in
            await pending?.value
            try? await AudioSessionGate.run {}
            dropDraft(current.chatId)
        }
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
                let preview = await Self.withShortenedPauses(upload, recovered: !meta.complete)
                guard live?.chatId != chatId, previews[chatId] == nil else { return }
                previews[chatId] = preview
                onRecorded(chatId, preview.upload)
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
        let cleanup = pendingCleanup
        pendingCleanup = Task { @MainActor in
            await cleanup?.value
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func showing(_ chatId: String) { shown.append(chatId) }
    func hidden(_ chatId: String) { if let index = shown.firstIndex(of: chatId) { shown.remove(at: index) } }

    /// A call rings in, is answered or is started while a voice message is being recorded (owner,
    /// 13 Dec 2026; web `pauseForCall`): the recording pauses by itself and keeps its draft; nothing
    /// blocks the call. After the call the recorder shows the paused draft (Resume, Send, Cancel).
    func pauseForCall() {
        guard live != nil else { return }
        interrupted()
    }
}
