import Foundation

/// How to reach a saved or imported contact (not on SocialHub) from outside the app: Spotlight's
/// Message, Siri ("Message Alex") and the `socialhub://contact/<id>/message` link (apple
/// `AppModel+ContactActions.swift`). The targets are the same chats the profile's messenger icons
/// open, in the same left-to-right order, unless the contact has its own `order`
/// (messenger keys such as "signal", "whatsapp", "sms"; the editable order from the profile).
public enum ContactReach {
    public struct Target: Hashable, Sendable {
        public var key: String
        public var href: String
        public var label: String
    }

    static let messengers: Set<PrivateMessengers.Field> = [.signal, .whatsapp, .telegram, .instagram, .bluesky, .mastodon]
    static let schemes: Set<String> = ["https", "http", "sms", "tg"]

    /// Every messenger chat the contact can be opened in, first choice first.
    public static func targets(for contact: SavedContact, order: [String]? = nil) -> [Target] {
        let extra = ContactInvite.extraChats(for: contact)
        var list: [Target] = []
        func add(_ key: String, _ href: String?, _ label: String) {
            guard let href, let url = URL(string: href), schemes.contains(url.scheme?.lowercased() ?? ""),
                  !list.contains(where: { $0.key == key }) else { return }
            list.append(Target(key: key, href: href, label: label))
        }
        for entry in PrivateMessengers.entries(contact) where messengers.contains(entry.field) {
            add(entry.field.rawValue, entry.href ?? extra.first { $0.kind.rawValue == entry.field.rawValue }?.href,
                entry.field.label)
        }
        for target in extra { add(target.kind.rawValue, target.href, target.label) }
        guard let order, !order.isEmpty else { return list }
        func rank(_ target: Target) -> Int { order.firstIndex(of: target.key == "sms" ? "phone" : target.key) ?? order.count }
        return list.enumerated().sorted { a, b in
            let x = rank(a.element), y = rank(b.element)
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    /// The chat "Message" opens: the leftmost target.
    public static func messageTarget(for contact: SavedContact, order: [String]? = nil) -> Target? {
        targets(for: contact, order: order).first
    }
}
