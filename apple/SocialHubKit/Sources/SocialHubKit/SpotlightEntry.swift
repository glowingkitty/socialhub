import Foundation

/// One record in the private, on-device Core Spotlight index (apple `SpotlightSearch.swift`).
public struct SpotlightEntry: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case contact = "Contact"
        /// A contact you saved or imported (Signal, WhatsApp, Telegram, Instagram, SMS, …) who is
        /// not on SocialHub: it opens their preferred messenger when available.
        case imported = "Imported"
        case profile = "Profile"
        case event = "Event"
        case community = "Community"
        case post = "Post"

        /// A public profile result opens the person's profile.
        public var opensProfile: Bool { self == .profile }

        /// Both kinds of contact get a thumbnail and can open a conversation.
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
    public let phoneNumbers: [String]
    /// Whether this contact can start a SocialHub voice call.
    public var canCallInSocialHub: Bool { kind == .contact }
    public var identifier: String { "\(kind.rawValue):\(id)" }

    public init?(kind: Kind, id: String, title: String, text: String = "",
                 alternateNames: [String] = [], thumbnail: String? = nil, nickname: String? = nil, phoneNumbers: [String] = []) {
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
        self.phoneNumbers = kind == .imported ? phoneNumbers : []
        self.thumbnail = thumbnail?.isEmpty == true ? nil : thumbnail
    }

    public static func contact(id: String, name: String, privateName: String?, handle: String,
                               thumbnail: String?, meeting: MeetingPlace? = nil, city: String? = nil) -> SpotlightEntry? {
        SpotlightEntry(kind: .contact, id: id, title: name, text: description(meeting: meeting, city: city),
                       alternateNames: [privateName ?? "", handle], thumbnail: thumbnail, nickname: privateName)
    }

    public static func imported(_ contact: SavedContact) -> SpotlightEntry? {
        let numbers = PrivateMessengers.entries(contact).filter { $0.field == .phone }.compactMap { entry -> String? in
            let value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.allSatisfy({ $0.isASCII && ($0.isNumber || "+ ().-".contains($0)) }),
                  !value.dropFirst().contains("+") else { return nil }
            let digits = value.filter(\.isNumber)
            guard (3...15).contains(digits.count) else { return nil }
            return value.hasPrefix("+") ? "+" + digits : digits
        }
        let city = contact.homeCities?.first { !oneLine($0).isEmpty }
        return SpotlightEntry(kind: .imported, id: contact.id, title: ContactInvite.displayName(contact),
                              text: description(meeting: contact.notMet == true ? nil : contact.meetingPlace, city: city),
                              thumbnail: contact.photoId, phoneNumbers: Array(Set(numbers)).sorted())
    }

    private static func oneLine(_ value: String?) -> String {
        (value ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func description(meeting: MeetingPlace?, city: String?) -> String {
        let place = oneLine(meeting?.name)
        guard !place.isEmpty else {
            let meetingCity = oneLine(meeting?.city)
            return meetingCity.isEmpty ? oneLine(city) : meetingCity
        }
        if let when = MeetingDate.spotlightMonth(meeting?.date) {
            return L10n.Places.metAtWhen(place: place, when: when)
        }
        return L10n.Places.metAt(place: place)
    }

    public static func scopedIdentifier(_ identifier: String, account: String) -> String {
        Data(account.utf8).base64EncodedString() + ":" + identifier
    }

    public static func unscopedIdentifier(_ identifier: String, account: String) -> String? {
        let prefix = scopedIdentifier("", account: account)
        guard identifier.hasPrefix(prefix) else { return nil }
        return String(identifier.dropFirst(prefix.count))
    }

    public static func route(for identifier: String) -> (kind: Kind, id: String)? {
        let parts = identifier.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty, let kind = Kind(rawValue: String(parts[0])) else { return nil }
        return (kind, String(parts[1]))
    }
}

/// The applied or desired contents of the protected, active-account index.
public struct SpotlightSnapshot: Equatable, Sendable {
    public let account: String?
    public var entries: [String: SpotlightEntry]
    public var availablePhotos: Set<String>

    public init(account: String?, entries: [String: SpotlightEntry] = [:], availablePhotos: Set<String> = []) {
        self.account = account
        self.entries = entries
        self.availablePhotos = availablePhotos
    }

    public func scope(_ identifier: String) -> String? {
        account.map { SpotlightEntry.scopedIdentifier(identifier, account: $0) }
    }

    public func resolve(_ identifier: String) -> String? {
        account.flatMap { SpotlightEntry.unscopedIdentifier(identifier, account: $0) }
    }

    public func requiresReset(after applied: SpotlightSnapshot?) -> Bool {
        applied == nil || applied?.account != account
    }

    public func removedIdentifiers(after applied: SpotlightSnapshot) -> [String] {
        applied.entries.keys.filter { entries[$0] == nil }.compactMap(applied.scope)
    }

    public func changedEntries(after applied: SpotlightSnapshot, reindex: Bool) -> [SpotlightEntry] {
        entries.values.filter {
            reindex || applied.entries[$0.identifier] != $0 ||
            applied.availablePhotos.contains($0.identifier) != availablePhotos.contains($0.identifier)
        }
    }
}
