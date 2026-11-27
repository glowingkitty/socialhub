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
        case signal, whatsapp, telegram, instagram, phone, email, other
        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .signal: "Signal"
            case .whatsapp: "WhatsApp"
            case .telegram: "Telegram"
            case .instagram: "Instagram"
            case .phone: "Phone"
            case .email: "Email"
            case .other: "Other link"
            }
        }

        public var placeholder: String {
            switch self {
            case .signal: "+49 151 2345678 or name.42"
            case .whatsapp: "+49 151 2345678"
            case .telegram: "@username or +49 151 2345678"
            case .instagram: "@username"
            case .phone: "+49 151 2345678"
            case .email: "name@example.org"
            case .other: "https://…"
            }
        }

        /// Sort rank: messengers, then the other link, phone and email.
        var rank: Double {
            switch self {
            case .other: 3.5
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
    public static func isProfileLink(_ contact: SavedContact) -> Bool { linkedProfileId(contact) != nil }

    /// Your own contacts without the private records linked to profiles.
    public static func ownContacts(_ contacts: [SavedContact]) -> [SavedContact] {
        contacts.filter { !isProfileLink($0) }
    }

    public static func record(for personId: String, in contacts: [SavedContact]) -> SavedContact? {
        contacts.first { linkedProfileId($0) == personId }
    }

    public struct Entry: Identifiable, Hashable, Sendable {
        /// Account id, or "phone" / "email".
        public var id: String
        public var field: Field
        public var value: String
        public var href: String?
        public var note: String?
    }

    static func field(of account: LinkedAccount) -> Field? {
        if account.kind == profileLink { return nil }
        switch account.platform {
        case .signal: return .signal
        case .whatsapp: return .whatsapp
        case .telegram: return .telegram
        case .instagram: return .instagram
        default:
            // Other links and saved text show as "Other"; the SocialHub peer link is not a messenger.
            return account.kind == "socialhub-peer" ? nil : .other
        }
    }

    /// The entries in priority order (messengers first, then the other link, phone and email).
    public static func entries(accounts: [LinkedAccount]?, phone: String, email: String) -> [Entry] {
        var list: [Entry] = (accounts ?? []).compactMap { account in
            field(of: account).map { Entry(id: account.id, field: $0, value: account.label, href: account.href, note: account.note) }
        }
        let phone = ContactLinks.trimmed(phone)
        if !phone.isEmpty {
            list.append(Entry(id: "phone", field: .phone, value: phone, href: "tel:" + phone.filter { $0.isNumber || $0 == "+" }))
        }
        let email = ContactLinks.trimmed(email)
        if !email.isEmpty { list.append(Entry(id: "email", field: .email, value: email, href: "mailto:\(email)")) }
        return list.enumerated().sorted { lhs, rhs in
            let a = lhs.element.field.rank, b = rhs.element.field.rank
            return a != b ? a < b : lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func entries(_ contact: SavedContact?) -> [Entry] {
        guard let contact else { return [] }
        return entries(accounts: contact.accounts, phone: contact.phone, email: contact.email)
    }

    public static func entries(_ draft: ContactDraft) -> [Entry] {
        entries(accounts: draft.accounts, phone: draft.phone, email: draft.email ?? "")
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
        if value.isEmpty { return .error("Type a value first.") }
        var next = replacing.map { without(draft, $0) } ?? draft
        switch field {
        case .phone:
            let digits = value.filter { $0.isASCII && $0.isNumber }.count
            guard digits >= 5, ContactLinks.matches(#"^[+\d\s().-]+$"#, value) else {
                return .error("Type a phone number, e.g. +49 151 2345678.")
            }
            next.phone = value
            return .draft(next)
        case .email:
            guard ContactLinks.matches(#"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, value) else {
                return .error("Type an email address, e.g. name@example.org.")
            }
            next.email = value
            return .draft(next)
        default:
            break
        }
        let parsed: ParsedContactLink
        if field == .other {
            // Any safe link (a pasted messenger link keeps its platform).
            guard let link = ContactLinks.parse(value) else { return .error("Type a value first.") }
            guard link.href != nil else { return .error("Paste a link that starts with https://.") }
            parsed = link
        } else {
            let platform: TypedPlatform = switch field {
            case .signal: .signal
            case .whatsapp: .whatsapp
            case .telegram: .telegram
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
                      label: "SocialHub profile", addedAt: ContactBook.isoNow(now), via: "typed")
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
