// When a live post's media is tried again (web demo-post-store.ts `remoteFailedOnce`, `mediaGone`).
// Marco, 12 Dec 2026: post photos stayed grey placeholders for a whole session after one failure.
import Foundation

public enum LiveMediaRetry {
    /// After the first and second failure; after the third the card says "not available".
    public static let delays: [Duration] = [.seconds(2), .seconds(8)]

    public static func delay(afterAttempt attempt: Int) -> Duration? {
        delays.indices.contains(attempt - 1) ? delays[attempt - 1] : nil
    }

    /// The core's error says the media is gone for good (deleted, expired, unknown or damaged):
    /// no retries, the card says "not available" at once.
    public static func gone(_ text: String) -> Bool {
        text.range(of: #"\b(?:404|410)\b|expired|unavailable|not_found|unknown_media|integrity_failed"#,
                   options: .regularExpression) != nil
    }
}
