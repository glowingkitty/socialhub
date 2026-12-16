import Foundation

// State behind the model download's and the voice recording's Live Activities
// (docs/specs/live-activities.md). Nothing here carries message content, transcripts or keys.

public enum ModelDownloadPhase: String, Codable, Hashable, Sendable {
    case downloading, waiting, verifying, done, failed
}

public struct ModelDownloadStatus: Codable, Hashable, Sendable {
    public var phase: ModelDownloadPhase
    public var received: Int64
    public var total: Int64

    public init(phase: ModelDownloadPhase, received: Int64, total: Int64) {
        self.phase = phase
        self.total = max(0, total)
        self.received = min(max(0, received), self.total)
    }

    public var fraction: Double { total > 0 ? Double(received) / Double(total) : 0 }
}

/// Keeps Live Activity updates within ActivityKit's limits: a new phase goes out at once, progress
/// at most every `interval` seconds and only when the whole percentage moved.
public struct ActivityThrottle: Sendable {
    private let interval: TimeInterval
    private var sent: (status: ModelDownloadStatus, at: Date)?

    public init(interval: TimeInterval = 2) { self.interval = interval }

    public mutating func shouldSend(_ status: ModelDownloadStatus, at date: Date) -> Bool {
        if let sent, sent.status.phase == status.phase,
           date.timeIntervalSince(sent.at) < interval || Int(sent.status.fraction * 100) == Int(status.fraction * 100) {
            return false
        }
        sent = (status, date)
        return true
    }
}

/// What to do with a model download found again after the app was suspended or closed.
public enum ModelDownloadRecovery: Equatable, Sendable {
    /// Nothing was asked for, or the model is already there.
    case nothing
    /// The system is still downloading it.
    case attach
    /// Every byte arrived but the checksum wasn't finished.
    case verify
    /// The transfer is gone: start it again (with the resume data, when there is some).
    case restart

    public static func decide(pending: Bool, installed: Bool, running: Bool, completeFile: Bool) -> Self {
        if installed { return .nothing }
        if running { return .attach }
        guard pending else { return .nothing }
        return completeFile ? .verify : .restart
    }
}

/// The voice recording's Live Activity: a running timer counts from `startedAt` on its own, so it
/// only needs an update when the recording pauses or continues.
public struct VoiceActivityState: Codable, Hashable, Sendable {
    public var paused: Bool
    public var startedAt: Date
    public var elapsed: TimeInterval

    public init(paused: Bool, elapsed: TimeInterval, now: Date) {
        self.paused = paused
        self.elapsed = max(0, elapsed)
        startedAt = now.addingTimeInterval(-self.elapsed)
    }

    /// The state to send after `current`, or nil when nothing visible changed.
    public static func next(after current: Self?, paused: Bool, elapsed: TimeInterval, now: Date) -> Self? {
        // While paused the recorder reports the exact length a moment later.
        if let current, current.paused == paused, !paused || Int(current.elapsed) == Int(elapsed) { return nil }
        return Self(paused: paused, elapsed: elapsed, now: now)
    }
}
