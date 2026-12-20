// Voice messages recorded on the Apple Watch (docs/specs/voice-transcription.md "Watch"):
// record → hand the audio to the paired iPhone for transcription (Apple's recognition or Voz; there
// is no speech API on watchOS and Voz does not run there) → keep the message in an outbox → send it
// when the Watch is online. The transcript is optional, so the send never waits for the iPhone
// longer than `phoneWait`; a transcript that arrives while the message is still queued is added.
import Foundation

public struct WatchVoiceEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var chatId: String
    public var createdAt: Date
    public var duration: Double?
    public var waveform: [Int]?
    public var transcript: VoiceTranscript?
    /// The audio was queued to the iPhone for transcription.
    public var handedToPhone: Bool
    /// The iPhone answered (with a transcript or without one).
    public var phoneAnswered: Bool
    public var attempts: Int

    public init(id: String, chatId: String, createdAt: Date, duration: Double? = nil, waveform: [Int]? = nil,
                transcript: VoiceTranscript? = nil, handedToPhone: Bool = false, phoneAnswered: Bool = false,
                attempts: Int = 0) {
        self.id = id; self.chatId = chatId; self.createdAt = createdAt; self.duration = duration
        self.waveform = waveform; self.transcript = transcript; self.handedToPhone = handedToPhone
        self.phoneAnswered = phoneAnswered; self.attempts = attempts
    }
}

public enum WatchVoiceOutboxLogic {
    /// The longest a message waits for the iPhone's transcript before it is sent without one.
    public static let phoneWait: TimeInterval = 15
    /// A message that could not be sent for this long is dropped.
    public static let lifetime: TimeInterval = 7 * 24 * 3600
    public static let maxEntries = 20

    public static func isExpired(_ entry: WatchVoiceEntry, now: Date) -> Bool {
        now.timeIntervalSince(entry.createdAt) > lifetime
    }

    /// Whether the message may be sent now (ignoring the network: a failed send just stays queued).
    public static func isReadyToSend(_ entry: WatchVoiceEntry, now: Date) -> Bool {
        if entry.transcript != nil || entry.phoneAnswered || !entry.handedToPhone { return true }
        return now.timeIntervalSince(entry.createdAt) >= phoneWait
    }

    /// The oldest message that is ready, so messages leave in the order they were recorded.
    public static func next(_ entries: [WatchVoiceEntry], now: Date) -> WatchVoiceEntry? {
        entries.sorted { $0.createdAt < $1.createdAt }.first { isReadyToSend($0, now: now) && !isExpired($0, now: now) }
    }

    /// The seconds until the next message becomes ready by waiting out the iPhone, or nil.
    public static func nextWake(_ entries: [WatchVoiceEntry], now: Date) -> TimeInterval? {
        entries.filter { !isReadyToSend($0, now: now) }
            .map { max(0.5, phoneWait - now.timeIntervalSince($0.createdAt)) }.min()
    }

    public static func applyingAnswer(to entries: [WatchVoiceEntry], id: String, text: String?, language: String?) -> [WatchVoiceEntry] {
        entries.map { entry in
            guard entry.id == id else { return entry }
            var copy = entry
            copy.phoneAnswered = true
            if let text, let transcript = SenderTranscriptRule.transcript(text: text, language: language) {
                copy.transcript = transcript
            }
            return copy
        }
    }

    /// Adds `entry`, drops expired ones and keeps the newest `maxEntries`.
    public static func adding(_ entry: WatchVoiceEntry, to entries: [WatchVoiceEntry], now: Date) -> [WatchVoiceEntry] {
        let kept = (entries + [entry]).filter { !isExpired($0, now: now) }.sorted { $0.createdAt < $1.createdAt }
        return Array(kept.suffix(maxEntries))
    }
}

/// The messages between the Watch and the iPhone (WatchConnectivity file and user-info keys).
public enum WatchVoiceHandoff {
    public static let kindKey = "kind"
    public static let idKey = "id"
    public static let textKey = "text"
    public static let languageKey = "lang"
    /// File transfer Watch → iPhone: a voice message to transcribe. Metadata: kind, id.
    public static let requestKind = "voice-transcribe"
    /// User info iPhone → Watch: the answer. Keys: kind, id, text (empty when none), lang.
    public static let answerKind = "voice-transcript"

    public static func request(id: String) -> [String: Any] { [kindKey: requestKind, idKey: id] }

    public static func answer(id: String, text: String?, language: String?) -> [String: Any] {
        [kindKey: answerKind, idKey: id, textKey: text ?? "", languageKey: language ?? ""]
    }

    public static func parseAnswer(_ info: [String: Any]) -> (id: String, text: String?, language: String?)? {
        guard info[kindKey] as? String == answerKind, let id = info[idKey] as? String, !id.isEmpty else { return nil }
        let text = (info[textKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let language = (info[languageKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (id, text, language)
    }

    public static func requestId(_ metadata: [String: Any]?) -> String? {
        guard let metadata, metadata[kindKey] as? String == requestKind, let id = metadata[idKey] as? String, !id.isEmpty
        else { return nil }
        return id
    }
}
