// Visible pushes (docs/specs/push-notifications.md, docs/specs/invite-links.md): the app
// registers for remote notifications at every launch and, for a signed-in account, sends the
// APNs device token to the core (`alert_token`, platform ios|macos, environment sandbox for
// debug builds and production for TestFlight/App Store). The server pushes fixed texts that
// name no one: connection requests (`kind: connection_request`), join requests to groups you
// admin (`group_join_request` + `chat`) and Settings → "Send test notification" (`test`). Message requests (docs/specs/message-requests.md)
// arrive quietly, with no push (owner, 6 Dec 2026).
// Notification permission is asked once after sign-in (and from settings), so these alerts can
// show at all; before 6 Dec 2026 it was asked only when a chat reminder was set.
// A failed registration or token upload is kept and shown in settings instead of dropped.
// Taps: requests open People, a join request opens that group (its requests are on top).
// Notifications while the app is open stay silent (the in-app banner shows instead), except the
// test push, which always shows.
//
// The web uses a service-worker web push instead (an allowed difference: APNs on Apple).
//
// Web counterparts: frontend/static/reminder-sw.js (request, group join and test pushes and their
// clicks), frontend/src/lib/social.ts (onWorkerMessage → People), frontend/src/lib/push-test.ts,
// frontend/src/lib/chat-reminders.ts (socialhub-group-join)
import SwiftUI
import UserNotifications
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
@Observable
final class AlertPushes: NSObject {
    static let shared = AlertPushes()

    @ObservationIgnored private weak var model: AppModel?
    /// The device token as hex, once the OS gave it.
    private(set) var token: String?
    /// Why the OS gave no token, or why the server didn't take it (shown with the test result).
    private(set) var registrationError: String?
    private(set) var uploadError: String?
    /// Settings → "Send test notification".
    private(set) var test: PushTestView = .idle
    /// A tap on a push that arrived before the model was attached.
    @ObservationIgnored private var pendingTap: (kind: String, chat: String?)?
    /// UI tests never trigger the system permission alert.
    @ObservationIgnored private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")

    /// At launch: become the notification delegate and ask the OS for a device token (no prompt;
    /// showing alerts needs the permission asked after sign-in or from settings).
    func start(_ model: AppModel) {
        self.model = model
        UNUserNotificationCenter.current().delegate = self
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
        if let tap = pendingTap {
            pendingTap = nil
            route(kind: tap.kind, chat: tap.chat)
        }
    }

    func didRegister(_ deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
        registrationError = nil
        Task { await sync() }
    }

    func didFailToRegister(_ error: Error) {
        registrationError = error.localizedDescription
        print("push: registration failed: \(error)")
    }

    /// Sends the token for the signed-in account (again after each sign-in) and asks for the
    /// notification permission once, so request and join-request alerts can show.
    func sync() async {
        guard let live = model?.guest.live, live.isSignedIn else { return }
        if enabled { ChatReminders.shared.askPermission() }
        guard let token else { return }
        do {
            try await live.registerAlertToken(token, platform: Self.platform, environment: Self.environment)
            uploadError = nil
        } catch {
            uploadError = String(describing: error)
            print("push: token upload failed: \(error)")
        }
    }

    /// Settings → "Send test notification". Accounts: the server pushes every device of the
    /// account and answers each one's result. Guests and the demo: this device shows a local
    /// notification (like the web's local one).
    func sendTest() {
        test = .sending
        Task {
            await ChatReminders.shared.refreshPermission()
            if ChatReminders.shared.permission == .notDetermined && enabled {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                await ChatReminders.shared.refreshPermission()
            }
            let blocked = ChatReminders.shared.permission == .denied
            guard let live = model?.guest.live, live.isSignedIn else {
                if blocked {
                    test = .failed("Notifications are off for SocialHub on this device. Turn them on in the system settings.")
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = "Test notification"
                content.body = "Notifications work on this device."
                content.userInfo = ["kind": "test"]
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "socialhub-test", content: content, trigger: nil))
                test = .done(lines: [PushTestLine(label: Self.here, status: "Shown here (without an account nothing is sent from the server).", ok: true)], note: nil)
                return
            }
            if token == nil {
                #if canImport(UIKit)
                UIApplication.shared.registerForRemoteNotifications()
                #elseif canImport(AppKit)
                NSApplication.shared.registerForRemoteNotifications()
                #endif
            } else {
                await sync()
            }
            do {
                let result = try await live.sendTestPush(apnsToken: token)
                let view = PushTest.describe(result, here: Self.here)
                var notes = [view.note].compactMap { $0 }
                if blocked { notes.append("Notifications are off for SocialHub on this device, so it gets none.") }
                if token == nil {
                    notes.append("This device isn’t registered for notifications\(registrationError.map { ": \($0)" } ?? " yet").")
                } else if let uploadError {
                    notes.append("This device couldn’t register with the server: \(uploadError).")
                }
                test = .done(lines: view.lines, note: notes.isEmpty ? nil : notes.joined(separator: " "))
            } catch {
                test = .failed(PushTest.errorMessage(error))
            }
        }
    }

    /// "This iPhone", "This iPad" or "This Mac".
    static var here: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone"
        #else
        "This Mac"
        #endif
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

    fileprivate func route(kind: String, chat: String?) {
        guard let model else { pendingTap = (kind, chat); return }
        switch kind {
        // Connection requests and message requests: both open People, where their cards are.
        case "connection_request":
            model.openRequests(reduced: false)
        // A join request to a group you admin: open the group; its requests are on top.
        case "group_join_request":
            if let chat { model.openChat(chat) }
        default:
            break
        }
    }
}

extension AlertPushes: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        let kind = info["kind"] as? String
        // The test push always shows, so "Send test notification" can be checked in the app.
        if kind == "test" {
            completionHandler([.banner, .list, .sound])
            return
        }
        // A join request while the app is open: the in-app banner names the group.
        if kind == "group_join_request" {
            let chat = info["chat"] as? String
            Task { @MainActor in AlertPushes.shared.joinRequestWhileOpen(chat: chat) }
        }
        completionHandler([])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let kind = info["kind"] as? String ?? ""
        let chat = info["chat"] as? String
        Task { @MainActor in AlertPushes.shared.route(kind: kind, chat: chat) }
        completionHandler()
    }
}

extension AlertPushes {
    /// The web's `socialhub-group-join` message: refresh the chats and say so in the app.
    fileprivate func joinRequestWhileOpen(chat: String?) {
        guard let model else { return }
        if let live = model.guest.live { Task { await live.poll() } }
        let title = chat.flatMap { id in model.state.conversations.first { $0.id == id }?.title }
        let text = title.map { "Someone asked to join \($0)" } ?? "Someone asked to join your group"
        if let chat {
            model.notify(text, action: ToastAction(title: "Open") { model.openChat(chat) })
        } else {
            model.notify(text)
        }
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

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AlertPushes.shared.didFailToRegister(error)
    }
}
#elseif canImport(AppKit)
final class SocialHubAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = AlertPushes.shared
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AlertPushes.shared.didRegister(deviceToken)
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AlertPushes.shared.didFailToRegister(error)
    }
}
#endif
