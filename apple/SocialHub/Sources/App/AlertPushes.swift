// Visible pushes for connection requests (docs/specs/invite-links.md): the app registers for
// remote notifications at launch and, for a signed-in account, sends the APNs device token to the
// core (`alert_token`, platform ios|macos). The server then pushes "You have a new connection
// request" (`{"aps":{"alert":{"body":…}},"kind":"connection_request"}`; it names no one) and
// stops emailing requests. Message requests (docs/specs/message-requests.md) arrive the same way
// with `"kind":"message_request"` and the server's nameless alert ("New message request").
// Tapping the notification opens People, where the request cards are.
// Notifications while the app is open stay silent: the in-app banner shows instead (as before,
// the app had no notification delegate, so local reminders behave the same).
//
// The web uses a service-worker web push instead (an allowed difference: APNs on Apple).
//
// Web counterparts: frontend/static/reminder-sw.js (request and message request push and its click),
// frontend/src/lib/social.ts (onWorkerMessage → People)
import SwiftUI
import UserNotifications
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
final class AlertPushes: NSObject {
    static let shared = AlertPushes()

    private weak var model: AppModel?
    /// The device token as hex, once the OS gave it.
    private(set) var token: String?
    /// A tap on a request push that arrived before the model was attached.
    private var openPeoplePending = false

    /// At launch: become the notification delegate and ask the OS for a device token (no prompt;
    /// showing alerts still needs the notification permission the app asks for elsewhere).
    func start(_ model: AppModel) {
        self.model = model
        UNUserNotificationCenter.current().delegate = self
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
        if openPeoplePending {
            openPeoplePending = false
            model.openRequests(reduced: false)
        }
    }

    func didRegister(_ deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await sync() }
    }

    /// Sends the token for the signed-in account (again after each sign-in).
    func sync() async {
        guard let token, let live = model?.guest.live, live.isSignedIn else { return }
        try? await live.registerAlertToken(token, platform: Self.platform, environment: Self.environment)
    }

    static var platform: String {
        #if os(iOS)
        "ios"
        #else
        "macos"
        #endif
    }

    /// TestFlight and App Store builds use the production APNs environment.
    static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    fileprivate func openPeople() {
        guard let model else { openPeoplePending = true; return }
        model.openRequests(reduced: false)
    }
}

extension AlertPushes: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let kind = response.notification.request.content.userInfo["kind"] as? String
        // Connection requests and message requests (docs/specs/message-requests.md; the server's
        // APNs `kind` is `message_request`): both open People, where their cards are first.
        if kind == "connection_request" || kind == "message_request" {
            Task { @MainActor in AlertPushes.shared.openPeople() }
        }
        completionHandler()
    }
}

#if canImport(UIKit)
/// Receives the APNs device token (SwiftUI has no scene-level callback for it).
final class SocialHubAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Become the delegate before a launch-by-tap response is delivered.
        UNUserNotificationCenter.current().delegate = AlertPushes.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AlertPushes.shared.didRegister(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}
#elseif canImport(AppKit)
final class SocialHubAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = AlertPushes.shared
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AlertPushes.shared.didRegister(deviceToken)
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}
#endif
