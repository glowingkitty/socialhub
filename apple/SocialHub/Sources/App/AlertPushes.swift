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
// Content notifications (docs/specs/push-notifications.md "Content notifications"): after sign-in
// the app also registers this device's notification public key (NotificationKeychain; op
// `notification_key_register`), so other devices can seal previews to it. The Notification
// Service Extension opens them (SocialHubNotifications/NotificationService.swift). Taps: `message`
// and `missed_call` open the chat, `like` and `comment` open the post, `call` (Mac, no CallKit)
// opens the chat and rings in the app. While the app is open: nothing for the chat on screen;
// other messages come as the in-app message banner (the poll), likes, comments and missed calls
// as a toast with "Open".
//
// The web uses a service-worker web push instead (an allowed difference: APNs on Apple).
//
// Web counterparts: frontend/static/reminder-sw.js (request, group join, test and content pushes
// and their clicks), frontend/src/lib/social.ts (onWorkerMessage → People), frontend/src/lib/push-test.ts,
// frontend/src/lib/chat-reminders.ts (socialhub-group-join)
import SwiftUI
import UserNotifications
import SocialHubKit
#if canImport(UIKit)
import Intents
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
@Observable
final class AlertPushes: NSObject {
    static let shared = AlertPushes()

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var scheduledWakePending = false
    @ObservationIgnored private var notificationFixtureReady = false
    /// The device token as hex, once the OS gave it.
    private(set) var token: String?
    /// Why the OS gave no token, or why the server didn't take it (shown with the test result).
    private(set) var registrationError: String?
    private(set) var uploadError: String?
    /// Settings → "Send test notification".
    private(set) var test: PushTestView = .idle
    /// A tap on a push that arrived before the model was attached.
    @ObservationIgnored private var pendingTap: (payload: NotificationPayload, action: String)?
    /// The same for a tapped moderation notice.
    @ObservationIgnored private var pendingModeration: (link: String, notice: String?)?
    /// UI tests never trigger the system permission alert.
    @ObservationIgnored private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")
    /// Follows the UI language (docs/i18n.md): the call actions' titles and the language the
    /// Notification Service Extension words its texts in.
    @ObservationIgnored private var languageObserver: NSObjectProtocol?

    /// At launch: become the notification delegate and ask the OS for a device token (no prompt;
    /// showing alerts needs the permission asked after sign-in or from settings).
    func start(_ model: AppModel) {
        if !enabled, !notificationFixtureReady, ProcessInfo.processInfo.arguments.contains("-SHNotificationTapFixture") {
            notificationFixtureReady = true
            model.installNotificationTapFixture()
            if ProcessInfo.processInfo.arguments.contains("-SHColdNotificationTap") { route(Self.fixturePayload) }
        }
        self.model = model
        if scheduledWakePending { Task { _ = try? await resumeSchedules() } }
        UNUserNotificationCenter.current().delegate = self
        applyLanguage()
        if languageObserver == nil {
            languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { _ in
                Task { @MainActor in AlertPushes.shared.applyLanguage() }
            }
        }
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
        if let tap = pendingTap {
            pendingTap = nil
            route(tap.payload, action: tap.action)
        }
        if let pending = pendingModeration {
            pendingModeration = nil
            openModeration(pending.link, notice: pending.notice)
        }
    }

    fileprivate func openModeration(_ link: String, notice: String?) {
        guard let model else { pendingModeration = (link, notice); return }
        model.dismissPresentations()
        model.openModerationLink(link, notice: notice)
    }

    static let fixturePayload = NotificationPayload(kind: "message", chat: "10000000-0000-4000-8000-000000000001",
                                                      group: true, messageId: "10000000-0000-4000-8000-000000000002")

    func tapNotificationFixture() {
        // Like a real tap, it only arrives while this object is the notification delegate.
        guard !enabled, notificationFixtureReady, UNUserNotificationCenter.current().delegate === self else { return }
        route(Self.fixturePayload)
    }

    func resumeSchedules() async throws -> Int {
        guard let live = model?.guest.live else {
            scheduledWakePending = true
            return 0
        }
        scheduledWakePending = false
        await live.start()
        return try await live.refreshScheduledMessages()
    }

    /// Someone redeemed this account's QR code (`connections_sync`, a background push with no
    /// ids; privacy stage a, PA-4): sync now, so the new contact gets this device's peer card,
    /// and with it the profile key, without waiting for the next poll.
    func syncConnections() async -> Bool {
        guard let live = model?.guest.live else { return false }
        await live.start()
        await live.syncAfterScan()
        return true
    }

    /// The UI language for the extension (shared keychain) and the call actions in it.
    private func applyLanguage() {
        NotificationKeychain.saveLanguage(L10n.language)
        // The Mac's incoming-call alert: Answer and Decline (set by the Notification Service Extension).
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: NotificationPayload.callCategory, actions: [
                UNNotificationAction(identifier: NotificationPayload.answerAction, title: L10n.Notifications.callAnswer, options: [.foreground]),
                UNNotificationAction(identifier: NotificationPayload.declineAction, title: L10n.Notifications.callDecline, options: [.destructive]),
            ], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: ShareDeliveryRunner.retryCategory, actions: [
                UNNotificationAction(identifier: ShareDeliveryRunner.retryCategory, title: L10n.Common.retry, options: [.foreground]),
            ], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: MessageNotificationActions.category, actions: [
                UNTextInputNotificationAction(identifier: MessageNotificationActions.reply, title: L10n.Chats.actionReply,
                                              options: [.authenticationRequired], textInputButtonTitle: L10n.Common.send,
                                              textInputPlaceholder: ""),
                UNNotificationAction(identifier: MessageNotificationActions.thumbsUp, title: "👍", options: [.authenticationRequired]), // i18n-ignore: thumbs-up emoji
            ], intentIdentifiers: [], options: []),
            CatchUp.category,
            BirthdayScheduler.notificationCategory,
            PhotoQuestions.category,
            // "At xHain?" while the app was in the background (docs/specs/check-ins.md).
            CheckinNotices.notificationCategory,
        ])
    }

    /// After permission was granted in context: register for remote notifications again (a new
    /// token arrives through `didRegister`) and upload token and key.
    func registerAgain() {
        guard enabled else { return }
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
        Task { await sync() }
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
    /// Registers this device's token and notification key with the account. Never asks for
    /// permission: that happens in context (NotificationAskFlow, docs/specs/notification-permission.md).
    func sync() async {
        guard let live = model?.guest.live, live.isSignedIn else { return }
        await registerNotificationKey(live)
        guard let token else { return }
        do {
            try await live.registerAlertToken(token, platform: Self.platform, environment: Self.environment)
            uploadError = nil
        } catch {
            uploadError = String(describing: error)
            print("push: token upload failed: \(error)")
        }
    }

    /// This device's notification public key, so other devices seal message, like, comment and
    /// call previews to it (made the first time; registering again replaces it on the server).
    private func registerNotificationKey(_ live: LiveSession) async {
        guard enabled else { return }
        #if os(iOS)
        let needsThumbnails = NotificationKeychain.load() == nil
        #endif
        guard let key = NotificationKeychain.publicKey() else { return }
        #if os(iOS)
        if needsThumbnails {
            for (sender, path) in live.notificationProfileImages {
                model?.notificationAvatars.update(sender: sender, path: path, store: live.profileImageStore)
            }
        }
        #endif
        do {
            try await live.registerNotificationKey(key)
        } catch {
            print("push: notification key upload failed: \(error)")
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
                    test = .failed(L10n.Notifications.testOffDevice)
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = L10n.Notifications.testTitle
                content.body = L10n.Notifications.testBodyDevice
                content.userInfo = ["kind": "test"]
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "socialhub-test", content: content, trigger: nil))
                test = .done(lines: [PushTestLine(label: Self.here, status: L10n.Notifications.testShownLocal, ok: true)], note: nil)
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
                if blocked { notes.append(L10n.Notifications.testBlockedDevice) }
                if token == nil {
                    notes.append(registrationError.map { L10n.Notifications.testNotRegisteredReason(reason: $0) } ?? L10n.Notifications.testNotRegistered)
                } else if let uploadError {
                    notes.append(L10n.Notifications.testUploadFailed(reason: uploadError))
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
        UIDevice.current.userInterfaceIdiom == .pad ? L10n.Notifications.thisIpad : L10n.Notifications.thisIphone
        #else
        L10n.Notifications.thisMac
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

    fileprivate func route(_ payload: NotificationPayload, action: String = UNNotificationDefaultActionIdentifier) {
        guard let model else { pendingTap = (payload, action); return }
        if payload.kind == ShareDeliveryRunner.retryKind, let raw = payload.messageId, let id = UUID(uuidString: raw) {
            model.takePendingShares(retry: id)
            return
        }
        // The tapped page must be on top: no sheet or dialog stays over it.
        model.dismissPresentations()
        if payload.kind == "profile_photo_confirmation", let person = payload.person, UUID(uuidString: person) != nil {
            if model.section != .people { model.select(.people) }
            let profile = Route.person(LiveMirror.personPrefix + person)
            if model.topRoute != profile { model.push(profile) }
            return
        }
        switch NotificationKind(rawValue: payload.kind) {
        // Connection requests and message requests: both open People, where their cards are.
        case .connectionRequest, .messageRequest:
            model.openRequests(reduced: false)
        // Someone connected with your QR code (PA-30): People, with who it was and "Remove and block".
        case .qrConnected:
            if model.section != .people { model.select(.people) }
            if let live = model.guest.live { Task { await live.scanned() } }
        case .message:
            guard action == UNNotificationDefaultActionIdentifier,
                  let destination = NotificationChatDestination(payload: payload) else { return }
            var preview: NotificationPreview?
            #if os(iOS)
            if let directory = NotificationPreviewCache.sharedDirectory, let key = NotificationKeychain.load() {
                preview = NotificationPreviewCache(directory: directory, notificationKey: key).read(destination)
            }
            #endif
            model.openNotificationChat(destination, preview: preview)
        // Group join requests and missed calls open the relevant chat on the Chats tab.
        case .groupJoinRequest, .missedCall:
            if let chat = payload.chat {
                if let destination = NotificationChatDestination(chat: chat) {
                    model.openNotificationChat(destination, preview: nil)
                } else {
                    if model.section != .chats { model.select(.chats) }
                    model.show(.chat(chat))
                }
            }
        // A like or a comment on your post: open the post.
        case .like, .comment:
            if let post = payload.post { openPost(post) }
        // The Mac's incoming call alert (no CallKit there): open the chat and ring in the app;
        // Answer and Decline act on the call once the engine has it.
        case .call:
            if action == NotificationPayload.declineAction {
                ringInApp { engine in if engine.current?.id == payload.call, engine.current?.phase == .incoming { await engine.decline() } }
                return
            }
            if let chat = payload.chat { model.openChat(chat) }
            if action == NotificationPayload.answerAction {
                ringInApp { engine in
                    if engine.current?.id == payload.call, engine.current?.phase == .incoming { await engine.accept(video: payload.video) }
                }
            } else {
                ringInApp()
            }
        default:
            // A security alert (new sign-in, password/passkey/recovery key change; docs/specs/
            // account-security.md): Settings → Security. Not a content kind, so not in NotificationKind.
            if payload.kind == "security" { model.openSecuritySettings() }
        }
    }

    /// The post page (like a shared post link; AppModel.openPostURL).
    private func openPost(_ id: String) {
        guard let model else { return }
        if model.section != .posts { model.select(.posts) }
        if model.topRoute != .post(id) { model.push(.post(id)) }
    }

    /// The call engine looks for ringing calls now instead of at its next poll, then `then`.
    private func ringInApp(then: (@MainActor (CallEngine) async -> Void)? = nil) {
        guard let engine = model?.calls as? CallEngine else { return }
        Task {
            await engine.poll()
            await then?(engine)
        }
    }
}

extension AlertPushes: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        let kind = info["kind"] as? String
        // The test push always shows, so "Send test notification" can be checked in the app.
        if kind == "test" || kind == "profile_photo_confirmation" || kind == MessageNotificationActions.deliveryNotice
            || notification.request.content.categoryIdentifier == PhotoQuestions.categoryId
            || info[CheckinNotices.spaceKey] != nil {
            completionHandler([.banner, .list, .sound])
            return
        }
        // Someone connected with your QR code while the app is open: the in-app notice shows who
        // (their sealed introduction) with "Remove and block", instead of the contentless banner.
        if kind == NotificationKind.qrConnected.rawValue {
            Task { @MainActor in
                if let live = AlertPushes.shared.model?.guest.live { await live.scanned() }
            }
            completionHandler([])
            return
        }
        // A join request while the app is open: the in-app banner names the group.
        if kind == "group_join_request" {
            let chat = info["chat"] as? String
            Task { @MainActor in AlertPushes.shared.joinRequestWhileOpen(chat: chat) }
        }
        // Content notifications while the app is open: the app's own banner or toast instead
        // (nothing for the chat on screen).
        let payload = NotificationPayload(userInfo: info)
        // The extension's text: the sentence is the title ("Missed video call from Anna",
        // "Anna liked your post", "New comment on your post"), as on the web; else the body.
        let content = notification.request.content
        let text = content.title.isEmpty ? content.body : content.title
        if let shown = NotificationKind(rawValue: payload.kind), [.message, .like, .comment, .missedCall, .call].contains(shown) {
            Task { @MainActor in AlertPushes.shared.contentWhileOpen(payload, text: text) }
        }
        completionHandler([])
    }

    // The completion-handler variant, not `async`: iOS must get the handler back on the main
    // thread, or a background launch from a quick action (👍, Reply) aborts in UIKit's snapshot
    // update. NotificationResponseCompletion does the work on the main actor, then calls it there.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let payload = NotificationPayload(userInfo: response.notification.request.content.userInfo)
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let link = info[ModerationNotifications.linkKey] as? String
        let notice = info[ModerationNotifications.noticeKey] as? String
        let text = (response as? UNTextInputNotificationResponse)?.userText
        let event = info[EventReminders.eventKey] as? String
        // Catch-up nudges (docs/specs/catch-up-nudges.md): the tap is "Message", plus two buttons.
        let nudge = info["catchup"] != nil ? (key: info["key"] as? String, chat: info["chat"] as? String, contact: info["contact"] as? String) : nil
        // Routine photo questions: the tap opens the sheet; Yes / No / Not sure answer at once.
        let question = (info[PhotoQuestions.personKey] as? String).flatMap { person in
            (info[PhotoQuestions.checkKey] as? String).map { (person: person, check: $0) }
        }
        // Birthday reminders (docs/specs/birthdays.md): the tap is "Message".
        let birthday = info["birthday"] != nil ? (person: info["person"] as? String, contact: info["contact"] as? String) : nil
        // Check-ins: a friend's space check-in, or "At xHain?" (I'm here / Not now).
        let checkinSpace = info[CheckinNotices.spaceKey] as? String
        NotificationResponseCompletion.run({
            if let question {
                PhotoQuestionScheduler.shared.handle(action: action, person: question.person, check: question.check,
                                                     model: AlertPushes.shared.model)
                return
            }
            if let checkinSpace {
                let model = AlertPushes.shared.model
                if action == UNNotificationDefaultActionIdentifier { model?.select(.people) }
                Task { await CheckinNotices.respond(space: checkinSpace, action: action, model: model) }
                return
            }
            if let birthday {
                if action != UNNotificationDismissActionIdentifier {
                    BirthdayScheduler.shared.open(person: birthday.person, contact: birthday.contact, model: AlertPushes.shared.model)
                }
                return
            }
            if let nudge {
                if let key = nudge.key, action != UNNotificationDismissActionIdentifier {
                    CatchUpScheduler.shared.handle(action: action, key: key, chat: nudge.chat, contact: nudge.contact)
                }
                return
            }
            if let event {
                EventReminders.shared.open(event)
                return
            }
            if let link {
                AlertPushes.shared.openModeration(link, notice: notice)
                return
            }
            switch action {
            case MessageNotificationActions.reply, MessageNotificationActions.thumbsUp:
                if let item = NotificationQuickAction(payload: payload, action: action, input: text) {
                    NotificationActionDelivery.shared.accept(item)
                }
            default:
                if payload.kind != MessageNotificationActions.deliveryNotice {
                    AlertPushes.shared.route(payload, action: action)
                }
            }
        }, completion: completionHandler)
    }
}

extension AlertPushes {
    /// A message, like, comment or call push while the app is open. Messages: the poll raises the
    /// in-app message banner (it skips the open chat and muted chats). Likes, comments and missed
    /// calls: a toast with the opened text (the extension already set it) and "Open". Mac calls:
    /// the call engine rings in the app.
    fileprivate func contentWhileOpen(_ payload: NotificationPayload, text: String) {
        guard let model else { return }
        let onScreen = payload.chat != nil && model.guest.live?.openChatId == payload.chat
        switch NotificationKind(rawValue: payload.kind) {
        case .message:
            if let live = model.guest.live { Task { await live.poll() } }
        case .call:
            ringInApp()
        case .missedCall:
            guard !onScreen else { return }
            let shown = text.isEmpty ? (NotificationTexts.generic(payload)?.title ?? L10n.Notifications.callMissed) : text
            if let chat = payload.chat {
                model.notify(shown, action: ToastAction(title: L10n.Notifications.open) { model.openChat(chat) })
            } else {
                model.notify(shown)
            }
        case .like, .comment:
            guard let post = payload.post, model.topRoute != .post(post) else { return }
            let shown = text.isEmpty ? (NotificationTexts.generic(payload)?.title ?? "") : text
            guard !shown.isEmpty else { return }
            model.notify(shown, action: ToastAction(title: L10n.Notifications.open) { [weak self] in self?.openPost(post) })
        default:
            break
        }
    }

    /// The web's `socialhub-group-join` message: refresh the chats and say so in the app.
    fileprivate func joinRequestWhileOpen(chat: String?) {
        guard let model else { return }
        if let live = model.guest.live { Task { await live.poll() } }
        let title = chat.flatMap { id in model.state.conversations.first { $0.id == id }?.title }
        let text = title.map { L10n.Notifications.groupJoinToast(name: $0) } ?? L10n.Notifications.groupJoinToastUnnamed
        if let chat {
            model.notify(text, action: ToastAction(title: L10n.Notifications.open) { model.openChat(chat) })
        } else {
            model.notify(text)
        }
    }
}

#if canImport(UIKit)
/// UIKit's completion is invoked on the main actor after the app has handled the events.
@MainActor
private final class ShareUploadCompletion {
    private let completion: () -> Void
    init(_ completion: @escaping () -> Void) { self.completion = completion }
    func finish() { completion() }
}

/// Receives APNs tokens and background transfer callbacks omitted by the SwiftUI scene.
final class SocialHubAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Become the delegate before a launch-by-tap response is delivered.
        UNUserNotificationCenter.current().delegate = AlertPushes.shared
        // Media sync's background app refresh: registered before launching finishes.
        MediaSyncBackground.shared.register()
        // A model download goes on where it was (nothing to do unless one was asked for).
        _ = SummaryModelStore.shared
        return true
    }

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INStartCallIntent ? SocialHubStartCallHandler() : nil
    }

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        if userInfo["kind"] as? String == "photo_questions" {
            await MainActor.run { PhotoQuestionScheduler.shared.wake() }
            return .newData
        }
        if userInfo["kind"] as? String == "connections_sync" {
            return await AlertPushes.shared.syncConnections() ? .newData : .noData
        }
        // A space check-in from someone you met: shown only if that space is saved here.
        if userInfo["kind"] as? String == CheckinNotices.kind {
            return await CheckinNotices.handle(userInfo) ? .newData : .noData
        }
        guard userInfo["kind"] as? String == "scheduled_messages" else { return .noData }
        do { return try await AlertPushes.shared.resumeSchedules() > 0 ? .newData : .noData }
        catch { return .failed }
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        if identifier == ModelBackgroundDownload.identifier {
            let completion = ShareUploadCompletion(completionHandler)
            ModelBackgroundDownload.shared.setCompletion { completion.finish() }
            _ = SummaryModelStore.shared
            return
        }
        let runner = ShareDeliveryRunner.shared
        let completion = ShareUploadCompletion(completionHandler)
        guard let session = ShareBackgroundTransfer.reconnect(identifier, completion: {
            Task { @MainActor in
                await MediaSyncBackground.shared.model?.deliverPendingShares()
                runner.sessions.removeValue(forKey: identifier)?.finishTasksAndInvalidate()
                completion.finish()
            }
        }) else {
            completion.finish()
            return
        }
        runner.sessions[identifier] = session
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
        _ = SummaryModelStore.shared
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        if userInfo["kind"] as? String == "photo_questions" {
            Task { @MainActor in PhotoQuestionScheduler.shared.wake() }
            return
        }
        if userInfo["kind"] as? String == "connections_sync" {
            Task { @MainActor in _ = await AlertPushes.shared.syncConnections() }
            return
        }
        if userInfo["kind"] as? String == CheckinNotices.kind {
            Task { _ = await CheckinNotices.handle(userInfo) }
            return
        }
        guard userInfo["kind"] as? String == "scheduled_messages" else { return }
        Task { _ = try? await AlertPushes.shared.resumeSchedules() }
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AlertPushes.shared.didRegister(deviceToken)
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AlertPushes.shared.didFailToRegister(error)
    }
}
#endif
