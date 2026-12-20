// Local notifications for joined events (the morning of the day and an hour before), kept equal
// to the plan in SocialHubKit `Joined.reminders`: changed events move, left ones are withdrawn.
// Also writes `KnownNames`. Web counterpart: frontend/src/lib/event-reminders.ts.
import Foundation
import UserNotifications
import SocialHubKit

@MainActor
final class EventReminders {
    static let shared = EventReminders()
    static let eventKey = "socialhubEvent" // i18n-ignore: notification userInfo key

    private weak var model: AppModel?
    private var loop: Task<Void, Never>?
    private var planned: [Joined.Reminder]?
    private var pendingOpen: String?
    /// UI tests never schedule real notifications.
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")

    func start(_ model: AppModel) {
        self.model = model
        if let id = pendingOpen { pendingOpen = nil; model.openEvent(id) }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                // Joins and changes from other devices: on launch and every 15 minutes.
                if tick % 180 == 1 {
                    self?.model?.refreshEvents()
                    self?.model?.refreshConferences()
                }
                tick += 1
                self?.update()
            }
        }
    }

    /// Tapping a reminder opens its event.
    func open(_ id: String) {
        if let model { model.openEvent(id) } else { pendingOpen = id }
    }

    /// Only a loaded list counts: an empty one before loading must not withdraw anything.
    private var events: [EventItem]? {
        guard let model else { return nil }
        if model.guest.isLive {
            guard let live = model.guest.live, live.isSignedIn, live.events != nil else { return nil }
        }
        return model.catalogEvents.filter { !model.isFiller(event: $0) }
    }

    func update() {
        guard let model, let events else { return }
        KnownNames(spaces: model.catalogSpaces.filter { $0.saved && !model.isFiller(space: $0) }.map(\.title),
                   events: Joined.upcoming(events).map(\.title)).save()
        CalendarSync.shared.refresh(events)
        guard enabled else { return }
        let now = Date()
        let next = Joined.reminders(events, now: now, locked: model.appLock.settings.enabled) {
            $0.formatted(date: .omitted, time: .shortened)
        }
        guard next != planned else { return }
        planned = next
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status != .denied, status != .notDetermined else { planned = nil; return }
            let kept = Set(next.map(\.id))
            let stale = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(Joined.reminderPrefix) && !kept.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for reminder in next {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.userInfo = [Self.eventKey: reminder.eventId]
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
                try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }

    /// A starred session was moved, got a new room or was cancelled (ConferenceChanges): tell the person
    /// now. Tapping the notification opens the session.
    func announce(_ notices: [ConferenceNotice], locked: Bool) {
        guard enabled else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status != .denied, status != .notDetermined else { return }
            for notice in notices {
                let content = UNMutableNotificationContent()
                content.title = ConferenceText.changeTitle
                content.body = locked ? "" : notice.text
                content.sound = .default
                content.userInfo = [Self.eventKey: notice.eventId]
                try? await center.add(UNNotificationRequest(identifier: "conference-change:\(notice.id)", content: content, // i18n-ignore: notification id
                                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
            }
        }
    }

    /// Sign-out and "Delete account" (ChatReminders withdraws the pending notifications).
    func forget() {
        planned = nil
        KnownNames.clear()
    }
}
