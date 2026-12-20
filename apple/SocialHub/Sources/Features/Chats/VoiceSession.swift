// The voice message being recorded, kept at app level (docs/specs/chat-files.md "Recording while
// you move around"): it starts in a chat, keeps running while you switch tabs or open other chats
// (and, with the `audio` background mode, while the app is in the background, with iOS's red
// recording indicator), and the recording pill (VoiceRecordingPill) shows it on every screen. One
// recording at a time; starting a call or another recording asks to finish this one first.
//
// The recorder writes CAF files into a working folder in the temporary folder (Data Protection,
// excluded from backups) as it goes. When the recording pauses, stops or the app goes to the
// background without recording, its files and a small JSON note of its chat are sealed into
// `SealedFolder(purpose: "voice-drafts")` (Application Support/SocialHub/voice-drafts/, Keychain
// `dev.socialhub.voice-drafts`; blob names are hashes, never the chat id) and the working files go;
// Resume and a restored draft decrypt them into the working folder again. A recording cut off by a
// closed app is sealed at the next launch and comes back as a draft in that chat. Drafts never
// leave the device; sending encrypts them like any voice message. Signing out or deleting the
// account removes them. An older build's plaintext Application Support/VoiceDrafts/ is sealed once
// and shredded (docs/legal/data-inventory.md section 1).
//
// Web counterpart: frontend/src/lib/voice-session.ts
import AVFoundation
import CryptoKit
import Foundation
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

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
        /// What Send sends: the recording with long pauses shortened (`pausesRemoved`), else the original.
        var upload: ChatFileUpload
        /// Restored from a draft after the app was closed mid-recording.
        var recovered: Bool
    }

    private(set) var live: Live? { didSet { onLiveChange(live) } }
    /// The recording's Live Activity (iOS).
    @ObservationIgnored var onLiveChange: (Live?) -> Void = { _ in }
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
    /// Where the recorder writes (temporary, protected, no backup).
    let folder: URL
    /// Where drafts are kept sealed; nil keeps nothing beyond the working files (the post recorder).
    let drafts: SealedFolder?
    private let synthetic: Bool
    @ObservationIgnored private var background: NSObjectProtocol?

    /// A recorder without kept drafts (the post audio recorder): working files only.
    convenience init(folder: URL, synthetic: Bool = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")) {
        self.init(folder: folder, drafts: nil, synthetic: synthetic)
    }

    init(folder: URL, drafts: SealedFolder?, legacy: URL? = nil,
         synthetic: Bool = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")) {
        self.folder = folder
        self.drafts = drafts
        self.synthetic = synthetic
        if let drafts {
            if let legacy { Self.migrateLegacy(legacy, into: drafts) }
            // A recording cut off by a closed app: sealed now, restored when its chat opens.
            Self.sealLeftovers(folder, into: drafts)
        }
        #if canImport(UIKit)
        let backgroundName = UIApplication.didEnterBackgroundNotification
        #elseif canImport(AppKit)
        let backgroundName = NSApplication.didHideNotification
        #endif
        background = NotificationCenter.default.addObserver(forName: backgroundName, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sealIdleDrafts() }
        }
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

    private func audioURL(_ chatId: String) -> URL { Self.audioURL(folder, chatId) }
    nonisolated private static func audioURL(_ folder: URL, _ chatId: String) -> URL {
        folder.appendingPathComponent("\(VoiceSessionLogic.draftName(chatId: chatId)).caf")
    }

    /// The draft's sealed blob names: `<hash>-meta`, `<hash>-0` (the first CAF), `<hash>-<n>` (segment n).
    nonisolated private static func blob(_ chatId: String, _ part: String) -> String {
        let hash = SHA256.hash(data: Data(VoiceSessionLogic.draftName(chatId: chatId).utf8)).prefix(16)
        return hash.map { String(format: "%02x", $0) }.joined() + "-" + part
    }

    private func writeMeta(_ meta: VoiceSessionLogic.DraftMeta) {
        guard let drafts, let data = try? JSONEncoder().encode(meta) else { return }
        try? drafts.write(data, name: Self.blob(meta.chatId, "meta"))
    }

    private func readMeta(_ chatId: String) -> VoiceSessionLogic.DraftMeta? {
        drafts?.read(Self.blob(chatId, "meta")).flatMap { try? JSONDecoder().decode(VoiceSessionLogic.DraftMeta.self, from: $0) }
    }

    private func dropDraft(_ chatId: String) {
        Self.removeWorking(folder, chatId)
        guard let drafts else { return }
        let prefix = Self.blob(chatId, "")
        for name in drafts.names() where name.hasPrefix(prefix) { drafts.remove(name) }
    }

    /// The working folder: Data Protection until first unlock (a call can pause the recording on
    /// a locked phone and the draft must still be read), excluded from backups.
    nonisolated static func prepareWorkingFolder(_ folder: URL) throws {
        try SecureStore.prepare(folder)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: folder.path)
        #endif
    }

    nonisolated private static func removeWorking(_ folder: URL, _ chatId: String) {
        let audio = audioURL(folder, chatId)
        try? FileManager.default.removeItem(at: audio)
        try? FileManager.default.removeItem(at: VoiceRecorder.segmentsFolder(audio))
    }

    /// The working CAF files of a draft, in order (`0` is the first file, then the segments).
    nonisolated private static func workingFiles(_ audio: URL) -> [(Int, URL)] {
        guard FileManager.default.fileExists(atPath: audio.path) else { return [] }
        let segments = ((try? FileManager.default.contentsOfDirectory(at: VoiceRecorder.segmentsFolder(audio), includingPropertiesForKeys: nil)) ?? [])
            .compactMap { url in Int(url.deletingPathExtension().lastPathComponent).map { ($0, url) } }
        return [(0, audio)] + segments.sorted { $0.0 < $1.0 }
    }

    /// Seals a draft's working files and removes them; false (files kept) when sealing failed.
    @discardableResult
    nonisolated private static func sealWorking(_ folder: URL, _ chatId: String, into drafts: SealedFolder) -> Bool {
        let files = workingFiles(audioURL(folder, chatId))
        guard !files.isEmpty else { return true }
        var written: Set<String> = []
        for (index, url) in files {
            guard let data = try? Data(contentsOf: url), (try? drafts.write(data, name: blob(chatId, String(index)))) != nil else { return false }
            written.insert(blob(chatId, String(index)))
        }
        let prefix = blob(chatId, "")
        for name in drafts.names() where name.hasPrefix(prefix) && name != blob(chatId, "meta") && !written.contains(name) {
            drafts.remove(name)
        }
        removeWorking(folder, chatId)
        return true
    }

    /// Decrypts a sealed draft into the working folder (Resume, restoring a draft); false if none.
    @discardableResult
    nonisolated private static func unsealWorking(_ folder: URL, _ chatId: String, from drafts: SealedFolder) -> Bool {
        let audio = audioURL(folder, chatId)
        if FileManager.default.fileExists(atPath: audio.path) { return true }
        let prefix = blob(chatId, "")
        let parts = drafts.names().filter { $0.hasPrefix(prefix) }.compactMap { Int($0.dropFirst(prefix.count)) }.sorted()
        guard parts.first == 0 else { return false }
        do {
            try prepareWorkingFolder(folder)
            for index in parts {
                guard let data = drafts.read(blob(chatId, String(index))) else { throw CoreError("secure_store_missing") }
                let target = index == 0 ? audio : VoiceRecorder.segmentsFolder(audio).appendingPathComponent("\(index).caf")
                if index != 0 { try prepareWorkingFolder(target.deletingLastPathComponent()) }
                try data.write(to: target, options: SecureStore.writeOptions)
            }
            return true
        } catch {
            removeWorking(folder, chatId)
            return false
        }
    }

    /// Seals the working files of a paused or stopped draft (not one being recorded).
    private func sealIdle(_ chatId: String) {
        guard let drafts, live?.chatId != chatId || live?.phase == .paused else { return }
        Self.sealWorking(folder, chatId, into: drafts)
    }

    /// The app went to the background: every draft that isn't being recorded is sealed.
    private func sealIdleDrafts() {
        guard let drafts, !synthetic else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasSuffix(".caf") {
            guard let meta = readMeta(Self.chatId(fromDraftFile: name)) else { continue }
            if live?.chatId == meta.chatId, live?.phase != .paused { continue }
            Self.sealWorking(folder, meta.chatId, into: drafts)
        }
    }

    /// The chat id a working CAF's name was made from (`VoiceSessionLogic.draftName`, URL-safe base64).
    nonisolated private static func chatId(fromDraftFile name: String) -> String {
        var base = String(name.dropLast(".caf".count)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base.count % 4 != 0 { base += "=" }
        return Data(base64Encoded: base).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Launch: working files a closed app left are sealed as drafts (their note was sealed while
    /// recording); files without a note are removed.
    nonisolated private static func sealLeftovers(_ folder: URL, into drafts: SealedFolder) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names {
            guard name.hasSuffix(".caf") else {
                if !name.hasSuffix(".segments") { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
                continue
            }
            let chatId = chatId(fromDraftFile: name)
            if chatId.isEmpty || !drafts.exists(blob(chatId, "meta")) || !sealWorking(folder, chatId, into: drafts) {
                SecureStore.shred(folder.appendingPathComponent(name))
                SecureStore.shred(VoiceRecorder.segmentsFolder(folder.appendingPathComponent(name)))
            }
        }
    }

    /// An older build's plaintext drafts (Application Support/VoiceDrafts): sealed, then shredded.
    nonisolated private static func migrateLegacy(_ legacy: URL, into drafts: SealedFolder) {
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: legacy.path)) ?? []
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: legacy.appendingPathComponent(name)),
                  let meta = try? JSONDecoder().decode(VoiceSessionLogic.DraftMeta.self, from: data) else { continue }
            let files = workingFiles(audioURL(legacy, meta.chatId))
            guard !files.isEmpty else { continue }
            try? drafts.write(data, name: blob(meta.chatId, "meta"))
            for (index, url) in files {
                if let audio = try? Data(contentsOf: url) { try? drafts.write(audio, name: blob(meta.chatId, String(index))) }
            }
        }
        SecureStore.shred(legacy)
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
        // A full minute: the haptic pulses (the timer pulses from the same elapsed time).
        if let minute = VoiceSessionLogic.minuteMark(previous: live?.elapsed ?? 0, elapsed: current.elapsed) {
            Haptics.minuteMark(minute)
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
                if let chatId = live?.chatId { sealIdle(chatId) }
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
        let chatId = current.chatId
        transition = Task { @MainActor in
            do {
                if let drafts { Self.unsealWorking(folder, chatId, from: drafts) }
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
            sealIdle(current.chatId)
            return preview
        } catch {
            guard self.source === source else { return nil }
            // The CAF files stay as the draft (sealed).
            endLive()
            sealIdle(current.chatId)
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
        // Use the original when pause shortening returns no result.
        return Preview(upload: shortened?.upload ?? upload, recovered: recovered)
    }

    /// Cancel: the recording is discarded (nothing kept).
    func cancel() {
        guard let current = live else { return }
        let pending = current.phase == .starting ? transition : nil
        source?.cancel()
        endLive()
        if let drafts { drafts.remove(Self.blob(current.chatId, "meta")) }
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
              let drafts, let meta = readMeta(chatId) else { return }
        let audio = audioURL(chatId)
        guard drafts.exists(Self.blob(chatId, "0")) || FileManager.default.fileExists(atPath: audio.path) else { dropDraft(chatId); return }
        restoring.insert(chatId)
        let folder = folder
        Task { @MainActor in
            defer { restoring.remove(chatId) }
            do {
                let upload = try await Task.detached {
                    guard Self.unsealWorking(folder, chatId, from: drafts) else { throw CoreError("secure_store_missing") }
                    // The decrypted working copy is sealed again (and removed) once the preview is ready.
                    defer { Self.sealWorking(folder, chatId, into: drafts) }
                    return try VoiceRecorder.prepare(audio, fallback: meta.elapsed)
                }.value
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
            drafts?.clear()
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
