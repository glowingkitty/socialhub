// UI test proof only (`-SHProofLockScreen`, LockScreenProofUITests): a joined event at xHain that
// starts in 75 minutes, so the Lock Screen shows its event Live Activity and, a few seconds after
// launch, its "In 1 hour" reminder with the picture. Built from the demo fixture event at xHain;
// nothing is sent anywhere.
#if os(iOS)
import Foundation
import SocialHubKit
import UserNotifications

enum LockScreenProof {
    nonisolated static let on = ProcessInfo.processInfo.arguments.contains("-SHProofLockScreen")
    nonisolated static let eventId = "proof-dream-network" // i18n-ignore: fixture id

    @MainActor
    static func install(_ model: AppModel) {
        guard on, !model.state.events.contains(where: { $0.id == eventId }),
              var event = model.state.events.first(where: { $0.spaceId == "xhain" }) else { return } // i18n-ignore: fixture id
        let start = Date().addingTimeInterval(75 * 60)
        event.id = eventId
        event.title = "Dream network" // i18n-ignore: proof fixture (content, not UI text)
        event.startsAt = SharedFormatters.isoSeconds(start)
        event.endsAt = SharedFormatters.isoSeconds(start.addingTimeInterval(4 * 3600))
        event.going = true
        event.interested = false
        event.cancelled = nil
        model.state.events.insert(event, at: 0)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// The proof's reminder fires a few seconds after it is scheduled instead of at its time.
    nonisolated static func trigger(_ reminder: Joined.Reminder) -> UNNotificationTrigger? {
        on ? UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false) : nil
    }

    /// Only the proof event's hour-before reminder.
    nonisolated static func keep(_ reminder: Joined.Reminder) -> Bool {
        !on || (reminder.eventId == eventId && reminder.kind == .soon)
    }
}
#endif
