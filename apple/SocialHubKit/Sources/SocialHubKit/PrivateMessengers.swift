// Your own way to reach a contact: Signal, WhatsApp, Telegram, Instagram, phone, email and one
// free "other" link, added by you even if they never shared them.
//
// These are private to you. They live in your own contact data: for a saved contact in that
// contact, for a SocialHub person in a contact record linked to their profile (`profileLink`
// account, `{platform: text, kind: "socialhub-profile", raw: personId}`). Such linked records
// are shown on that person, never as their own contact card. They are never part of your
// public profile, peer cards, connection requests or any exchange.
//
// They use the same fields as everything else (`accounts`, `phone`, `email`), so the Message
// and Invite priority (`ContactInvite` in ProfileLogic.swift: Signal → WhatsApp → Telegram →
// Instagram → link → SMS) works on them unchanged. Validation reuses the typed-account parser
// of ContactLinks.swift.
//
// Web counterparts: frontend/src/lib/private-messengers.ts
// (tests: frontend/tests/unit/private-and-mutual.spec.ts)
import Foundation

public enum PrivateMessengers {
    public enum Field: String, CaseIterable, Identifiable, Sendable {
        case signal, whatsapp, telegram, instagram, bluesky, mastodon, phone, email, other
        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .signal: "Signal"
            case .whatsapp: "WhatsApp"
            case .telegram: "Telegram"
            case .instagram: "Instagram"
            case .bluesky: "Bluesky"
            case .mastodon: "Mastodon"
            case .phone: L10n.AddContact.fieldPhone
            case .email: L10n.AddContact.fieldEmail
            case .other: L10n.AddContact.fieldOther
            }
        }

        public var placeholder: String {
            switch self {
            case .signal: L10n.AddContact.placeholderUsernamePhoneLink
            case .whatsapp: L10n.AddContact.placeholderInternationalPhone
            case .telegram: L10n.AddContact.placeholderUsernamePhoneLink
            case .instagram: L10n.AddContact.placeholderUsername
            case .bluesky: "@name.bsky.social"
            case .mastodon: "@name@mastodon.social"
            case .phone: "+49 151 2345678"
            case .email: "name@example.org"
            case .other: "https://…"
            }
        }

        /// Sort rank: messengers, then the other link, phone and email.
        var rank: Double {
            switch self {
            case .other: Double(Field.allCases.firstIndex(of: .phone) ?? 6) - 0.5
            default: Double(Field.allCases.firstIndex(of: self) ?? 0)
            }
        }
    }

    /// The account kind that links a private contact record to a SocialHub profile.
    public static let profileLink = "socialhub-profile"

    public static func linkedProfileId(_ contact: SavedContact) -> String? {
        contact.accounts?.first { $0.kind == profileLink }?.raw
    }

    /// Private records for SocialHub people are shown on that person, never as their own card.
    /// With `people`, only when that person is there (a scanned contact still waiting for the
    /// other side to accept stays a card of its own until then).
    public static func isProfileLink(_ contact: SavedContact, people: [Person]? = nil) -> Bool {
        guard let id = linkedProfileId(contact) else { return false }
        return people.map { list in list.contains { $0.id == id } } ?? true
    }

    /// Your own contacts without the private records linked to profiles (of `people`, if given).
    public static func ownContacts(_ contacts: [SavedContact], people: [Person]? = nil) -> [SavedContact] {
        contacts.filter { !isProfileLink($0, people: people) }
    }

    public static func record(for personId: String, in contacts: [SavedContact]) -> SavedContact? {
        contacts.first { linkedProfileId($0) == personId }
    }

    public struct Entry: Identifiable, Hashable, Sendable {
        /// Account id, or "phone" / "email".
        public var id: String
        public var field: Field
        public var profilePlatform: ContactPlatform? = nil
        public var value: String
        public var href: String?
        public var note: String?
        /// The person shared it themselves (private profile from their QR); otherwise only you
        /// added it (shown with a lock).
        public var shared: Bool = false
    }

    static func field(of account: LinkedAccount) -> Field? {
        if account.kind == profileLink { return nil }
        switch account.platform {
        case .signal: return .signal
        case .whatsapp: return .whatsapp
        case .telegram: return .telegram
        case .instagram: return .instagram
        case .bluesky: return .bluesky
        case .mastodon: return .mastodon
        default:
            // The SocialHub peer link is not a messenger.
            if account.kind == "socialhub-peer" { return nil }
            // Shared phone numbers and email addresses arrive as tel:/mailto: links.
            if account.platform == .link && account.kind == "tel" { return .phone }
            if account.platform == .link && account.kind == "mailto" { return .email }
            // Other links and saved text (e.g. an opaque QR code) show as "Other".
            return .other
        }
    }

    /// Every way to reach someone, in the default priority: messengers, other link, phone, email.
    public static let defaultOrder: [String] = Field.allCases.sorted { $0.rank < $1.rank }.map(\.rawValue)

    /// The owner's order (platform keys) followed by every key not listed, in the default order.
    public static func reachOrder(_ order: [String]?) -> [String] {
        var seen = Set<String>()
        return ((order ?? []).filter(defaultOrder.contains) + defaultOrder).filter { seen.insert($0).inserted }
    }

    /// Entries sorted by the owner's order (stable inside one platform).
    public static func ordered(_ entries: [Entry], by order: [String]?) -> [Entry] {
        let keys = reachOrder(order)
        func rank(_ entry: Entry) -> Int { keys.firstIndex(of: entry.field.rawValue) ?? keys.count }
        return entries.enumerated().sorted { a, b in
            let x = rank(a.element), y = rank(b.element)
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    /// The draft with the given entries' order saved (first occurrence of each platform).
    public static func withOrder(_ draft: ContactDraft, _ entries: [Entry]) -> ContactDraft {
        var draft = draft
        var seen = Set<String>()
        draft.messengerOrder = entries.map(\.field.rawValue).filter { seen.insert($0).inserted }
        return draft
    }

    /// The entries in priority order (the owner's order, else messengers first, then the other link, phone and email).
    public static func entries(accounts: [LinkedAccount]?, phone: String, email: String, order: [String]? = nil) -> [Entry] {
        var list: [Entry] = (accounts ?? []).compactMap { account in
            field(of: account).map {
                Entry(id: account.id, field: $0, profilePlatform: ContactLinks.socialProfilePlatform(account.kind),
                      value: account.label, href: account.href, note: account.note,
                      shared: account.via == PrivateProfile.sharedVia)
            }
        }
        let phone = ContactLinks.trimmed(phone)
        if !phone.isEmpty {
            list.append(Entry(id: "phone", field: .phone, value: phone, href: "tel:" + phone.filter { $0.isNumber || $0 == "+" }))
        }
        let email = ContactLinks.trimmed(email)
        if !email.isEmpty { list.append(Entry(id: "email", field: .email, value: email, href: "mailto:\(email)")) }
        return ordered(list, by: order)
    }

    public static func entries(_ contact: SavedContact?) -> [Entry] {
        guard let contact else { return [] }
        return entries(accounts: contact.accounts, phone: contact.phone, email: contact.email, order: contact.messengerOrder)
    }

    public static func entries(_ draft: ContactDraft) -> [Entry] {
        entries(accounts: draft.accounts, phone: draft.phone, email: draft.email ?? "", order: draft.messengerOrder)
    }

    public enum Outcome: Equatable, Sendable {
        case draft(ContactDraft)
        case error(String)

        public var draft: ContactDraft? { if case .draft(let value) = self { return value }; return nil }
        public var error: String? { if case .error(let value) = self { return value }; return nil }
    }

    /// Add (or, with `replacing`, change) one entry. Returns the new draft or a user-facing
    /// error. An account that is already saved is not added twice.
    public static func with(_ draft: ContactDraft, _ field: Field, _ text: String, replacing: String? = nil,
                            now: Date = Date(), makeId: () -> String = { UUID().uuidString.lowercased() }) -> Outcome {
        let value = ContactLinks.trimmed(text)
        if value.isEmpty { return .error(L10n.AddContact.errorValueFirst) }
        var next = replacing.map { without(draft, $0) } ?? draft
        switch field {
        case .phone:
            let digits = value.filter { $0.isASCII && $0.isNumber }.count
            guard digits >= 5, ContactLinks.matches(#"^[+\d\s().-]+$"#, value) else {
                return .error(L10n.AddContact.errorPhone)
            }
            next.phone = value
            return .draft(next)
        case .email:
            guard ContactLinks.matches(#"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, value) else {
                return .error(L10n.AddContact.errorEmail)
            }
            next.email = value
            return .draft(next)
        default:
            break
        }
        // A pasted share text ("My Signal: https://signal.me/#eu/…") counts as its link (web `withMessenger`).
        let token = value.contains(where: \.isWhitespace)
            ? value.split(whereSeparator: \.isWhitespace).map(String.init).first { word in
                guard let found = ContactLinks.parse(word) else { return false }
                return found.platform.rawValue == field.rawValue && found.href != nil
            }
            : nil
        let link = ContactLinks.parse(token ?? value)
        let parsed: ParsedContactLink
        if field == .other {
            // Any safe link (a pasted messenger link keeps its platform).
            guard let link else { return .error(L10n.AddContact.errorValueFirst) }
            guard link.href != nil else { return .error(L10n.AddContact.errorHttps) }
            parsed = link
        } else if let link, link.platform.rawValue == field.rawValue, link.href != nil {
            parsed = link
        } else {
            let platform: TypedPlatform = switch field {
            case .signal: .signal
            case .whatsapp: .whatsapp
            case .telegram: .telegram
            case .bluesky: .bluesky
            case .mastodon: .mastodon
            default: .instagram
            }
            switch ContactLinks.typedAccount(platform, value) {
            case .error(let message): return .error(message)
            case .account(let link): parsed = link
            }
        }
        let account = parsed.linkedAccount(id: makeId(), addedAt: ContactBook.isoNow(now), via: "typed")
        if !next.accounts.contains(where: { ContactLinks.sameAccount($0, account) }) { next.accounts.append(account) }
        return .draft(next)
    }

    public static func without(_ draft: ContactDraft, _ id: String) -> ContactDraft {
        var next = draft
        switch id {
        case "phone": next.phone = ""
        case "email": next.email = ""
        default: next.accounts.removeAll { $0.id == id }
        }
        return next
    }

    /// The account of a new private record for a SocialHub person (only ever stored in your own
    /// contact data).
    public static func profileLinkAccount(_ personId: String, now: Date = Date()) -> LinkedAccount {
        LinkedAccount(id: "profile-\(personId)", platform: .text, kind: profileLink, raw: personId, href: nil,
                      label: "SocialHub profile", addedAt: ContactBook.isoNow(now), via: "typed") // i18n-ignore
    }

    /// What the person shared next to what you added: their entries first (left out when you
    /// saved the same value yourself), then yours (web PrivateMessengers `entries`).
    public static func merged(shared: [Entry], own: [Entry]) -> [Entry] {
        let known = Set(own.map { "\($0.field.rawValue):\($0.value)" }) // i18n-ignore
        return shared.filter { !known.contains("\($0.field.rawValue):\($0.value)") } + own // i18n-ignore
    }

    /// What a fixture person shares with people they met (the demo's stand-in for a private
    /// profile): their listed contacts, else `<handle>.01` on Signal and `<handle>@example.test`.
    public static func fixtureSharedEntries(_ person: Person) -> [Entry] {
        let handle = person.handle.hasPrefix("@") ? String(person.handle.dropFirst()) : person.handle
        let contacts = person.contacts ?? ProfileContacts(signal: "\(handle).01", email: "\(handle)@example.test") // i18n-ignore
        var list: [Entry] = []
        if let signal = contacts.signal, !signal.isEmpty {
            list.append(Entry(id: "shared-signal", field: .signal, value: signal, href: nil, shared: true))
        }
        if let instagram = contacts.instagram, !instagram.isEmpty {
            let name = instagram.hasPrefix("@") ? String(instagram.dropFirst()) : instagram
            list.append(Entry(id: "shared-instagram", field: .instagram, value: "@\(name)",
                              href: "https://www.instagram.com/\(name)/", shared: true))
        }
        if let phone = contacts.phone, !phone.isEmpty {
            list.append(Entry(id: "shared-phone", field: .phone, value: phone,
                              href: "tel:" + phone.filter { $0.isNumber || $0 == "+" }, shared: true))
        }
        if let email = contacts.email, !email.isEmpty {
            list.append(Entry(id: "shared-email", field: .email, value: email, href: "mailto:\(email)", shared: true))
        }
        return list
    }

    /// The draft to edit: the existing record, else a new one linked to the person's profile.
    public static func draft(record: SavedContact?, personId: String, name: String) -> ContactDraft {
        if let record { return ContactDraft(contact: record) }
        var draft = ContactDraft()
        draft.name = name
        draft.accounts = [profileLinkAccount(personId)]
        return draft
    }
}
