import Foundation

/// One record in the private, on-device Core Spotlight index (apple `SpotlightSearch.swift`).
/// Contacts are the people you are connected with: they carry a nickname (their private
/// name when it differs) and a thumbnail key, and they get Message and Call actions
/// (`ContactShortcuts`).
public struct SpotlightEntry: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case contact = "Contact"
        /// A contact you saved or imported (Signal, WhatsApp, Telegram, Instagram, SMS, …) who is
        /// not on SocialHub: it opens their saved profile, Message opens their messenger.
        case imported = "Imported"
        case profile = "Profile"
        case event = "Event"
        case community = "Community"
        case post = "Post"

        /// Contacts and profiles both open the person's profile.
        public var opensProfile: Bool { self == .contact || self == .profile }

        /// Both kinds of contact get a thumbnail and Message / Call / Open actions.
        public var isContact: Bool { self == .contact || self == .imported }
    }

    public let kind: Kind
    public let id: String
    public let title: String
    public let text: String
    /// Other names Spotlight matches (a nickname, the handle without "@"), never the title again.
    public let alternateNames: [String]
    /// Contacts: the private name when it differs from the shown name.
    public let nickname: String?
    /// What the thumbnail is drawn from (a profile image path); a change re-indexes the item.
    public let thumbnail: String?
    public var identifier: String { "\(kind.rawValue):\(id)" }

    public init?(kind: Kind, id: String, title: String, text: String = "",
                 alternateNames: [String] = [], thumbnail: String? = nil, nickname: String? = nil) {
        guard !id.isEmpty else { return nil }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        self.kind = kind
        self.id = id
        self.title = String(title.prefix(120))
        self.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(512))
        var seen: Set<String> = [ContactShortcuts.folded(self.title)]
        var names: [String] = []
        for raw in alternateNames {
            var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.hasPrefix("@") { name.removeFirst() }
            name = String(name.prefix(120))
            let key = ContactShortcuts.folded(name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            names.append(name)
            if names.count == 4 { break }
        }
        self.alternateNames = names
        let nickname = nickname.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }
        self.nickname = nickname.flatMap { names.contains($0) ? $0 : nil }
        self.thumbnail = thumbnail?.isEmpty == true ? nil : thumbnail
    }

    /// A connection as a contact: the private name, when it differs, is the nickname.
    public static func contact(id: String, name: String, privateName: String?, handle: String,
                               thumbnail: String?) -> SpotlightEntry? {
        SpotlightEntry(kind: .contact, id: id, title: name, text: handle,
                       alternateNames: [privateName ?? "", handle], thumbnail: thumbnail, nickname: privateName)
    }

    /// An imported or saved contact (`SavedContact.id`): `labels` are their messengers in order
    /// (shown under the name), `photoId` keys the thumbnail.
    public static func imported(id: String, name: String, photoId: String?, labels: [String]) -> SpotlightEntry? {
        SpotlightEntry(kind: .imported, id: id, title: name, text: labels.joined(separator: " · "),
                       thumbnail: photoId)
    }

    public static func route(for identifier: String) -> (kind: Kind, id: String)? {
        let parts = identifier.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty, let kind = Kind(rawValue: String(parts[0])) else { return nil }
        return (kind, String(parts[1]))
    }
}
