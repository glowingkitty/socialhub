// Voice messages and files in chat bubbles (docs/specs/chat-files.md).
//
// Voice: play/pause, the sender's waveform filling as it plays (drag or tap to scrub; VoiceOver
// adjustable), the time and the speed (1×, 1.5×, 2×). Under a received voice message,
// "Transcribe" runs the on-device model (SpeechModelStore): the first time it offers the optional
// download (size, Wi-Fi hint); the transcript is saved end-to-end encrypted for the account and
// shown under the player. Your own voice messages are never transcribed.
// Files: an icon for the type, the name and size, and Save or share (the system share sheet);
// PDFs open in Quick Look (the system viewer); apps, scripts and archives warn first.
//
// Web counterparts: frontend/src/lib/components/ChatFiles.tsx (+ .css). The web has no
// transcription (browsers' speech recognition sends audio away); it shows a note instead.
import AVFoundation
import Combine
import QuickLook
import SwiftUI
import SocialHubKit

struct ChatFilesView: View {
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(ChatFilesLogic.entries(message), id: \.index) { entry in
                if entry.item.kind == .audio {
                    VoiceMessageView(chat: chat, message: message, index: entry.index, item: entry.item)
                } else {
                    FileRowView(chat: chat, message: message, index: entry.index, item: entry.item)
                }
            }
            if let upload = message.upload, !(message.media ?? []).contains(where: ChatMediaLogic.isVisual) {
                ChatFilesUploadRow(message: message, upload: upload)
            }
        }
        .frame(width: width, alignment: .leading)
        .task(id: chat.id) { await TranscriptStore.shared.load(chat.id, live: model.guest.live) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-files")
    }
}

private struct ChatFilesUploadRow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let message: Message
    let upload: MessageUpload

    var body: some View {
        HStack(spacing: 8) {
            if upload.phase == .failed {
                VStack(alignment: .leading, spacing: 2) {
                    Button { Task { await model.uploadChatMedia(message.id) } } label: {
                        Text("Not sent · Retry").font(.lexend(12, .bold)).foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("chat-files-retry")
                    // Why it failed, so a failure on a device can be told apart (Marco, 5 Dec 2026).
                    if let raw = upload.error {
                        Text("\(CoreErrors.message(CoreError(raw), fallback: "The message couldn’t be sent.")) (\(CoreError(raw).code))")
                            .font(.lexend(11)).foregroundStyle(theme.muted).lineLimit(2)
                            .accessibilityIdentifier("chat-files-error")
                    }
                }
            } else {
                Text(upload.phase == .preparing ? "Preparing…" : upload.phase == .sending ? "Sending…"
                     : "Uploading \(upload.total > 0 ? 100 * upload.done / upload.total : 0)%")
                    .font(.lexend(11.2)).foregroundStyle(theme.muted)
                if upload.phase == .uploading {
                    ProgressView(value: Double(upload.done), total: Double(max(upload.total, 1))).tint(theme.accent)
                        .accessibilityLabel("Upload progress")
                }
            }
        }
        .accessibilityIdentifier("chat-files-upload")
    }
}

// MARK: - Voice

struct VoiceMessageView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let index: Int
    let item: ChatMedia

    @State private var player: AVAudioPlayer?
    @State private var audioURL: URL?
    @State private var playing = false
    @State private var time: TimeInterval = 0
    @State private var speed: Float = 1
    @State private var loading = false
    @State private var expired = false
    @State private var offerDownload = false
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var duration: Double { max(item.duration ?? player?.duration ?? 0, 0.1) }
    private var bars: [Int] { (item.waveform?.isEmpty == false ? item.waveform : nil) ?? Array(repeating: 40, count: 48) }
    private var received: Bool { message.authorId != "me" }
    private var store: TranscriptStore { TranscriptStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if expired {
                Text("This voice message has expired. Voice messages and files in chats are kept for \(ChatMediaLogic.retentionDays) days.")
                    .font(.lexend(12)).foregroundStyle(theme.muted)
            } else {
                HStack(spacing: 8) {
                    Button(action: toggle) {
                        ZStack {
                            Circle().fill(theme.accent)
                            if loading { ProgressView().tint(theme.inverse) }
                            else { Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 15)).foregroundStyle(theme.inverse) }
                        }
                        .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(playing ? "Pause voice message" : "Play voice message")
                    .accessibilityIdentifier("voice-play")
                    waveform
                    Text(ChatMediaLogic.clock(playing || time > 0 ? time : duration))
                        .font(.lexend(11.2)).monospacedDigit().foregroundStyle(theme.muted)
                        .accessibilityIdentifier("voice-time")
                    Button {
                        speed = speed == 1 ? 1.5 : speed == 1.5 ? 2 : 1
                        player?.rate = speed
                    } label: {
                        Text(speed == 1.5 ? "1.5×" : "\(Int(speed))×").font(.lexend(11.2, .bold)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(theme.ink.opacity(0.09)))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel("Playback speed \(speed == 1.5 ? "1.5" : String(Int(speed)))×")
                    .accessibilityIdentifier("voice-speed")
                }
                if received { transcript }
            }
        }
        .onReceive(tick) { _ in
            guard let player, playing else { return }
            time = player.currentTime
            if !player.isPlaying { playing = false; if time >= duration - 0.15 { time = 0 } }
        }
        .onDisappear { player?.stop(); playing = false }
        .confirmationDialog("Download the speech model?", isPresented: $offerDownload, titleVisibility: .visible) {
            Button("Download \(SpeechModelStore.shared.sizeText)") {
                Task {
                    await SpeechModelStore.shared.download()
                    if SpeechModelStore.shared.phase == .ready { await transcribe() }
                }
            }
            .accessibilityIdentifier("speech-model-download")
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Transcripts are made on this device, so your voice messages never leave it. The model is \(SpeechModelStore.shared.sizeText); use Wi-Fi if you can. You can remove it in Settings.")
        }
    }

    /// The sender's 64 bars resampled to what fits (3 pt bars, 2 pt gaps), like the web. Drawing
    /// all 64 in an HStack squeezed them to ~0.3 pt each in the bubble: the waveform was invisible
    /// (Marco, 5 Dec 2026).
    private var waveform: some View {
        GeometryReader { proxy in
            let share = min(1, time / duration)
            let shown = ChatFilesLogic.fit(bars, count: max(8, Int((proxy.size.width + 2) / 5)))
            Canvas { context, size in
                guard !shown.isEmpty else { return }
                let step = size.width / CGFloat(shown.count)
                let width = min(3, max(2, step - 2))
                for (i, bar) in shown.enumerated() {
                    let height = max(3, size.height * (0.12 + 0.88 * Double(bar) / 255))
                    let rect = CGRect(x: CGFloat(i) * step + (step - width) / 2, y: (size.height - height) / 2, width: width, height: height)
                    let played = Double(i) / Double(shown.count) < share
                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(played ? theme.accent : theme.ink.opacity(0.28)))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                seek(Double(value.location.x / max(1, proxy.size.width)) * duration)
            })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel("Voice message position")
        .accessibilityValue("\(ChatMediaLogic.clock(time)) of \(ChatMediaLogic.clock(duration))")
        .accessibilityAdjustableAction { direction in
            seek(time + (direction == .increment ? 5 : -5))
        }
        .accessibilityIdentifier("voice-waveform")
    }

    @ViewBuilder private var transcript: some View {
        if let text = store.text(chat.id, message.id, index) {
            Text(text).font(.lexend(13.6)).foregroundStyle(theme.ink).textSelection(.enabled)
                .accessibilityIdentifier("voice-transcript")
        } else if store.isBusy(chat.id, message.id, index) {
            HStack(spacing: 6) { ProgressView(); Text("Transcribing on this device…").font(.lexend(12)).foregroundStyle(theme.muted) }
        } else if case .downloading(let share) = SpeechModelStore.shared.phase {
            ProgressView(value: share) { Text("Downloading the speech model…").font(.lexend(12)).foregroundStyle(theme.muted) }
                .accessibilityIdentifier("speech-model-progress")
        } else {
            Button {
                if SpeechModelStore.shared.phase == .ready { Task { await transcribe() } } else { offerDownload = true }
            } label: {
                Text("Transcribe").font(.lexend(12, .bold)).foregroundStyle(theme.accent)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("voice-transcribe")
        }
    }

    private func audio() async throws -> URL {
        if let audioURL { return audioURL }
        let data = try await model.chatMediaData(chat, message, index: index, part: .full)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(message.id)-\(index).m4a")
        try data.write(to: url)
        audioURL = url
        return url
    }

    private func toggle() {
        if let player {
            if player.isPlaying { player.pause(); playing = false; return }
            playing = true
            Task { @MainActor in
                // The recorder or a video may have released the session meanwhile.
                await AudioSessionGate.prepare(.voice)
                if playing { player.play() }
            }
            return
        }
        // Optimistic: the button shows playing at once. The session is activated off the main
        // thread before play(); doing it implicitly inside play() blocked the UI for ~1 s
        // (Marco's hang report, 5 Dec 2026).
        loading = true
        playing = true
        Task { @MainActor in
            defer { loading = false }
            do {
                async let session: Void = AudioSessionGate.prepare(.voice)
                let url = try await audio()
                await session
                let player = try AVAudioPlayer(contentsOf: url)
                player.enableRate = true
                player.rate = speed
                player.currentTime = time
                player.prepareToPlay()
                self.player = player
                guard playing else { return }
                player.play()
            } catch {
                playing = false
                if ChatMediaLogic.isExpired(error) { expired = true } else { model.notify("The voice message couldn’t be played. Try again.") }
            }
        }
    }

    private func seek(_ seconds: Double) {
        time = max(0, min(duration, seconds))
        player?.currentTime = time
    }

    private func transcribe() async {
        guard let speech = SpeechModelStore.shared.model else { offerDownload = true; return }
        do {
            try await store.transcribe(chat: chat, message: message, index: index, audio: try await audio(), model: speech, live: model.guest.live)
        } catch {
            model.notify((error as? LocalizedError)?.errorDescription ?? "The voice message couldn’t be transcribed.")
        }
    }
}

// MARK: - Files

struct FileRowView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let index: Int
    let item: ChatMedia

    @State private var exportURL: URL?
    @State private var busy = false
    @State private var warning = false
    @State private var preview: URL?

    private var name: String { item.filename ?? ChatMediaLogic.filename(message, index: index, mime: item.mime) }
    private var isPdf: Bool { ChatFilesLogic.isPdf(item) }

    var body: some View {
        HStack(spacing: 10) {
            Button { if isPdf { open(preview: true) } } label: {
                HStack(spacing: 10) {
                    FileIconView(name: name, mime: item.mime)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.lexend(13.6, .medium)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle)
                        Text([item.size.map(ChatFilesLogic.format), ChatFilesLogic.risk(name) != nil ? "Check before opening" : nil]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.lexend(11.2)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.pressableFlat)
            .disabled(!isPdf)
            .accessibilityLabel(isPdf ? "Open \(name)" : "\(name), \(item.size.map(ChatFilesLogic.format) ?? "file")")
            .accessibilityIdentifier("chat-file-\(index)")
            if let exportURL {
                ShareLink(item: exportURL) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 16)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36).background(Circle().fill(theme.ink.opacity(0.08)))
                }
                .accessibilityLabel("Save or share \(name)")
                .accessibilityIdentifier("chat-file-share-\(index)")
            } else {
                Button {
                    if ChatFilesLogic.risk(name) != nil { warning = true } else { open(preview: false) }
                } label: {
                    ZStack {
                        Circle().fill(theme.ink.opacity(0.08))
                        if busy { ProgressView() } else { Image(systemName: "arrow.down").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink) }
                    }
                    .frame(width: 36, height: 36)
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityLabel("Download \(name)")
                .accessibilityIdentifier("chat-file-download-\(index)")
            }
        }
        .alert("Open this file?", isPresented: $warning) {
            Button("Cancel", role: .cancel) {}
            Button("Download anyway", role: .destructive) { open(preview: false) }
        } message: {
            Text(ChatFilesLogic.warning(name))
        }
        .quickLookPreview($preview)
    }

    /// Decrypt and name the file: Quick Look for a PDF, else the share sheet button.
    private func open(preview show: Bool) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let url = try await model.chatMediaExport(chat, message, index: index)
                if show { preview = url } else { exportURL = url }
            } catch {
                model.notify(ChatMediaLogic.isExpired(error) ? "“\(name)” has expired. Files in chats are kept for \(ChatMediaLogic.retentionDays) days."
                             : "“\(name)” couldn’t be downloaded. Try again.")
            }
        }
    }
}

struct FileIconView: View {
    @Environment(\.theme) private var theme
    let name: String
    let mime: String?

    var body: some View {
        let icon = ChatFilesLogic.icon(name, mime: mime)
        let label = icon == .file || icon == .code ? String((name as NSString).pathExtension.uppercased().prefix(4)) : icon.rawValue.uppercased()
        ZStack(alignment: .bottom) {
            Image(systemName: icon == .archive ? "doc.zipper" : icon == .audio ? "waveform" : "doc.fill")
                .font(.system(size: 30))
                .foregroundStyle(icon == .code || icon == .archive ? Color.hex(0xa5532a) : theme.accent)
            Text(label.isEmpty ? "FILE" : String(label.prefix(5))).font(.lexend(7.2, .bold)).foregroundStyle(theme.inverse)
                .padding(.bottom, 4)
        }
        .frame(width: 34, height: 40)
        .accessibilityHidden(true)
    }
}
