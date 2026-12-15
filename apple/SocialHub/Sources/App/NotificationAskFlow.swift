// Asking for notification permission in context (docs/specs/notification-permission.md): the
// explanation card at the first moment notifications obviously matter (a message, a post, an
// event), at most one reminder card for each other moment kind, and the "Notifications are off"
// banner on the chat list. Never at launch or sign-in (AlertPushes only registers the token and
// the notification key). The decision and the stored state are SocialHubKit `NotificationAsk`
// (shared vectors with the web); this file maps the system's authorization status, shows the
// card and runs its buttons.
//
// UI tests (`-SHUITest`) never see a card unless they pass `-SHNotificationAsk <permission>`
// (`default` or `denied`; the system is never asked), optionally with a starting state
// `-SHNotificationAskState <json>`; the state then lives in memory only.
//
// Allowed difference from the web: "Turn on in Settings" opens the system's notification
// settings for SocialHub (the web opens its own Settings → Notifications and reminders).
//
// Web counterparts: frontend/src/lib/notification-ask.ts, frontend/src/lib/components/NotificationAskCard.tsx
import SwiftUI
import UserNotifications
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The card on screen.
struct NotificationAskShown: Equatable {
    var moment: NotificationAsk.Moment
    var card: NotificationAsk.Card
    var primary: NotificationAsk.Primary
    var title: String
    var body: String
}

@MainActor
@Observable
final class NotificationAskFlow {
    static let shared = NotificationAskFlow()

    private(set) var state: NotificationAsk.State
    private(set) var permission: NotificationAsk.Permission = .default
    private(set) var shown: NotificationAskShown?
    private(set) var lastShownAt: Date?
    private static let lastShownKey = "socialhub.notificationAsk.lastShown"

    /// The chat list banner (spec "Chats banner").
    var bannerVisible: Bool { active && NotificationAsk.banner(permission: permission, state: state) }

    @ObservationIgnored private let testing: Bool
    /// UI tests: on only with `-SHNotificationAsk`, with a fixed permission.
    @ObservationIgnored private let active: Bool
    /// Chats that already counted as a message moment this launch (opening one again asks nothing).
    @ObservationIgnored private var seenChats: Set<String> = []

    private init() {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        testing = arguments.contains("-SHUITest")
        if testing {
            let preset = value("-SHNotificationAsk")
            active = preset != nil
            permission = preset.flatMap(NotificationAsk.Permission.init(rawValue:)) ?? .default
            state = value("-SHNotificationAskState")
                .flatMap { $0.data(using: .utf8) }
                .flatMap { try? JSONDecoder().decode(NotificationAsk.State.self, from: $0) } ?? NotificationAsk.State()
        } else {
            active = true
            state = NotificationAsk.load()
            lastShownAt = UserDefaults.standard.object(forKey: Self.lastShownKey) as? Date
        }
    }

    // MARK: Permission

    static func permission(_ status: UNAuthorizationStatus) -> NotificationAsk.Permission {
        switch status {
        case .notDetermined: .default
        case .denied: .denied
        // .authorized, .provisional, .ephemeral (and anything newer that delivers)
        default: .granted
        }
    }

    /// Reads the system's answer (also when coming back from the system settings).
    func refreshPermission() async {
        guard !testing else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permission = Self.permission(settings.authorizationStatus)
        if permission == .granted, shown != nil { shown = nil }
    }

    // MARK: Moments

    /// A chat was opened: a message from someone else in it is the `message` moment.
    func chatOpened(_ chat: Conversation, meId: String) {
        guard !seenChats.contains(chat.id) else { return }
        guard chat.messages.contains(where: { $0.authorId != meId && $0.system == nil && $0.call == nil }) else { return }
        seenChats.insert(chat.id)
        moment(.message, chatTitle: chat.title)
    }

    /// The first message sent in a chat.
    func messageSent(in chat: Conversation?) {
        if let chat { seenChats.insert(chat.id) }
        moment(.message, chatTitle: chat?.title)
    }

    /// A moment notifications obviously matter for: the card it gets, if any (decided once the
    /// system's current answer is known).
    func moment(_ moment: NotificationAsk.Moment, chatTitle: String? = nil) {
        guard active, shown == nil else { return }
        // Nothing left to ask (granted is checked with the system's fresh answer below).
        if state.asked && state.reminded.contains(moment) { return }
        Task {
            await refreshPermission()
            guard shown == nil else { return }
            let decision = NotificationAsk.decide(moment: moment, permission: permission, state: state)
            guard let card = decision.card, let primary = decision.primary else { return }
            update(decision.state)
            let now = Date()
            lastShownAt = now
            if !testing { UserDefaults.standard.set(now, forKey: Self.lastShownKey) }
            shown = NotificationAskShown(moment: moment, card: card, primary: primary,
                                         title: NotificationAsk.title(moment, chatTitle: chatTitle),
                                         body: NotificationAsk.body(moment, card: card))
        }
    }

    // MARK: Buttons

    /// The card's primary button.
    func turnOn() {
        guard let shown else { return }
        self.shown = nil
        run(shown.primary)
    }

    /// "Not now" (or the card closed another way).
    func notNow() {
        shown = nil
    }

    /// The banner's "Turn on": the reminder card's primary.
    func bannerTurnOn() {
        run(permission == .denied ? .settings : .prompt)
    }

    /// The banner's ×: hidden for good on this device.
    func closeBanner() {
        var next = state
        next.bannerClosed = true
        update(next)
    }

    private func run(_ primary: NotificationAsk.Primary) {
        switch primary {
        case .prompt: prompt()
        case .settings: openSystemSettings()
        }
    }

    /// The system prompt (shown by the system only once), then the usual token and key sync.
    private func prompt() {
        guard !testing else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshPermission()
            await ChatReminders.shared.refreshPermission()
            if permission == .granted { AlertPushes.shared.registerAgain() }
        }
    }

    private func openSystemSettings() {
        guard !testing else { return }
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        let id = Bundle.main.bundleIdentifier ?? "dev.socialhub.app"
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func update(_ next: NotificationAsk.State) {
        state = next
        if !testing { NotificationAsk.save(next) }
    }
}
