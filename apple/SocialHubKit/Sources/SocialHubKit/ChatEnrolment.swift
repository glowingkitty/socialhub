// When this device looks again for devices that are missing from a chat (`group_maintain`).
// Normally every ten minutes per chat. In a chat with new activity a device can be missing only
// because it had no free key package at that moment (another chat had just taken it): the first
// looks follow each other quickly, so that device can send within a minute instead of ten.
// Web: frontend/src/lib/chat-enrolment.ts.
import Foundation

public enum ChatEnrolment {
    public enum Look: Equatable, Sendable { case usual, early }

    static let usual: TimeInterval = 600
    static let soon: TimeInterval = 15
    static let earlyPasses = 3
    static let recent: TimeInterval = 180

    /// Whether to look now, and whether that is one of the few early looks.
    public static func lookDue(now: Date, last: Date?, early: Int, activityAt: Date?) -> Look? {
        guard let last else { return .usual }
        let since = now.timeIntervalSince(last)
        if since >= usual { return .usual }
        guard let activityAt, now.timeIntervalSince(activityAt) < recent else { return nil }
        return early < earlyPasses && since >= soon ? .early : nil
    }
}
