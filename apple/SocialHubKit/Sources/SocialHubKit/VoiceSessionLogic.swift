import Foundation

/// The voice recording that keeps running while you move around the app (docs/specs/chat-files.md
/// "Recording while you move around"; web `frontend/src/lib/voice-session.ts`): the pill's words,
/// the "finish first" dialog, and the draft kept on the device in case the app is closed.
public enum VoiceSessionLogic {
    /// What waits for the recording to finish.
    public enum Block: Sendable, Equatable { case call, recording }

    /// The pill: "0:42 · Anna" next to the red dot.
    public static func pillText(title: String, elapsed: Double) -> String {
        "\(ChatMediaLogic.clock(elapsed)) · \(title)"
    }
    /// The pill's accessibility label (web `Back to the recording for …`).
    public static func pillLabel(title: String, elapsed: Double, paused: Bool) -> String {
        "Back to the recording for \(title), \(ChatMediaLogic.clock(elapsed))\(paused ? ", paused" : "")"
    }
    public static let blockTitle = "Finish your voice message first"
    public static func blockMessage(title: String, _ block: Block) -> String {
        "You’re recording a voice message for \(title). Send or cancel it before \(block == .call ? "starting a call" : "recording another one")."
    }
    public static func readyToSend(title: String) -> String {
        "Your voice message for \(title) is ready to send in the chat."
    }
    public static let unrecoverable = "A voice message that was being recorded here couldn’t be recovered."

    /// A file name for a chat's draft (chat ids may hold characters a file name can't).
    public static func draftName(chatId: String) -> String {
        Data(chatId.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Stored next to the recording: whose it is and whether it was stopped (complete) or cut
    /// off mid-recording (the app was closed).
    public struct DraftMeta: Codable, Sendable, Equatable {
        public var chatId: String
        public var title: String
        public var complete: Bool
        public var elapsed: Double
        public init(chatId: String, title: String, complete: Bool, elapsed: Double) {
            self.chatId = chatId; self.title = title; self.complete = complete; self.elapsed = elapsed
        }
    }

    /// Recorded time with pauses left out (the recorder's own clock where it has one).
    public struct Clock: Sendable, Equatable {
        public private(set) var started: Date
        public private(set) var pausedAt: Date?
        public private(set) var pausedTotal: TimeInterval = 0
        public init(started: Date) { self.started = started }
        public mutating func pause(at now: Date) { if pausedAt == nil { pausedAt = now } }
        public mutating func resume(at now: Date) {
            if let pausedAt { pausedTotal += now.timeIntervalSince(pausedAt) }
            pausedAt = nil
        }
        public func elapsed(at now: Date) -> TimeInterval {
            max(0, now.timeIntervalSince(started) - pausedTotal - (pausedAt.map { now.timeIntervalSince($0) } ?? 0))
        }
    }
}
