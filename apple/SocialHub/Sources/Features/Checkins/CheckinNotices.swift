// A space check-in notification (docs/specs/check-ins.md "Notifications"): a background push
// carrying only a preview sealed to this device. The app opens it with this device's notification
// key and raises a local notification only when that space is saved here, not muted and check-ins
// are on. The server can't know who saved what, so it can't send a visible alert: the Notification
// Service Extension may not drop one without Apple's filtering entitlement. iOS delivers
// background pushes on its own schedule (not to a force-quit app); the check-in still shows in
// People with the next card sync. The saved list and settings are copied to this device's
// defaults for a background launch, never sent anywhere.
//
// Web counterpart: none (web shows space check-ins in People only; no push).
import Foundation
import UserNotifications
import SocialHubKit

enum CheckinNotices {
    private static let savedKey = "socialhub-checkin-saved-spaces" // i18n-ignore: defaults key
    private static let settingsKey = "socialhub-checkin-settings" // i18n-ignore: defaults key
    static let kind = "space_checkin"
    static let category = "checkin-space"
    static let hereAction = "checkin-here"
    static let notNowAction = "checkin-not-now"
    static let spaceKey = "checkinSpace" // i18n-ignore: notification userInfo key

    /// What a background launch needs to decide (this device only).
    @MainActor
    static func remember(saved: [String], settings: Checkins.Settings) {
        PrivatePrefs.shared.set(saved.sorted(), forKey: savedKey)
        if let data = try? JSONEncoder().encode(settings) { PrivatePrefs.shared.set(data, forKey: settingsKey) }
    }

    /// Handles a `space_checkin` push. True when a notification was raised.
    static func handle(_ userInfo: [AnyHashable: Any], now: Date = Date()) async -> Bool {
        guard let sealed = userInfo["sealed"] as? String, let key = NotificationKeychain.load(),
              let plaintext = try? NotificationSeal.open(sealed, privateKey: key) else { return false }
        let saved = Set(PrivatePrefs.shared.stringArray(forKey: savedKey) ?? [])
        let settings = PrivatePrefs.shared.data(forKey: settingsKey)
            .flatMap { try? JSONDecoder().decode(Checkins.Settings.self, from: $0) } ?? Checkins.Settings()
        guard let notice = Checkins.notice(plaintext, saved: saved, settings: settings, now: now) else { return false }
        let content = UNMutableNotificationContent()
        content.title = L10n.Checkins.notifyTitle(name: notice.from, space: notice.spaceTitle)
        content.body = L10n.Checkins.notifyBody
        QuietNotifications.apply(content) // lockdown: "New message" only
        content.threadIdentifier = "checkin:\(notice.spaceId)"
        content.userInfo = [spaceKey: notice.spaceId]
        let request = UNNotificationRequest(identifier: "checkin:\(notice.spaceId):\(notice.from.hashValue)", content: content, trigger: nil)
        return (try? await UNUserNotificationCenter.current().add(request)) != nil
    }

    /// The nudge for a saved space while the app is in the background (iOS can't start a Live
    /// Activity then): "At xHain?" with I'm here and Not now. Local only: no server, no push.
    static func nearby(_ space: SpaceItem) async {
        let content = UNMutableNotificationContent()
        content.title = L10n.Checkins.liveNear(space: space.title)
        content.body = L10n.Checkins.spaceExplain
        QuietNotifications.apply(content) // lockdown: "New message" only
        content.categoryIdentifier = category
        content.userInfo = [spaceKey: space.id]
        let request = UNNotificationRequest(identifier: "checkin-near:\(space.id)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static var notificationCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: category, actions: [
            UNNotificationAction(identifier: hereAction, title: L10n.Checkins.imHere, options: [.authenticationRequired]),
            UNNotificationAction(identifier: notNowAction, title: L10n.Checkins.notNow, options: []),
        ], intentIdentifiers: [], options: [])
    }

    /// A tap or button on a check-in notification.
    @MainActor
    static func respond(space id: String, action: String, model: AppModel?) async {
        guard let model else { return }
        switch action {
        case notNowAction:
            model.dismissCheckin(id)
        case hereAction:
            guard let space = model.space(id) else { return }
            let settings = model.checkins.settings
            await model.checkIn(space: space, audience: settings.asked ? settings.audience : Checkins.firstAskAudience,
                                notify: settings.asked && settings.notify)
        case UNNotificationDismissActionIdentifier:
            break
        default:
            // The tap: People with the check-in sheet.
            if let space = model.space(id) { model.openCheckin(.space(space)) }
        }
    }
}
