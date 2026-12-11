// Notification Service Extension (iOS, iPadOS and macOS; docs/specs/push-notifications.md "Content
// notifications"). Message, like, comment, missed-call and Mac call alerts arrive with
// `mutable-content` and a preview sealed to this device; the extension opens it with this device's
// notification key (Keychain access group shared with the app, NotificationKeychain.swift) and
// sets the title, body and thread ("Anna" / "See you at 7?", "Climbing crew" / "Anna: …",
// "Anna and 3 others liked your post"). Anything that fails keeps the server's generic text
// ("New message"); a notification is never dropped. No network, no Rust core: the extension only
// opens the preview (SocialHubKit NotificationSeal / NotificationTexts).
//
// Web counterpart: frontend/static/reminder-sw.js (the service worker opens the same previews)
import UserNotifications
import SocialHubKit

final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var fallback: UNNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        fallback = request.content
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        // The app's UI language (it stores it in the shared keychain; docs/i18n.md).
        if let language = NotificationKeychain.loadLanguage() { L10n.override(language) }
        let payload = NotificationPayload(userInfo: request.content.userInfo)
        if let text = NotificationKeychain.text(for: payload) {
            content.title = text.title
            content.body = text.body
        }
        if let thread = NotificationTexts.thread(payload) { content.threadIdentifier = thread }
        // The Mac's incoming call: Answer and Decline on the notification (AlertPushes).
        if payload.kind == NotificationKind.call.rawValue { content.categoryIdentifier = NotificationPayload.callCategory }
        handler = nil
        contentHandler(content)
    }

    /// Out of time: the server's text as it came.
    override func serviceExtensionTimeWillExpire() {
        if let handler, let fallback { handler(fallback) }
        handler = nil
    }
}
