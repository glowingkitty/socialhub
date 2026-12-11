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
// Model delivery (docs/specs/voice-transcription.md "B"): the Voz model (337 MB) is not in the
// app. The Background Assets extension (apple/SocialHubAssets) downloads it right after install or
// update into the app group. When the app opens without the full model (first launch before the
// extension finished, a macOS development build, no app group), it takes over: it promotes the
// extension's downloads to the foreground (or schedules the missing files itself) and, if
// Background Assets is not available or fails, downloads with the Voz SDK into Application Support.
// No prompt, Wi-Fi or mobile data. Devices whose language Voz doesn't cover download WhisperKit's
// model (216 MB) the same way instead. Settings can remove the model; it then stays removed until
// "Download again" (the extension honours that too).
//
// Sender side: `VoiceSession` hands every stopped recording to `TranscriptStore.beginSender`, and
// `AppModel.sendChatMedia` waits for it under `SenderTranscriptRule` (at most 10 s after Stop).
// The Desert Ant SDK is imported only in SpeechEngines.swift and VozLiveTranscriber.swift (its
// modules export names such as JSONDecoder and SHA that would clash here).
import BackgroundAssets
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

    private(set) var state: TranscriptionModelState = .downloading(0)
    /// The engine this device uses (its preferred language; TranscriptionLanguage.engine).
    let engine: TranscriptionLanguage.Engine

    @ObservationIgnored private var started = false
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var background: VozBackgroundDownloads?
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
        return VozFiles.isDownloaded(sdkFolder) ? sdkFolder : nil
    }

    // MARK: The engine for transcribing

    /// What transcribes on this device now: Voz with WhisperKit as fallback (or WhisperKit alone
    /// for languages Voz doesn't cover); nil while no model is here.
    var speech: SpeechModel? {
        if testing { return TestSpeech() }
        let voz = vozFolder.map(VozSpeech.init(folder:))
        let whisper = whisperFolder.map(WhisperSpeech.init(folder:))
        switch engine {
        case .voz:
            guard let voz else { return nil }
            return RoutedSpeech(primary: voz, fallback: whisper)
        case .whisper:
            if let whisper { return whisper }
            guard let voz else { return nil }
            return RoutedSpeech(primary: voz, fallback: nil)
        }
    }

    // MARK: Delivery

    /// At launch: ready, or download automatically in the background (no prompt).
    func prepare() {
        guard !started else { return }
        started = true
        if testing {
            state = arguments.contains("-SHTestTranscriberDownloading") ? .downloading(0.4) : .ready
            return
        }
        // Other UI tests never download 337 MB.
        if arguments.contains("-SHUITest") { state = .unavailable("Not downloaded in UI tests."); return } // i18n-ignore: UI tests only
        refresh()
    }

    private func refresh() {
        if engine == .whisper {
            if whisperFolder != nil { becameReady(); return }
            if VozAssetLocations.removedByUser { state = .unavailable(Self.removedNote); return }
            downloadWhisper()
            return
        }
        if vozFolder != nil { becameReady(); return }
        if VozAssetLocations.removedByUser { state = .unavailable(Self.removedNote); return }
        downloadVoz()
    }

    static var removedNote: String { L10n.Voice.modelRemovedNote }

    private func becameReady() {
        state = .ready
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

    /// Background Assets first (the extension's own downloads, promoted to the foreground), then
    /// the Voz SDK's download from Hugging Face.
    private func downloadVoz() {
        if let folder = VozAssetLocations.backgroundFolder {
            state = .downloading(VozAssets.progress(in: folder))
            let downloads = VozBackgroundDownloads(folder: folder)
            downloads.onProgress = { [weak self] share in
                guard let self, case .downloading = self.state else { return }
                self.state = .downloading(share)
            }
            downloads.onComplete = { [weak self] in
                self?.background = nil
                self?.becameReady()
            }
            downloads.onFailure = { [weak self] in
                self?.background = nil
                self?.downloadWithSDK()
            }
            background = downloads
            // Background Assets talks to a system service: never on the main thread.
            Task.detached(priority: .utility) {
                do {
                    try downloads.start()
                } catch {
                    // No extension or app group (development builds): the SDK's own download.
                    await MainActor.run {
                        guard SpeechModelStore.shared.background === downloads else { return }
                        SpeechModelStore.shared.background = nil
                        SpeechModelStore.shared.downloadWithSDK()
                    }
                }
            }
            return
        }
        downloadWithSDK()
    }

    private func downloadWithSDK() {
        guard job == nil else { return }
        state = .downloading(0)
        let folder = sdkFolder
        job = Task { [weak self] in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await VozFiles.download(folder) { share in
                    Task { @MainActor in
                        if case .downloading = SpeechModelStore.shared.state { SpeechModelStore.shared.state = .downloading(share) }
                    }
                }
                self?.job = nil
                self?.becameReady()
            } catch {
                self?.job = nil
                self?.failed()
            }
        }
    }

    private func downloadWhisper() {
        guard job == nil else { return }
        state = .downloading(0)
        let base = whisperBase
        job = Task { [weak self] in
            do {
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                let folder = try await WhisperKit.download(variant: TranscriptionLogic.modelVariant, downloadBase: base,
                                                           from: TranscriptionLogic.modelRepo) { progress in
                    let share = progress.fractionCompleted
                    Task { @MainActor in
                        if case .downloading = SpeechModelStore.shared.state { SpeechModelStore.shared.state = .downloading(share) }
                    }
                }
                // One load while the network is allowed caches the tokenizer next to the model.
                let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder, verbose: false, logLevel: .none,
                                              prewarm: false, load: true, download: false)
                _ = try await WhisperKit(config)
                UserDefaults.standard.set(folder.path, forKey: self?.whisperKey ?? "speech-model-folder")
                self?.job = nil
                self?.becameReady()
            } catch {
                self?.job = nil
                self?.failed()
            }
        }
    }

    /// A failed download is tried again a minute later, and at the next launch.
    private func failed() {
        state = .unavailable(L10n.Voice.modelDownloadFailed)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard let self, case .unavailable = self.state, !VozAssetLocations.removedByUser else { return }
            self.refresh()
        }
    }

    // MARK: Settings

    var sizeText: String { engine == .whisper ? ChatFilesLogic.format(TranscriptionLogic.modelBytes) : VozAssets.sizeText }
    var isRemoved: Bool { VozAssetLocations.removedByUser }

    /// Remove the model from this device; it stays removed until "Download again".
    func remove() {
        job?.cancel()
        job = nil
        background?.cancelAll()
        background = nil
        Task { await VozEngine.shared.unload() }
        if let folder = VozAssetLocations.backgroundFolder { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.removeItem(at: sdkFolder)
        try? FileManager.default.removeItem(at: whisperBase)
        UserDefaults.standard.removeObject(forKey: whisperKey)
        VozAssetLocations.setRemovedByUser(true)
        state = .unavailable(Self.removedNote)
    }

    /// Settings → "Download again".
    func downloadAgain() {
        VozAssetLocations.setRemovedByUser(false)
        started = true
        refresh()
    }
}

// MARK: - Background Assets in the app

/// Takes over the extension's downloads while the app runs (or schedules missing files itself),
/// places finished files in the app group and reports progress.
final class VozBackgroundDownloads: NSObject, BADownloadManagerDelegate, @unchecked Sendable {
    let folder: URL
    /// Called on the main actor; set before `start()`.
    var onProgress: @MainActor (Double) -> Void = { _ in }
    var onComplete: @MainActor () -> Void = {}
    var onFailure: @MainActor () -> Void = {}
    private let lock = NSLock()
    private var written: [String: Int64] = [:]
    private var finished = false

    init(folder: URL) { self.folder = folder }

    /// Throws when Background Assets can't be used here (no extension, no app group).
    func start() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manager = BADownloadManager.shared
        manager.delegate = self
        let current = try manager.fetchCurrentDownloads()
        let missing = VozAssets.missing(in: folder)
        guard !missing.isEmpty else { report(); return }
        for file in missing {
            let id = VozAssets.identifier(file)
            let download = current.first { $0.identifier == id }
                ?? BAURLDownload(identifier: id, request: URLRequest(url: VozAssets.url(file)), essential: false, fileSize: file.bytes,
                                 applicationGroupIdentifier: VozAssetLocations.appGroup, priority: .default)
            if download.state == .failed { throw CocoaError(.fileReadUnknown) }
            try manager.startForegroundDownload(download)
        }
    }

    func cancelAll() {
        guard let current = try? BADownloadManager.shared.fetchCurrentDownloads() else { return }
        for download in current where VozAssets.file(forIdentifier: download.identifier) != nil {
            try? BADownloadManager.shared.cancel(download)
        }
    }

    private func report() {
        let inFlight = lock.withLock { written.values.reduce(0, +) }
        let complete = VozAssets.isComplete(folder)
        let share = VozAssets.progress(in: folder, inFlight: Int(inFlight))
        let first = lock.withLock { () -> Bool in
            guard complete, !finished else { return false }
            finished = true
            return true
        }
        Task { @MainActor in
            if first { self.onComplete() } else if !complete { self.onProgress(share) }
        }
    }

    func download(_ download: BADownload, didWriteBytes bytesWritten: Int64, totalBytesWritten: Int64,
                  totalBytesExpectedToWrite totalExpectedBytes: Int64) {
        guard VozAssets.file(forIdentifier: download.identifier) != nil else { return }
        lock.withLock { written[download.identifier] = totalBytesWritten }
        report()
    }

    func download(_ download: BADownload, finishedWithFileURL fileURL: URL) {
        // Move it now: the system deletes the file when this returns.
        let placed = try? VozAssets.place(identifier: download.identifier, from: fileURL, in: folder)
        guard placed != nil else { return }
        lock.withLock { written[download.identifier] = nil }
        report()
    }

    func download(_ download: BADownload, failedWithError error: any Error) {
        // The manifest's own failure is not one of ours.
        guard VozAssets.file(forIdentifier: download.identifier) != nil else { return }
        let first = lock.withLock { () -> Bool in
            guard !finished else { return false }
            finished = true
            return true
        }
        guard first else { return }
        cancelAll()
        Task { @MainActor in self.onFailure() }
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
    private let demoKey = "demo-transcripts"

    private static let noticesKey = "voice-transcription-notices"
    private var notices: [String: [String: Date]] =
        UserDefaults.standard.dictionary(forKey: TranscriptStore.noticesKey) as? [String: [String: Date]] ?? [:]

    func notice(in chatId: String, owner: String) -> Date? { notices[owner]?[chatId] }

    private func recordNotice(in chatId: String, owner: String) {
        guard notices[owner] == nil else { return }
        notices[owner] = [chatId: Date()]
        UserDefaults.standard.set(notices, forKey: Self.noticesKey)
    }

    func clearNotices() {
        notices = [:]
        UserDefaults.standard.removeObject(forKey: Self.noticesKey)
    }

    /// Reset the synthetic transcription as well, so repeat simulator runs exercise a real
    /// first-transcription event through the fixture engine.
    func resetNoticeFixture(chatId: String, messageId: String) {
        notices.removeValue(forKey: "demo")
        UserDefaults.standard.set(notices, forKey: Self.noticesKey)
        let key = Self.key(messageId, 0)
        var stored = UserDefaults.standard.dictionary(forKey: demoKey) ?? [:]
        stored.removeValue(forKey: "\(chatId)/\(key)")
        UserDefaults.standard.set(stored, forKey: demoKey)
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
    func prepareTiming(_ message: Message, _ index: Int, audio: URL) async {
        let key = Self.key(message.id, index)
        guard localWords[key] == nil, !busy.contains(key),
              transcript(message, index) != nil, let speech = SpeechModelStore.shared.speech else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        if let result = try? await speech.transcribe(audio: audio) { localWords[key] = result.words }
    }

    /// This account's saved transcripts of a chat (once per chat and launch).
    func load(_ chatId: String, live: LiveSession?) async {
        guard !loaded.contains(chatId) else { return }
        loaded.insert(chatId)
        if let live {
            // Rough ones from the web keep their mark; `ensure` replaces them with this device's own.
            let all = (try? await live.savedTranscripts(chatId)) ?? [:]
            for (key, transcript) in all where saved[key] == nil { saved[key] = transcript }
        } else if let stored = UserDefaults.standard.dictionary(forKey: demoKey) as? [String: String] {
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
            let result = try await TranscriptionLogic.receivedTranscript(message: request.message, audio: audio, model: speech)
            localWords[key] = result.words
            recordNotice(in: request.chatId, owner: request.owner)
            let language = TranscriptionLanguage.tag(detected: result.language)
            if let live = request.live {
                try await live.saveTranscript(request.chatId, message: request.message.id, index: request.index,
                                              text: result.text, language: language)
            } else {
                var stored = (UserDefaults.standard.dictionary(forKey: demoKey) as? [String: String]) ?? [:]
                stored["\(request.chatId)/\(key)"] = result.text // i18n-ignore: cache key
                UserDefaults.standard.set(stored, forKey: demoKey)
            }
            saved[key] = VoiceTranscript(text: result.text, lang: language)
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

/// Settings: the transcription model (on this device only; size; Remove / Download again).
struct SpeechModelSettingsView: View {
    @Environment(\.theme) private var theme
    private var store: SpeechModelStore { SpeechModelStore.shared }

    private var note: String {
        switch store.state {
        case .ready:
            return L10n.Voice.modelReadyNote(size: store.sizeText)
        case .downloading(let share):
            return L10n.Voice.modelDownloading(size: store.sizeText, percent: Int(share * 100))
        case .unavailable(let reason):
            return reason
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Voice.modelSettingsTitle).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            Text(note).font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("speech-model-note")
            if store.state == .ready || store.isRemoved {
                Button { if store.isRemoved { store.downloadAgain() } else { store.remove() } } label: {
                    Text(store.isRemoved ? L10n.Voice.modelDownloadAgain : L10n.Voice.modelRemove)
                        .font(.lexend(12, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 36)
                        .background(Capsule().fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier(store.isRemoved ? "speech-model-download-again" : "speech-model-remove")
            }
        }
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speech-model-settings")
    }
}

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
            Text(verbatim: "On-device transcription. Voz is based on NVIDIA Parakeet TDT 0.6B v3 (© NVIDIA, licensed under CC BY 4.0, creativecommons.org/licenses/by/4.0). WhisperKit by Argmax (MIT) for other languages.") // i18n-ignore: licence attribution stays English (docs/i18n.md "Legal texts")
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("transcription-credits")
    }
}
