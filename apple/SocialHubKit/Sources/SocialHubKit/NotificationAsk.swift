// Asking for notification permission in context (docs/specs/notification-permission.md): the
// explanation card at the first moment notifications obviously matter (a message, a post, an
// event), at most one reminder card for each other moment kind, and the Chats banner. Never on
// launch or sign-in, never twice for one kind. The state is per device (UserDefaults key
// `socialhub.notificationAsk.v1`, not synced); the decision is shared with the web and tested
// with frontend/tests/unit/notification-ask.vectors.json.
//
// Web counterparts: frontend/src/lib/notification-ask.ts, frontend/tests/unit/notification-ask.spec.ts
import Foundation

public enum NotificationAsk {
    public static let storageKey = "socialhub.notificationAsk.v1"

    public enum Moment: String, Codable, Sendable, CaseIterable {
        case message, post, event
    }

    /// `default`: not asked yet (Apple `notDetermined`); provisional/ephemeral count as granted.
    public enum Permission: String, Codable, Sendable {
        case granted, `default`, denied
    }

    public enum Card: String, Codable, Sendable { case explain, remind }

    /// What the primary button does: the system prompt, or the system's notification settings.
    public enum Primary: String, Codable, Sendable { case prompt, settings }

    public struct State: Codable, Equatable, Sendable {
        public var asked: Bool
        public var reminded: [Moment]
        public var bannerClosed: Bool

        public init(asked: Bool = false, reminded: [Moment] = [], bannerClosed: Bool = false) {
            self.asked = asked
            self.reminded = reminded
            self.bannerClosed = bannerClosed
        }

        /// Unknown moment kinds (a newer version) are dropped instead of losing the whole state.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            asked = (try? c.decode(Bool.self, forKey: .asked)) ?? false
            let names = (try? c.decode([String].self, forKey: .reminded)) ?? []
            reminded = names.compactMap(Moment.init(rawValue:))
            bannerClosed = (try? c.decode(Bool.self, forKey: .bannerClosed)) ?? false
        }
    }

    public struct Decision: Equatable, Sendable {
        public var card: Card?
        public var primary: Primary?
        /// The state once the card was shown (answering does not change it further).
        public var state: State

        public init(card: Card?, primary: Primary?, state: State) {
            self.card = card
            self.primary = primary
            self.state = state
        }
    }

    public static func decide(moment: Moment, permission: Permission, state: State) -> Decision {
        if permission == .granted { return Decision(card: nil, primary: nil, state: state) }
        let primary: Primary = permission == .denied ? .settings : .prompt
        var next = state
        if !state.asked {
            next.asked = true
            next.reminded = sorted(next.reminded + [moment])
            return Decision(card: .explain, primary: primary, state: next)
        }
        if state.reminded.contains(moment) { return Decision(card: nil, primary: nil, state: state) }
        next.reminded = sorted(next.reminded + [moment])
        return Decision(card: .remind, primary: primary, state: next)
    }

    /// Unique and sorted by name, like the web (`["event", "message"]`).
    static func sorted(_ moments: [Moment]) -> [Moment] {
        Set(moments).sorted { $0.rawValue < $1.rawValue }
    }

    /// The Chats banner: after the explanation card, while not granted and not closed.
    public static func banner(permission: Permission, state: State) -> Bool {
        state.asked && permission != .granted && !state.bannerClosed
    }

    // MARK: Wording (same as the web)

    public static func title(_ moment: Moment, chatTitle: String? = nil) -> String {
        switch moment {
        case .message:
            let name = chatTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? "Get notified about replies" : "Get notified when \(name) replies"
        case .post: return "Get notified when someone comments"
        case .event: return "Get notified when someone joins"
        }
    }

    public static func body(_ moment: Moment, card: Card) -> String {
        if card == .remind { return "Notifications are off for SocialHub." }
        switch moment {
        case .message:
            return "SocialHub tells you about new messages and calls, even when the app is closed. Previews stay end-to-end encrypted."
        case .post: return "Hear about comments and likes on your posts, even when the app is closed."
        case .event: return "Hear when people join your event or reply, even when the app is closed."
        }
    }

    public static func primaryTitle(_ primary: Primary) -> String {
        primary == .settings ? "Turn on in Settings" : "Turn on notifications"
    }

    public static let notNow = "Not now"
    public static let bannerText = "Notifications are off. You won’t hear about new messages."
    public static let bannerAction = "Turn on"

    // MARK: Storage

    public static func load(_ defaults: UserDefaults = .standard) -> State {
        guard let data = defaults.data(forKey: storageKey) ?? defaults.string(forKey: storageKey)?.data(using: .utf8),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return state
    }

    public static func save(_ state: State, _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
