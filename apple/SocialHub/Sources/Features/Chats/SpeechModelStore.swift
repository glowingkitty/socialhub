// On-device transcription of voice messages (docs/specs/voice-transcription.md, Phase 2), native
// apps only. Audio and transcripts never leave the device unencrypted.
//
// THE SEAM for the voice bubble (Features/Chats/ChatFileViews.swift), on `AppModel`
// (AppModel+Transcripts.swift; the views already have `@Environment(AppModel.self) var model`):
//
//   model.transcript(for: message, index: i) -> VoiceTranscript?
//       What to show under voice message `i` of `message`: the transcript the sender sent inside
//       the message (also your own sent ones), else this account's saved one (the receiver's
//       fallback, synced end-to-end encrypted; a guest's stays on this device). nil: none (yet).
//   model.transcriptionModelState -> TranscriptionModelState   (SocialHubKit)
//       .downloading(Double)  show "Transcription model downloading" + a progress bar (0…1) where a
//                             transcript would appear (only for messages that have none yet)
//       .ready                nothing to show for the model
//       .unavailable(String)  no model (removed in Settings, failed, UI tests); show nothing
//   model.ensureTranscript(for: message, index: i)
//       Call on appear of every voice message. Received messages without a transcript are then
//       transcribed automatically on this device (queued until the model is ready), saved with the
//       encrypted owner record (`LiveSession.saveTranscript`) and appear through `transcript(for:)`.
//       Own and already transcribed messages are left alone. Cheap to call repeatedly.
//   TranscriptStore.shared.isBusy(chatId, messageId, index)   optional "Transcribing…" hint.
//
// Both stores are app-wide singletons (`SpeechModelStore.shared`, `TranscriptStore.shared`) and
// @Observable, so views reading the seam update by themselves.
//
// Voz (337 MB) and WhisperKit (216 MB) are installed only after the person grants consent.
// Downloads wait for an unmetered network. Existing installs are available immediately.
//
// Sender side: `VoiceSession` hands every stopped recording to `TranscriptStore.beginSender`, and
// `AppModel.sendChatMedia` waits for it under `SenderTranscriptRule` (at most 10 s after Stop).
// The Desert Ant SDK is imported only in SpeechEngines.swift and VozLiveTranscriber.swift (its
// modules export names such as JSONDecoder and SHA that would clash here).
import CryptoKit
import Foundation
import Observation
import SocialHubKit
import SwiftUI
import WhisperKit
#if canImport(UIKit)
import UIKit
#endif

// MARK: - The model

@MainActor @Observable
final class SpeechModelStore {
    static let shared = SpeechModelStore()

    private(set) var state: TranscriptionModelState = .unavailable("")
    private(set) var waitingForWifi = false
    private(set) var needsDownload = false
    private(set) var storageRevision = 0
    /// The engine this device uses (its preferred language; TranscriptionLanguage.engine).
    let engine: TranscriptionLanguage.Engine

    @ObservationIgnored private var started = false
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var memoryObserver: NSObjectProtocol?
    private let arguments = ProcessInfo.processInfo.arguments
    private var testing: Bool { arguments.contains("-SHTestTranscriber") }

    init() {
        engine = ProcessInfo.processInfo.arguments.contains("-SHTestTranscriber")
            ? .voz : TranscriptionLanguage.engine(preferredLanguages: Locale.preferredLanguages)
        #if canImport(UIKit)
        memoryObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                                object: nil, queue: .main) { _ in
            Task { await VozEngine.shared.unload() }
        }
        #endif
    }

    // MARK: Folders

    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    /// Voz downloaded by the app itself (the SDK's own download, when Background Assets can't).
    private var sdkFolder: URL { Self.applicationSupport.appendingPathComponent(VozAssets.folderName + "-sdk", isDirectory: true) }
    /// WhisperKit's model (the fallback engine).
    private var whisperBase: URL { Self.applicationSupport.appendingPathComponent("SpeechModel", isDirectory: true) }
    private let whisperKey = "speech-model-folder"
    private var whisperFolder: URL? {
        guard let path = UserDefaults.standard.string(forKey: whisperKey) else { return nil }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The folder with the complete Voz model, if any.
    var vozFolder: URL? {
        if let folder = VozAssetLocations.backgroundFolder, VozAssets.isComplete(folder) { return folder }
        if VozFiles.isDownloaded(sdkFolder) { return sdkFolder }
        guard let folder = VozAssetLocations.groupModels?.appendingPathComponent((VozAssets.folderName as NSString).lastPathComponent),
              VozAssets.isComplete(folder) else { return nil }
        return folder
    }

    // MARK: The engine for transcribing

    /// What transcribes on this device now: Voz with WhisperKit as fallback (or WhisperKit alone
    /// for languages Voz doesn't cover); nil while no model is here.
    var speech: SpeechModel? {
        if testing { return TestSpeech() }
        let voz = vozFolder.map(VozSpeech.init(folder:))
        let whisper = whisperFolder.map(WhisperSpeech.init(folder:))
        let local: SpeechModel?
        switch engine {
        case .voz:
            local = voz.map { RoutedSpeech(primary: $0, fallback: whisper) }
        case .whisper:
            if let whisper { local = whisper } else { local = voz.map { RoutedSpeech(primary: $0, fallback: nil) } }
        }
        // Apple's built-in recognition first where it is ready (iOS / iPadOS / macOS 26+); Voz or
        // WhisperKit stay the fallback when it fails or isn't there.
        if #available(iOS 26.0, macOS 26.0, *), let appleLocale {
            return RoutedSpeech(primary: AppleSpeech(locale: appleLocale), fallback: local)
        }
        return local
    }

    /// Apple's locale when its model is installed and the policy prefers it (nil: not used).
    private(set) var appleLocale: Locale?
    var usesApple: Bool { appleLocale != nil }

    // MARK: Delivery

    /// At launch, read local availability. Downloads start only on request.
    func prepare() {
        guard !started else { return }
        started = true
        if testing {
            if arguments.contains("-SHTestTranscriberConsent") {
                needsDownload = true
                state = .unavailable(L10n.Voice.modelNotOnDevice)
            } else {
                state = arguments.contains("-SHTestTranscriberDownloading") ? .downloading(0.4) : .ready
            }
            return
        }
        // Other UI tests never download 337 MB.
        if arguments.contains("-SHUITest") { state = .unavailable("Not downloaded in UI tests."); return } // i18n-ignore: UI tests only
        refresh()
        Task { await prepareApple() }
    }

    /// Apple's built-in model: used when this OS has it, the policy prefers it for this language
    /// (or the benchmark forces it) and the system model is installed. Then no Voz or Whisper
    /// download is needed. The system downloads Apple's model itself once, without consent text of ours.
    private func prepareApple() async {
        let forced = arguments.contains("-SHSpeechBenchmark")
        guard let locale = await AppleSpeechSupport.locale() else { return }
        guard AppleSpeechPolicy.shouldUseApple(preferredLanguages: Locale.preferredLanguages, osSupported: true,
                                               localeInstalled: true, forced: forced) else { return }
        if !(await AppleSpeechSupport.isInstalled(locale)) {
            state = .downloading(0)
            do { try await AppleSpeechSupport.install(locale) } catch { refresh(); return }
        }
        guard await AppleSpeechSupport.isInstalled(locale) else { refresh(); return }
        appleLocale = locale
        needsDownload = false
        state = .ready
        storageRevision += 1
    }

    private func refresh() {
        if (engine == .whisper && whisperFolder != nil) || (engine == .voz && vozFolder != nil) {
            becameReady()
        } else {
            needsDownload = true
            state = .unavailable(L10n.Voice.modelNotOnDevice)
        }
    }

    private func consentKey(for model: TranscriptionLanguage.Engine) -> String {
        switch model {
        case .voz: "speech-model-consent-voz-\(VozAssets.revision)"
        case .whisper: "speech-model-consent-whisper-\(TranscriptionLogic.modelVariant)"
        }
    }

    var hasConsent: Bool { !testing && UserDefaults.standard.bool(forKey: consentKey(for: engine)) }

    func requestDownload() {
        prepare()
        guard needsDownload, hasConsent, job == nil else { return }
        download()
    }

    func confirmDownload() {
        guard !testing else { return }
        UserDefaults.standard.set(true, forKey: consentKey(for: engine))
        VozAssetLocations.setRemovedByUser(false)
        requestDownload()
    }

    private func becameReady() {
        needsDownload = false
        state = .ready
        storageRevision += 1
        if engine == .voz {
            Diagnostics.record(.model, [3, 500, UInt64(VozAssets.totalBytes), 3, 0, 0, 1])
        } else {
            Diagnostics.record(.model, [4, 1, UInt64(TranscriptionLogic.modelBytes), 3, 0, 0, 1])
        }
        // Pre-load once: the first load after a download specialises the model for the Neural
        // Engine (10–30 s), which then stays off the first transcription.
        if engine == .voz, let folder = vozFolder {
            Task.detached(priority: .background) { _ = try? await VozEngine.shared.load(folder) }
        }
        TranscriptStore.shared.modelBecameReady()
    }

    private func download() {
        state = .downloading(0)
        let engine = engine
        let folder = sdkFolder
        let base = whisperBase
        let generation = UUID()
        downloadGeneration = generation
        let update: @Sendable (Double) -> Void = { share in
            Task { @MainActor in
                let store = SpeechModelStore.shared
                if store.downloadGeneration == generation { store.state = .downloading(min(1, max(0, share))) }
            }
        }
        job = Task { [weak self] in
            do {
                let downloaded = try await UnmeteredModelDownload.run(waiting: { waiting in
                    Task { @MainActor in
                        let store = SpeechModelStore.shared
                        if store.downloadGeneration == generation { store.waitingForWifi = waiting }
                    }
                }) { () async throws -> URL? in
                    switch engine {
                    case .voz:
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        try await VozFiles.download(folder, progress: update)
                        return nil
                    case .whisper:
                        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                        let folder = try await WhisperKit.download(variant: TranscriptionLogic.modelVariant, downloadBase: base,
                                                                   from: TranscriptionLogic.modelRepo) { update($0.fractionCompleted) }
                        // Cache the tokenizer when the network is allowed. Inference loads offline.
                        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder, verbose: false,
                                                      logLevel: .none, prewarm: false, load: true, download: false)
                        _ = try await WhisperKit(config)
                        return folder
                    }
                }
                guard let self, self.downloadGeneration == generation else { return }
                self.finishDownload()
                if let downloaded { UserDefaults.standard.set(downloaded.path, forKey: self.whisperKey) }
                self.becameReady()
            } catch {
                guard let self, self.downloadGeneration == generation else { return }
                self.finishDownload()
                self.state = .unavailable(L10n.Voice.speechDownloadFailed)
            }
        }
    }

    @ObservationIgnored private var downloadGeneration: UUID?

    private func finishDownload() {
        downloadGeneration = nil
        job = nil
        waitingForWifi = false
    }

    func cancelDownload() {
        job?.cancel()
        downloadGeneration = nil
        waitingForWifi = false
        state = .unavailable(L10n.Voice.modelNotOnDevice)
        // Keep the task until cancellation finishes, so an SDK cannot write to the same folder
        // concurrently with a new attempt.
        let cancelling = job
        Task { [weak self] in
            await cancelling?.value
            self?.job = nil
        }
    }

    var sizeText: String {
        let bytes = engine == .whisper ? TranscriptionLogic.modelBytes : VozAssets.totalBytes
        return L10n.Voice.modelSize(megabytes: Int((Double(bytes) / 1_000_000).rounded()))
    }

    struct Installed: Identifiable {
        let id: TranscriptionLanguage.Engine
        let bytes: UInt64
    }

    var installed: [Installed] {
        _ = storageRevision
        return [
            vozFolder.map { Installed(id: .voz, bytes: Diagnostics.fileTotals($0).1) },
            whisperFolder.map { Installed(id: .whisper, bytes: Diagnostics.fileTotals($0).1) },
        ].compactMap { $0 }
    }

    func remove(_ model: TranscriptionLanguage.Engine) async throws {
        if model == engine {
            let cancelling = job
            if cancelling != nil { cancelDownload(); await cancelling?.value }
        }
        UserDefaults.standard.removeObject(forKey: consentKey(for: model))
        let folders: [URL]
        switch model {
        case .voz:
            VozAssetLocations.setRemovedByUser(true)
            await VozEngine.shared.unload()
            let groupFolder = VozAssetLocations.groupModels?.appendingPathComponent((VozAssets.folderName as NSString).lastPathComponent)
            folders = [sdkFolder, groupFolder].compactMap { $0 }
        case .whisper:
            folders = [whisperBase]
        }
        defer {
            storageRevision += 1
            if model == engine { refresh() }
        }
        for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        if model == .whisper { UserDefaults.standard.removeObject(forKey: whisperKey) }
    }
}

// MARK: - Transcripts

/// Transcripts of this account: sent inside messages, the receiver's fallback (live: synced,
/// end-to-end encrypted owner records; demo: this device), and the sender's pending ones.
@MainActor @Observable
final class TranscriptStore {
    static let shared = TranscriptStore()
    /// `"<message id>/<index>"` → saved transcript (TranscriptionLogic.key).
    private(set) var saved: [String: VoiceTranscript] = [:]
    /// Keys being transcribed on this device now.
    private(set) var busy: Set<String> = []
    private var localWords: [String: [SpokenWord]] = [:]
    @ObservationIgnored private var loaded: Set<String> = []
    @ObservationIgnored private var failed: Set<String> = []
    /// Demo transcripts and the first-transcription notices are private: kept in the sealed
    /// private settings (`PrivatePrefs`), never UserDefaults (older builds' values move once).
    private let demoKey = "demo-transcripts"

    private static let noticesKey = "voice-transcription-notices"
    private var notices: [String: [String: Date]] =
        PrivatePrefs.shared.dictionary(forKey: TranscriptStore.noticesKey) as? [String: [String: Date]] ?? [:]

    func notice(in chatId: String, owner: String) -> Date? { notices[owner]?[chatId] }

    private func recordNotice(in chatId: String, owner: String) {
        guard notices[owner] == nil else { return }
        notices[owner] = [chatId: Date()]
        PrivatePrefs.shared.set(notices, forKey: Self.noticesKey)
    }

    func clearNotices() {
        notices = [:]
        PrivatePrefs.shared.removeObject(forKey: Self.noticesKey)
    }

    /// Reset the synthetic transcription as well, so repeat simulator runs exercise a real
    /// first-transcription event through the fixture engine.
    func resetNoticeFixture(chatId: String, messageId: String) {
        notices.removeValue(forKey: "demo")
        PrivatePrefs.shared.set(notices, forKey: Self.noticesKey)
        let key = Self.key(messageId, 0)
        var stored = PrivatePrefs.shared.dictionary(forKey: demoKey) ?? [:]
        stored.removeValue(forKey: "\(chatId)/\(key)")
        PrivatePrefs.shared.set(stored, forKey: demoKey)
        saved.removeValue(forKey: key)
    }

    private struct Request {
        var chatId: String
        var message: Message
        var index: Int
        var live: LiveSession?
        var owner: String
        var audio: @MainActor () async throws -> URL
    }
    @ObservationIgnored private var queue: [(key: String, request: Request)] = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    static func key(_ message: String, _ index: Int) -> String { TranscriptionLogic.key(message: message, index: index) }

    func transcript(_ message: Message, _ index: Int) -> VoiceTranscript? {
        TranscriptLookup.transcript(message: message, index: index, saved: saved)
    }
    func text(_ chat: String, _ message: String, _ index: Int) -> String? { saved[Self.key(message, index)]?.text }
    func isBusy(_ chat: String, _ message: String, _ index: Int) -> Bool { busy.contains(Self.key(message, index)) }

    func words(_ message: String, _ index: Int) -> [SpokenWord] {
        localWords[Self.key(message, index)] ?? []
    }

    /// The audio is already open for playback. Existing transcripts may only have plain text.
    func prepareTiming(_ message: Message, _ index: Int, audio: Data) async {
        let key = Self.key(message.id, index)
        guard localWords[key] == nil, !busy.contains(key),
              transcript(message, index) != nil, let speech = SpeechModelStore.shared.speech else { return }
        busy.insert(key)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-timing-\(UUID().uuidString).m4a")
        defer {
            busy.remove(key)
            try? FileManager.default.removeItem(at: url)
        }
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        guard (try? audio.write(to: url, options: options)) != nil else { return }
        if let result = try? await speech.transcribe(audio: url), !Task.isCancelled {
            localWords[key] = result.words
        }
    }

    /// This account's saved transcripts of a chat (once per chat and launch).
    func load(_ chatId: String, live: LiveSession?) async {
        guard !loaded.contains(chatId) else { return }
        loaded.insert(chatId)
        if let live {
            // Read locally stored transcripts from earlier releases.
            let all = (try? await live.savedTranscripts(chatId)) ?? [:]
            for (key, transcript) in all where saved[key] == nil { saved[key] = transcript }
        } else if let stored = PrivatePrefs.shared.dictionary(forKey: demoKey) as? [String: String] {
            for (key, text) in stored where key.hasPrefix("\(chatId)/") {
                saved[String(key.dropFirst(chatId.count + 1))] = VoiceTranscript(text: text)
            }
        }
    }

    // MARK: Receiver fallback

    /// Queue a received voice message without a transcript (see the seam at the top).
    func ensure(chatId: String, message: Message, index: Int, live: LiveSession?, owner: String, audio: @escaping @MainActor () async throws -> URL) {
        let key = Self.key(message.id, index)
        guard TranscriptLookup.needsFallback(message: message, index: index, saved: saved), !busy.contains(key), !failed.contains(key),
              !queue.contains(where: { $0.key == key }) else { return }
        queue.append((key, Request(chatId: chatId, message: message, index: index, live: live, owner: owner, audio: audio)))
        pump()
    }

    func modelBecameReady() { pump() }

    /// One at a time, and only while the model is ready; the rest waits in the queue.
    private func pump() {
        guard worker == nil, !queue.isEmpty, SpeechModelStore.shared.state == .ready else { return }
        worker = Task { [weak self] in
            while let self, !self.queue.isEmpty, SpeechModelStore.shared.state == .ready, let speech = SpeechModelStore.shared.speech {
                let (key, request) = self.queue.removeFirst()
                await self.load(request.chatId, live: request.live)
                guard TranscriptLookup.needsFallback(message: request.message, index: request.index, saved: self.saved) else { continue }
                await self.transcribe(key, request, speech)
            }
            self?.worker = nil
        }
    }

    private func transcribe(_ key: String, _ request: Request, _ speech: SpeechModel) async {
        busy.insert(key)
        defer { busy.remove(key) }
        do {
            let audio = try await request.audio()
            defer { try? FileManager.default.removeItem(at: audio) }
            let result = try await TranscriptionLogic.transcribe(audio: audio, model: speech)
            localWords[key] = result.words
            recordNotice(in: request.chatId, owner: request.owner)
            let language = TranscriptionLanguage.tag(detected: result.language)
            if let live = request.live {
                try await live.saveTranscript(request.chatId, message: request.message.id, index: request.index,
                                              text: result.text, language: language)
            } else {
                var stored = (PrivatePrefs.shared.dictionary(forKey: demoKey) as? [String: String]) ?? [:]
                stored["\(request.chatId)/\(key)"] = result.text // i18n-ignore: cache key
                PrivatePrefs.shared.set(stored, forKey: demoKey)
                saved[key] = VoiceTranscript(text: result.text, lang: language)
            }
        } catch {
            // Expired audio, silence or a model error: not retried in this launch.
            failed.insert(key)
        }
    }

    // MARK: Sender

    private struct SenderJob {
        var stopped: Date
        var done = false
        var result: VoiceTranscript?
    }
    @ObservationIgnored private var jobs: [String: SenderJob] = [:]

    /// A recording's identity between Stop and Send (its encoded bytes).
    nonisolated static func senderKey(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Stop ended a recording: transcribe it now, off the main thread (SenderTranscriptRule).
    func beginSender(_ upload: ChatFileUpload, in chatId: String, owner: String) {
        guard upload.kind == .audio, upload.transcript == nil,
              SenderTranscriptRule.shouldTranscribe(SpeechModelStore.shared.state), let speech = SpeechModelStore.shared.speech else { return }
        let data = upload.data
        let key = Self.senderKey(data)
        guard jobs[key] == nil else { return }
        // Old jobs go after ten minutes.
        jobs = jobs.filter { Date().timeIntervalSince($0.value.stopped) < 600 }
        jobs[key] = SenderJob(stopped: Date())
        Task.detached(priority: .userInitiated) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("voice-transcribe-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: file) }
            var transcript: VoiceTranscript?
            if (try? data.write(to: file)) != nil, let result = try? await speech.transcribe(audio: file) {
                transcript = SenderTranscriptRule.transcript(text: result.text, language: result.language)
            }
            await MainActor.run {
                TranscriptStore.shared.jobs[key]?.done = true
                TranscriptStore.shared.jobs[key]?.result = transcript
                if transcript != nil { TranscriptStore.shared.recordNotice(in: chatId, owner: owner) }
            }
        }
    }

    /// The transcript of a stopped recording, waiting at most until 10 s after Stop.
    func senderTranscript(for upload: ChatFileUpload) async -> VoiceTranscript? {
        if let transcript = upload.transcript { return transcript }
        guard upload.kind == .audio else { return nil }
        let key = Self.senderKey(upload.data)
        while let job = jobs[key] {
            if job.done { jobs[key] = nil; return job.result }
            guard SenderTranscriptRule.remainingWait(stoppedAt: job.stopped, now: Date()) > 0 else { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    /// Voice messages about to be sent, with their transcripts where there are any (never blocks
    /// longer than the rule allows; files are returned unchanged).
    func withSenderTranscripts(_ uploads: [ChatFileUpload]) async -> [ChatFileUpload] {
        guard uploads.contains(where: { $0.kind == .audio }) else { return uploads }
        var out = uploads
        for index in out.indices where out[index].kind == .audio && out[index].transcript == nil {
            out[index].transcript = await senderTranscript(for: out[index])
        }
        return out
    }
}

// MARK: - Settings and credits

/// About → acknowledgements for on-device transcription (Desert Ant Labs licence §10 attribution,
/// NVIDIA Parakeet CC BY 4.0 via Voz's THIRD_PARTY_NOTICES, WhisperKit MIT).
struct TranscriptionCreditsView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Voice.acknowledgements).font(.lexend(12, .semibold)).foregroundStyle(theme.ink)
            Link(destination: URL(string: "https://desertant.com")!) {
                Text(verbatim: "Voz by Desert Ant Labs") // i18n-ignore: product name and attribution
                    .font(.lexend(10.4, .semibold)).foregroundStyle(theme.accent)
            }
            .accessibilityIdentifier("credits-voz")
            Text(verbatim: "On-device transcription. Apple's built-in speech recognition (Speech framework, iOS, iPadOS and macOS 26 or later) where available; otherwise Voz, based on NVIDIA Parakeet TDT 0.6B v3 (© NVIDIA, licensed under CC BY 4.0, creativecommons.org/licenses/by/4.0). WhisperKit by Argmax (MIT) for other languages.") // i18n-ignore: licence attribution stays English (docs/i18n.md "Legal texts")
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("transcription-credits")
    }
}
