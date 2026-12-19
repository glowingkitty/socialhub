import Foundation

/// The voice recording that keeps running while you move around the app (docs/specs/chat-files.md
/// "Recording while you move around"; web `frontend/src/lib/voice-session.ts`): the pill's words,
/// the "finish first" dialog, and the draft kept on the device in case the app is closed.
public enum VoiceSessionLogic {
    /// What waits for the recording to finish.
    /// Another chat's recording runs. A call never waits for a recording (owner, 13 Dec 2026): it
    /// pauses it instead (VoiceSession.pauseForCall).
    public enum Block: Sendable, Equatable { case recording }

    /// The pill: "0:42 · Anna" next to the red dot.
    public static func pillText(title: String, elapsed: Double) -> String {
        "\(ChatMediaLogic.clock(elapsed)) · \(title)" // i18n-ignore: time and a name
    }
    /// The pill's accessibility label (web `Back to the recording for …`).
    public static func pillLabel(title: String, elapsed: Double, paused: Bool) -> String {
        paused
            ? L10n.Voice.a11yBackToRecordingPaused(name: title, time: ChatMediaLogic.clock(elapsed))
            : L10n.Voice.a11yBackToRecording(name: title, time: ChatMediaLogic.clock(elapsed))
    }
    public static var blockTitle: String { L10n.Voice.blockTitle }
    public static func blockMessage(title: String, _ block: Block) -> String {
        L10n.Voice.blockBodyVoice(name: title)
    }
    public static func readyToSend(title: String) -> String {
        L10n.Voice.readyToSend(name: title)
    }
    public static var unrecoverable: String { L10n.Voice.recoverFailed }
    /// The soft limit was reached: the recording stopped by itself and waits as the preview.
    public static var limitNote: String {
        L10n.Voice.limitNote(minutes: Int(ChatFilesLogic.maxVoiceSeconds / 60))
    }
    /// The recording timer: the time, or the time left near the soft limit ("0:30 left").
    /// How long the timer's accent pulse lasts after a full minute.
    public static let pulseSeconds = 1.2
    /// Minute feedback: one haptic pulse at 1:00, two at 2:00, three at 3:00 and so on. Returns the
    /// minute reached when `elapsed` crossed a full minute since `previous` (the latest if several
    /// passed at once), else nil. None at the limit itself: the recording stops there.
    public static func minuteMark(previous: Double, elapsed: Double) -> Int? {
        let minute = Int(elapsed / 60)
        guard minute >= 1, minute > Int(previous / 60), elapsed < ChatFilesLogic.maxVoiceSeconds else { return nil }
        return minute
    }
    /// The minute whose pulse the timer shows right now (the first moments after a full minute).
    public static func pulseMinute(elapsed: Double) -> Int? {
        let minute = Int(elapsed / 60)
        guard minute >= 1, elapsed < ChatFilesLogic.maxVoiceSeconds, elapsed - Double(minute * 60) < pulseSeconds else { return nil }
        return minute
    }
    /// Seconds between the pulses of a minute mark (web: 40 ms pulses, 140 ms gaps).
    public static let pulseGap = 0.18
    public static func timerText(elapsed: Double) -> (text: String, warn: Bool) {
        let left = ChatFilesLogic.maxVoiceSeconds - elapsed
        if left <= ChatFilesLogic.voiceWarnSeconds {
            let time = ChatMediaLogic.clock(max(0, left))
            return (L10n.Voice.timeLeft(time: time), true)
        }
        return (ChatMediaLogic.clock(elapsed), false)
    }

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

/// Press and hold the microphone (docs/specs/chat-files.md "Recording"; web
/// `frontend/src/lib/voice-hold.ts`, same thresholds): release sends, slide left cancels, slide up
/// locks (hands-free), and a quick tap records hands-free.
public enum VoiceHold {
    /// Slide this far left (points) to cancel.
    public static let cancelDistance = 110.0
    /// Slide this far up (points) to lock.
    public static let lockDistance = 80.0
    /// Shorter presses are a tap.
    public static let minimumHold = 0.4
    public static var hint: String { L10n.Voice.holdToRecord }

    public enum Outcome: Sendable, Equatable { case cancel, lock }

    /// Only left and up count (never positive).
    public static func offset(dx: Double, dy: Double) -> (dx: Double, dy: Double) { (min(0, dx), min(0, dy)) }

    /// What the slide does once it passes a threshold; up wins over left (lock is the safer one).
    public static func outcome(dx: Double, dy: Double) -> Outcome? {
        let (x, y) = offset(dx: dx, dy: dy)
        if -y >= lockDistance { return .lock }
        if -x >= cancelDistance { return .cancel }
        return nil
    }

    public static func isTap(held seconds: Double) -> Bool { seconds < minimumHold }
}
