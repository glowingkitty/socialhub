// Voice messages and files in chat bubbles (docs/specs/chat-files.md).
//
// Voice: play/pause, the sender's waveform with the played part bright and growing every frame
// (drag or tap to seek; VoiceOver adjustable), the time and the speed (1×, 1.5×, 2×). One voice
// message plays at a time; when one ends, the next voice message from the same sender starts by
// itself (VoicePlayback in the kit; Marco, 5 Dec 2026, like Telegram). Under it the first line of
// the transcript made on device with Show more (docs/specs/voice-transcription.md; the seam is
// described in SpeechModelStore.swift): the one the sender sent, or for a received message
// without one, the receiver's automatic fallback.
// Files: an icon for the type, the name and size, and Save or share (the system share sheet);
// PDFs open in the in-app PDFKit viewer. Apps, scripts and archives warn first.
// Media sync (docs/specs/media-sync.md): voice messages and files are kept on this device; one
// whose server copy is gone shows "Not available on this device" with "Request from your other
// device" (then "Requested · waiting for your other device"); an unknown sender's voice message
// shows a download button instead of play and never loads by itself.
//
// Web counterparts: frontend/src/lib/components/ChatFiles.tsx (+ .css), frontend/src/lib/media-sync.ts.
// The web has no transcription (browsers' speech recognition sends audio away); it shows a note instead.
import AVFoundation
import Combine
import PDFKit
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
                        Text(L10n.Chats.notSentRetry).font(.lexend(12, .bold)).foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("chat-files-retry")
                    // Why it failed, so a failure on a device can be told apart (Marco, 5 Dec 2026).
                    if let raw = upload.error {
                        Text("\(CoreErrors.message(CoreError(raw), fallback: L10n.Chats.sendFailed)) (\(CoreError(raw).code))")
                            .font(.lexend(11)).foregroundStyle(theme.muted).lineLimit(2)
                            .accessibilityIdentifier("chat-files-error")
                    }
                }
            } else {
                Text(upload.phase == .preparing ? L10n.Chats.preparing : upload.phase == .sending ? L10n.Chats.sending
                     : L10n.Chats.uploading(percent: L10nFormat.number(upload.total > 0 ? 100 * upload.done / upload.total : 0)))
                    .font(.lexend(11.2)).foregroundStyle(theme.muted)
                if upload.phase == .uploading {
                    ProgressView(value: Double(upload.done), total: Double(max(upload.total, 1))).tint(theme.accent)
                        .accessibilityLabel(L10n.Chats.a11yUploadProgress)
                }
            }
        }
        .accessibilityIdentifier("chat-files-upload")
    }
}

// MARK: - Voice

struct VoiceWaveformBars: View {
    @Environment(\.theme) private var theme
    let bars: [Int]
    let progress: Double

    var body: some View {
        Canvas { context, size in
            guard !bars.isEmpty else { return }
            let step = size.width / CGFloat(bars.count)
            let width = min(3, max(2, step - 2))
            var path = Path()
            for (index, bar) in bars.enumerated() {
                let height = max(3, size.height * (0.12 + 0.88 * Double(bar) / 255))
                let rect = CGRect(x: CGFloat(index) * step + (step - width) / 2,
                                  y: (size.height - height) / 2, width: width, height: height)
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: width / 2, height: width / 2))
            }
            context.fill(path, with: .color(theme.ink.opacity(0.28)))
            context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * progress, height: size.height)))
            context.fill(path, with: .color(theme.accent))
        }
    }
}

struct VoiceMessageView: View {
    @Environment(\.theme) private var theme
    @Environment(\.chatTextSelection) private var textSelection
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let index: Int
    let item: ChatMedia

    @State private var acceptedUnchecked = false
    private var requireOpen: Bool { CommunityReviewPolicy.protects(chat, message) && !acceptedUnchecked }
    private var player: AVAudioPlayer? { playback.player(for: slot) }
    private var playingInConversation: Bool { ReadAloudPlayer.shared.currentVoice == slot }
    private var playing: Bool { playback.current == slot || playingInConversation }
    private var conversationTime: Double? {
        guard playingInConversation, let elapsed = ReadAloudPlayer.shared.voiceTimes[slot], elapsed.isFinite else { return nil }
        return elapsed
    }
    @State private var time: TimeInterval = 0
    @State private var transcriptTime: TimeInterval?
    @State private var speed: Float = 1
    private var loading: Bool { playback.current == slot && player == nil }
    private var expired: Bool { playback.failure(for: slot) == "expired" }
    private var syncState: String? {
        let state = playback.failure(for: slot)
        return state == "requested" || state == "unavailable" ? state : nil
    }
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var playback: VoicePlaybackModel { VoicePlaybackModel.shared }
    private var slot: VoiceSlot { VoiceSlot(chatId: chat.id, messageId: message.id, index: index) }

    /// Long pauses were already shortened on the sender's device (docs/specs/chat-files.md "Pauses"):
    /// the file plays as it arrived.
    private var originalDuration: Double { item.duration ?? 0 }
    private var duration: Double { max(originalDuration, 0.1) }
    private var displayTime: Double { time }
    private var bars: [Int] { (item.waveform?.isEmpty == false ? item.waveform : nil) ?? Array(repeating: 40, count: 48) }
    private var received: Bool { message.authorId != "me" }
    private var store: TranscriptStore { TranscriptStore.shared }
    private var itemKey: String { MediaSyncLogic.itemKey(chat: chat.id, message: message.id, index: index) }
    /// An unknown sender's voice message that isn't here yet: a download button, no autoload.
    private var needsTap: Bool {
        received && message.details?.expiry == nil && !model.mediaKnown(chat)
            && !ChatMediaCache.shared.tapped.contains(itemKey)
            && model.mediaStore.parts(chat.id, message.id, index).isEmpty
    }

    private var canTranscribe: Bool {
        !requireOpen && !needsTap && !expired && syncState == nil &&
            TranscriptLookup.needsFallback(message: message, index: index, saved: store.saved)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if expired {
                // View-once and timed voice messages only.
                Text(L10n.Chats.mediaExpired).font(.lexend(12)).foregroundStyle(theme.muted)
            } else if let syncState {
                ChatFileUnavailable(requested: syncState == "requested") { model.requestMedia(chat.id, message.id, index) }
            } else {
                if requireOpen { Text(L10n.Groups.communityReviewUnchecked).font(.lexend(12)) }
                HStack(spacing: 8) {
                    Button {
                        if requireOpen { acceptedUnchecked = true }
                        if needsTap { model.allowMediaDownload(chat.id, message.id, index) }
                        toggle()
                    } label: {
                        ZStack {
                            Circle().fill(theme.accent)
                            if loading { ProgressView().tint(theme.inverse) }
                            else if needsTap { Image(systemName: "arrow.down").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.inverse) }
                            else { Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 15)).foregroundStyle(theme.inverse) }
                        }
                        .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(requireOpen ? L10n.Groups.communityReviewContinue : needsTap ? L10n.Chats.a11yDownloadVoice : playingInConversation ? L10n.Voice.stopSpeaking : playing ? L10n.Chats.a11yPauseVoice : L10n.Chats.a11yPlayVoice)
                    .accessibilityIdentifier(needsTap ? "voice-download" : "voice-play")
                    waveform
                    Text(ChatMediaLogic.clock(conversationTime ?? (playing || displayTime > 0 ? displayTime : duration)))
                        .font(.lexend(11.2)).monospacedDigit().foregroundStyle(theme.muted)
                        .accessibilityIdentifier("voice-time")
                    Button {
                        speed = speed == 1 ? 1.5 : speed == 1.5 ? 2 : 1
                        playback.setRate(speed, for: slot)
                    } label: {
                        Text(speed == 1.5 ? "1.5×" : "\(Int(speed))×").font(.lexend(11.2, .bold)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(theme.ink.opacity(0.09)))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.Chats.a11yPlaybackSpeed(speed: L10nFormat.number(Double(speed))))
                    .accessibilityIdentifier("voice-speed")
                }
                if !requireOpen { transcript }
            }
        }
        .task(id: canTranscribe) {
            guard canTranscribe else { return }
            model.ensureTranscript(for: message, index: index)
        }
        // The time label (the waveform reads the player every frame itself). The end comes from
        // the player's delegate: AVAudioPlayer puts currentTime back to 0 when it finishes.
        .onReceive(tick) { _ in
            guard let player, playing, player.isPlaying else { return }
            time = player.currentTime
            transcriptTime = time
        }
        .onChange(of: playback.lastFinished) { _, finished in
            guard finished == slot else { return }
            time = 0
            transcriptTime = .infinity
        }
    }

    /// The sender's 64 bars resampled to what fits (3 pt bars, 2 pt gaps), like the web. Drawing
    /// all 64 in an HStack squeezed them to ~0.3 pt each in the bubble: the waveform was invisible
    /// (Marco, 5 Dec 2026).
    /// Drawn twice: every bar darker, then the bright copy clipped at the position. The position
    /// is read from the player every frame while playing (TimelineView), so the bright part moves
    /// smoothly instead of in 0.1 s steps (Marco, 5 Dec 2026, like Telegram; web `.cf-bars`).
    private var waveform: some View {
        GeometryReader { proxy in
            let shown = ChatFilesLogic.fit(bars, count: max(8, Int((proxy.size.width + 2) / 5)))
            TimelineView(.animation(paused: !playing)) { _ in
                let now = conversationTime ?? (playing && !loading ? (player?.currentTime ?? displayTime) : displayTime)
                let share = min(1, max(0, now / duration))
                VoiceWaveformBars(bars: shown, progress: share)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                seek(Double(value.location.x / max(1, proxy.size.width)) * duration)
            })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel(L10n.Chats.a11yVoicePosition)
        .accessibilityValue(L10n.Chats.voicePositionValue(time: ChatMediaLogic.clock(displayTime), duration: ChatMediaLogic.clock(duration)))
        .accessibilityAdjustableAction { direction in
            seek(displayTime + (direction == .increment ? 5 : -5))
        }
        .accessibilityIdentifier("voice-waveform")
    }

    /// Full text until an on-device summary is ready (web: ChatFiles.tsx).
    @ViewBuilder private var transcript: some View {
        if let found = model.transcript(for: message, index: index) {
            let original = found.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let corrected = NameCorrections.shared.corrected(TranscriptStore.key(message.id, index), original: original)
            let trimmed = corrected ?? original
            let words = store.words(message.id, index)
            let readAloud = ReadAloudPlayer.shared
            let readAloudTime = readAloud.voiceTimes[slot]
            let follows = playing || (readAloudTime?.isFinite == true && readAloud.currentChat == chat.id
                && readAloud.currentMessage == message.id)
            let position = readAloudTime ?? transcriptTime
            let ends = SpokenWord.wordEnds(in: trimmed)
            let ranges = SpokenWord.alignedRanges(in: trimmed, words: words)
            let spoken: Int? = position.map { current in
                if current == .infinity { return trimmed.count }
                if ranges != nil {
                    let count = SpokenWord.completedCount(words, at: current)
                    return count == 0 ? 0 : ends[count - 1]
                }
                return SpokenWord.estimatedOffset(ends, at: current, duration: originalDuration)
            }
            Group {
                if textSelection == message.id {
                    transcriptText(trimmed, spoken: nil, rough: found.isRough, selecting: true, original: original)
                } else {
                    VoiceSummaryView(messageId: message.id, part: "voice-\(index)", text: original, automatic: true, followingPlayback: follows, sentAt: message.sentAt, received: received) {
                        transcriptText(trimmed, spoken: spoken, rough: found.isRough, selecting: false, original: original)
                    }
                }
            }
            .anchorPreference(key: MessageBubbleBounds.self, value: .bounds) { [MessageBubbleBounds.transcript(message.id): $0] }
            .id(found)
            .task(id: "\(original)/\(OnDeviceSummary.model ?? "")") {
                model.correctNames(message, index: index, in: chat.id, original: original)
            }
        } else if received, SpeechModelStore.shared.needsDownload || model.transcriptionModelState.isDownloading {
            TranscriptionModelDownload(title: L10n.Chats.transcribeHere)
        } else if store.isBusy(chat.id, message.id, index) {
            HStack(spacing: 6) { ProgressView(); Text(L10n.Voice.transcribingDevice).font(.lexend(12)).foregroundStyle(theme.muted) }
        }
    }

    private func transcriptText(_ text: String, spoken: Int?, rough: Bool, selecting: Bool, original: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Small grey label, so nobody takes the automatic text for what the sender typed
            // (Marco, 14 Dec 2026; web `.cf-transcript-label`).
            Text(L10n.Chats.transcribedOnDevice)
                .font(.lexend(11.2)).foregroundStyle(theme.muted)
                .accessibilityHint(L10n.Chats.transcribedOnDeviceHint)
                .help(L10n.Chats.transcribedOnDeviceHint)
                .accessibilityIdentifier("voice-transcript-label")
            if selecting {
                ChatSelectableText(text: text, identifier: "selected-voice-transcript")
            } else {
                ChatSpokenText(marked(text, original: original), through: spoken)
                    .font(.lexend(DesignTokens.fontBody)).foregroundStyle(theme.ink)
                    .lineSpacing(2.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(ChatMouseTextSelection())
                    .accessibilityIdentifier("voice-transcript")
            }
            if rough {
                Text(VoiceTranscript.roughLabel).font(.lexend(10)).italic().foregroundStyle(theme.muted)
                    .accessibilityIdentifier("voice-transcript-rough")
            }
        }
    }

    /// Names corrected on this device are underlined with dots.
    private func marked(_ text: String, original: String) -> AttributedString {
        var styled = AttributedString(text)
        guard text != original else { return styled }
        for found in NameCorrection.changed(original: original, corrected: text) {
            if let range = Range(found, in: styled) { styled[range].underlineStyle = Text.LineStyle(pattern: .dot) }
        }
        return styled
    }

    private func toggle() {
        if playingInConversation {
            ReadAloudPlayer.shared.stop()
        } else if playback.current == slot {
            if let player { time = player.currentTime }
            transcriptTime = time
            playback.paused(slot)
        } else if playback.held == slot {
            // Paused from the mini-player: go on where it was.
            playback.resumeHeld()
        } else {
            playback.play(slot, in: chat, model: model, at: time, rate: speed)
        }
    }

    private func seek(_ seconds: Double) {
        time = max(0, min(duration, seconds))
        transcriptTime = time
        playback.seek(time, in: slot)
    }

}

/// Animate the word count, so a word's glyphs change color together and stay in the original layout.
struct ChatSpokenText: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reducedMotion
    let value: AttributedString
    let offset: Int?

    init(_ value: AttributedString, through offset: Int?) {
        self.value = value
        self.offset = offset
    }

    var body: some View {
        let ends = offset == nil ? [] : SpokenWord.wordEnds(in: String(value.characters))
        let completed = Double(ends.prefix { $0 <= (offset ?? 0) }.count)
        ChatSpokenColorText(value: value, wordEnds: ends, isFollowing: offset != nil,
                            muted: theme.muted, ink: theme.ink, progress: completed)
            .animation(offset != nil && completed > 0 && !reducedMotion ? .easeOut(duration: 0.14) : nil, value: completed)
    }
}

private struct ChatSpokenColorText: View, Animatable {
    let value: AttributedString
    let wordEnds: [Int]
    let isFollowing: Bool
    let muted: Color
    let ink: Color
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Text(coloredText)
    }

    private var coloredText: AttributedString {
        guard isFollowing else { return value }
        var result = value
        result.foregroundColor = muted
        let completed = min(wordEnds.count, max(0, Int(progress)))
        let completedEnd = completed == 0 ? 0 : wordEnds[completed - 1]
        let index = result.characters.index(result.startIndex, offsetBy: completedEnd)
        result[result.startIndex..<index].foregroundColor = ink
        let fraction = progress - Double(completed)
        if completed < wordEnds.count, fraction > 0 {
            let end = result.characters.index(result.startIndex, offsetBy: wordEnds[completed])
            result[index..<end].foregroundColor = muted.mix(with: ink, by: fraction)
        }
        return result
    }
}

/// Tells the bubble its voice message played to the end (on the main thread).
final class VoicePlayerFinish: NSObject, AVAudioPlayerDelegate {
    @MainActor var done: ((Bool) -> Void)?
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.done?(flag) }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.done?(false) }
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
    @State private var documentShown = false
    @State private var document: PDFDocument?
    @State private var thumbnail: Data?
    @State private var thumbnailImage: CGImage?
    @State private var opening = false
    /// Media sync: "unavailable" or "requested".
    @State private var syncState: String?

    private var itemKey: String { MediaSyncLogic.itemKey(chat: chat.id, message: message.id, index: index) }
    private var name: String { item.filename ?? ChatMediaLogic.filename(message, index: index, mime: item.mime) }
    private var hasLocalFile: Bool {
        if let local = ChatMediaLogic.localURL(item, .full, storedIn: model.chatMediaFolder),
           FileManager.default.fileExists(atPath: local.path) { return true }
        return model.mediaStore.parts(chat.id, message.id, index).contains(.full)
            || ChatMediaCache.shared.data[ChatMediaCache.key(chat.id, message.id, index, .full)] != nil
    }
    private var isPdf: Bool { ChatFilesLogic.isPdf(item) }
    private var canPreview: Bool { isPdf || item.thumbnail == true }
    private var fileDetails: String {
        [item.size.map(ChatFilesLogic.format), item.pages.map { L10n.Chats.pageCount(count: $0) },
         ChatFilesLogic.risk(name) != nil ? L10n.Chats.checkBeforeOpening : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
    private var requiresExplicitOpen: Bool { CommunityReviewPolicy.protects(chat, message) }
    @State private var openedUnchecked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !requiresExplicitOpen, isPdf, let thumbnailImage {
                let image = Image(decorative: thumbnailImage, scale: 1)
                Button(action: openDocument) {
                    image.resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 448)
                        .background(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Chats.previewOf(file: name))
                .accessibilityIdentifier("chat-pdf-preview-\(index)")
            }
            row
            if requiresExplicitOpen && openedUnchecked && !documentShown {
                Button(L10n.Groups.communityReviewContinue, action: openDocument).buttonStyle(.pressable)
                    .accessibilityHint(L10n.Groups.communityReviewUnchecked)
            }
            if !requiresExplicitOpen, isPdf {
                DocumentSummaryView(messageId: message.id, index: index, legacy: item.summary) { progress in
                    guard let url = await export(), let pdf = PDFDocument(url: url), !pdf.isLocked else {
                        throw CancellationError()
                    }
                    return try await DocumentAttachment.summaryText(pdf, progress: progress)
                }
                .accessibilityIdentifier("chat-pdf-summary-\(index)")
            }
            if let syncState {
                ChatFileUnavailable(requested: syncState == "requested") { model.requestMedia(chat.id, message.id, index) }
            }
        }
        .task(id: "\(ChatMediaCache.shared.revisions[itemKey] ?? 0):\(item.thumbnail == true):\(model.mediaKnown(chat))") {
            await refreshSyncState()
            if item.thumbnail == true && !requiresExplicitOpen { await loadThumbnail() }
        }
        // The decrypted export copy goes with the row (made again on the next tap).
        .onDisappear {
            AppModel.removeChatMediaExport(exportURL)
            exportURL = nil
        }
        .coverPresentation(isPresented: $documentShown, onDismiss: { document = nil }) {
            ChatDocumentViewer(name: name, pdf: document, thumbnail: isPdf ? nil : thumbnail, loading: opening,
                               onClose: { documentShown = false }) {
                if ChatFilesLogic.risk(name) != nil {
                    documentShown = false
                    warning = true
                    return nil
                }
                return await export()
            }
        }
    }

    private func refreshSyncState() async {
        if model.mediaStore.isComplete(chat.id, message.id, index, kind: .file, thumbnail: item.thumbnail == true) { syncState = nil; return }
        if model.mediaStore.isRemoved(itemKey) || ChatMediaCache.shared.unavailable.contains(itemKey) {
            syncState = await model.mediaRequested(chat.id, message.id, index) ? "requested" : "unavailable"
        } else {
            syncState = nil
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            Button(action: openDocument) {
                HStack(spacing: 10) {
                    if !requiresExplicitOpen, !isPdf, let thumbnailImage {
                        let image = Image(decorative: thumbnailImage, scale: 1)
                        image.resizable().scaledToFit().frame(width: 52, height: 60)
                            .background(.white, in: RoundedRectangle(cornerRadius: 5))
                            .accessibilityHidden(true)
                    } else if !isPdf || thumbnail == nil {
                        FileIconView(name: name, mime: item.mime)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.lexend(13.6, .medium)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle)
                        Text(fileDetails)
                            .font(.lexend(11.2)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.pressableFlat)
            .disabled(!canPreview)
            .accessibilityLabel(canPreview ? "Open \(name)" : "\(name), \(item.size.map(ChatFilesLogic.format) ?? "file")")
            .accessibilityValue(canPreview ? fileDetails : "")
            .accessibilityIdentifier("chat-file-\(index)")
            if let exportURL {
                ShareLink(item: exportURL) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 16)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36).background(Circle().fill(theme.ink.opacity(0.08)))
                }
                .accessibilityLabel(L10n.Chats.mediaSaveShareFile(file: name))
                .accessibilityIdentifier("chat-file-share-\(index)")
            } else {
                Button {
                    if ChatFilesLogic.risk(name) != nil { warning = true } else { save() }
                } label: {
                    ZStack {
                        Circle().fill(theme.ink.opacity(0.08))
                        if busy { ProgressView() } else { Image(systemName: hasLocalFile ? "square.and.arrow.up" : "arrow.down").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink) }
                    }
                    .frame(width: 36, height: 36)
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityLabel(hasLocalFile ? L10n.Chats.mediaSaveShareFile(file: name) : L10n.Chats.download(file: name))
                .accessibilityIdentifier(hasLocalFile ? "chat-file-export-\(index)" : "chat-file-download-\(index)")
            }
        }
        .alert(L10n.Chats.riskyTitle, isPresented: $warning) {
            Button(L10n.Common.cancel, role: .cancel) {}
            Button(L10n.Chats.downloadAnyway, role: .destructive) { save() }
        } message: {
            Text(ChatFilesLogic.warning(name))
        }
    }

    private func loadThumbnail() async {
        let data = try? await model.chatMediaData(chat, message, index: index, part: .thumb)
        guard !Task.isCancelled else { return }
        thumbnail = data
        let key = message.details?.expiry == nil ? "\(itemKey)/document/\(ChatMediaCache.shared.revisions[itemKey] ?? 0)" : nil
        let image = await ChatThumbnails.shared.image(key: key, pixels: 768) { data }
        if !Task.isCancelled { thumbnailImage = image }
    }

    private func openDocument() {
        guard canPreview, !opening else { return }
        if requiresExplicitOpen && !openedUnchecked {
            openedUnchecked = true
            return
        }
        ChatMediaCache.shared.tapped.insert(itemKey)
        documentShown = true
        opening = true
        Task { @MainActor in
            defer { opening = false }
            if isPdf, let url = await export(), let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount > 0 {
                if documentShown { document = pdf }
            } else if !isPdf, thumbnail == nil {
                await loadThumbnail()
            }
        }
    }

    private func save() {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            exportURL = await export()
        }
    }

    private func export() async -> URL? {
        if let exportURL { return exportURL }
        ChatMediaCache.shared.tapped.insert(itemKey)
        do {
            let url = try await model.chatMediaExport(chat, message, index: index)
            exportURL = url
            return url
        } catch {
            let next = await ChatMediaTile.state(for: error, chat: chat, message: message, index: index, model: model)
            if next == "unavailable" || next == "requested" {
                syncState = next
            } else {
                model.notify(next == "expired" ? L10n.Chats.fileExpiredNamed(file: name) : L10n.Chats.fileDownloadError(file: name))
            }
            return nil
        }
    }
}

/// A voice message or file that isn't on this device and gone from the server
/// (docs/specs/media-sync.md §4): never "expired".
struct ChatFileUnavailable: View {
    @Environment(\.theme) private var theme
    let requested: Bool
    let request: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(MediaSyncLogic.Copy.notAvailable).font(.lexend(12.8, .semibold)).foregroundStyle(theme.ink)
                .accessibilityIdentifier("chat-file-not-available")
            if requested {
                Text(MediaSyncLogic.Copy.requested).font(.lexend(12)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat-file-requested")
            } else {
                Button(action: request) {
                    Text(MediaSyncLogic.Copy.request).font(.lexend(12, .semibold)).foregroundStyle(theme.inverse)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("chat-file-request")
            }
        }
        .accessibilityElement(children: .contain)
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

/// A PDF's AI summary (Marco, 14 Dec 2026): only on request ("Summarize" in the message menu), with real
/// progress while its pages are read and summarised, then shared with the chat. Older PDFs may carry
/// the sender's bullets, shown as one paragraph. Web counterpart: ChatFiles.tsx `DocumentSummary`.
struct DocumentSummaryView: View {
    @Environment(\.sharedSummaries) private var sharedSummaries
    @Environment(\.summaryChatId) private var chatId
    @Environment(AppModel.self) private var model
    let messageId: String
    let index: Int
    let legacy: [String]?
    let text: @MainActor (@escaping @MainActor (Double) -> Void) async throws -> String

    private var part: String { "pdf-\(index)" }
    private var key: String { MessageSummaryStore.key(chatId ?? "", messageId, part) }

    var body: some View {
        let store = MessageSummaryStore.shared
        let state = store.state(key)
        let shared = sharedSummaries["\(messageId)/\(part)"]
        let legacyText = legacy.map(VoiceSummary.paragraph).flatMap { $0.isEmpty ? nil : $0 }
        VStack(alignment: .leading, spacing: 4) {
            if case .working(let phase) = state {
                SummaryProgressView(phase: phase) { store.cancel(key) }
            }
            if case .done(let local) = state {
                SummaryParagraph(text: local.text, note: MessageSummaries.note(local.model))
            } else if let shared {
                SummaryParagraph(text: shared.text, note: shared.note)
            } else if let legacyText {
                SummaryParagraph(text: legacyText, note: nil)
            }
            if case .failed(let reason) = state {
                SummaryFailureNote(reason: reason)
            }
        }
        .task(id: key) {
            guard let chatId else { return }
            await store.load(key, context: "pdf:\(messageId)/\(index)", share: share(chatId), sharedExists: shared != nil)
        }
        .onChange(of: store.requestCount(key)) {
            guard let chatId else { return }
            let again = shared != nil || legacyText != nil || { if case .done = state { return true }; return false }()
            store.run(key, kind: .document, context: "pdf:\(messageId)/\(index)", source: text, share: share(chatId), again: again)
        }
    }

    private func share(_ chatId: String) -> MessageSummaryStore.Share? {
        model.summaryShare(chatId: chatId, target: messageId, part: part)
    }
}
