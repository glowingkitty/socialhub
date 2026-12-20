// The transcript seam for the voice bubble (described at the top of SpeechModelStore.swift;
// docs/specs/voice-transcription.md "C. Voice messages"), and the UI-test fixture behind
// `-SHTestTranscriber` (a fake engine: a fixed transcript at once, no model, no download).
import AVFoundation
import Foundation
import SocialHubKit

extension AppModel {
    /// The transcript under voice message `index` of `message`: the one sent inside the message,
    /// else this account's saved one; nil when there is none (yet).
    func transcript(for message: Message, index: Int) -> VoiceTranscript? {
        TranscriptStore.shared.transcript(message, index)
    }

    /// `.downloading(share)` (show the note with a progress bar), `.ready` or `.unavailable(reason)`.
    var transcriptionModelState: TranscriptionModelState { SpeechModelStore.shared.state }

    private var transcriptionOwner: String {
        guest.live?.status?.accountId ?? guest.live?.status?.deviceId ?? "demo"
    }

    func voiceTranscriptionNotice(in chatId: String) -> Date? {
        TranscriptStore.shared.notice(in: chatId, owner: transcriptionOwner)
    }

    /// When eligible audio appears without a transcript, queue on-device transcription and
    /// publish the result encrypted to the participants.
    func ensureTranscript(for message: Message, index: Int) {
        guard TranscriptLookup.needsFallback(message: message, index: index, saved: TranscriptStore.shared.saved),
              let chat = state.conversations.first(where: { chat in chat.messages.contains { $0.id == message.id } }) else { return }
        TranscriptStore.shared.ensure(chatId: chat.id, message: message, index: index, live: guest.live, owner: transcriptionOwner) { [weak self] in
            guard let self else { throw CancellationError() }
            let data = try await self.chatMediaData(chat, message, index: index, part: .full)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(message.id)-\(index)-\(UUID().uuidString).m4a")
            try await Task.detached { try PrivateTemporaryFiles.write(data, to: url) }.value
            return url
        }
    }

    /// Launch: check installed models and register the sender's transcription after Stop.
    func startTranscription() {
        SpeechModelStore.shared.prepare()
        SpeechBenchmarkRunner.runIfRequested()
        voice.onRecorded = { [weak self] chatId, upload in
            guard let self else { return }
            TranscriptStore.shared.beginSender(upload, in: chatId, owner: self.transcriptionOwner)
        }
        if Self.transcriptFixtureRequested { seedTranscriptFixture() }
    }

    static var transcriptFixtureRequested: Bool { ProcessInfo.processInfo.arguments.contains("-SHTestTranscriber") }

    /// `-SHTestTranscriber`: a received voice message without a transcript in Christopher's chat,
    /// so the receiver's automatic fallback can be seen (TranscriptionUITests).
    func seedTranscriptFixture() {
        guard let index = state.conversations.firstIndex(where: { $0.id == "christopher" }),
              let author = state.conversations[index].personIds.first,
              !state.conversations[index].messages.contains(where: { $0.id == "voice-fixture-received" || $0.id == "summary-fixture-text" }) else { return }
        if ProcessInfo.processInfo.arguments.contains("-SHResetVoiceNotice") {
            TranscriptStore.shared.resetNoticeFixture(chatId: "christopher", messageId: "voice-fixture-received")
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestTextSummary") {
            let text = """
                Saturday's repair workshop is in the ground-floor room at ten.
                The elevator is out this week, so please take the corridor past reception.
                Omar will bring the orange extension cord.
                We still need someone to bring the sewing kit.
                Leave plug-in appliances for the next session.
                Please return the room key to reception by twelve fifteen.
                """
            let now = Date()
            state.conversations[index].messages.append(Message(
                id: "summary-fixture-text", authorId: author, text: text,
                time: ChatMessages.clock(now), sentAt: now
            ))
            return
        }
        #endif
        let folder = chatMediaFolder
        let name = "voice-fixture-received.m4a"
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000,
                                       AVNumberOfChannelsKey: 1]
        if let file = try? AVAudioFile(forWriting: url, settings: settings),
           let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 51_200) {
            buffer.frameLength = 51_200
            buffer.floatChannelData?[0].update(repeating: 0, count: 51_200)
            try? file.write(from: buffer)
        }
        var item = ChatMedia(kind: .audio, width: 1, height: 1, duration: 3.2, filename: "Voice message.m4a", mime: "audio/mp4", // i18n-ignore: UI-test fixture file name
                             stored: ["full": name])
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestVoiceSummary") {
            item.transcript = VoiceTranscript(text: """
                Saturday's repair workshop is in the ground-floor room at ten in the morning. The elevator \
                is out this week, so please tell volunteers to take the corridor past reception. Omar will \
                bring the orange extension cord and we still need someone to bring the sewing kit. The \
                electrician is away, so we can look at battery toys and do small sewing repairs. We need to \
                leave plug-in appliances for the next session. Please return the room key to reception by \
                twelve fifteen after the event.
                """, lang: "en")
        }
        #endif
        item.pausesRemoved = true
        item.waveform = (0..<64).map { ($0 * 53) % 256 }
        item.size = 4000
        let now = Date()
        let message = Message(id: "voice-fixture-received", authorId: author, text: "", time: ChatMessages.clock(now), sentAt: now,
                              media: [item])
        state.conversations[index].messages.append(message)
    }
}
