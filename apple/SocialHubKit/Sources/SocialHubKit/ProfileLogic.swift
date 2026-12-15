// Profile rules shared by every profile screen: tab order, the header lines ("Lives in …",
// "You met at …"), which posts/events/projects a profile shows, the share link the QR code
// encodes, starting a chat, and the saved-contact Message/Invite targets.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (tabs, personPosts, personEvents),
// frontend/src/lib/components/ProfileHeader.tsx (lives, metAt, relation),
// frontend/src/lib/components/ShareProfile.tsx (share URL, contact methods),
// frontend/src/lib/demo.ts (startChat, contactDisplayName), frontend/src/lib/invite.ts,
// frontend/src/lib/contact-cards.ts (initials), frontend/src/lib/navigation.ts (sectionHref)
import Foundation

/// Met ↔ Close friend once you've met (web `Relation`).
public enum ProfileRelation: String, Sendable, CaseIterable {
    case met
    case closeFriend = "close-friend"
    /// Narrow button label ("Close ▾").
    public var label: String { self == .met ? L10n.Profile.relationMet : L10n.Profile.relationCloseShort }
    /// Full wording in the menu.
    public var name: String { self == .met ? L10n.Profile.relationMet : L10n.Profile.relationClose }
}

public enum ProfileTab: String, Sendable, CaseIterable, Identifiable {
    // The raw values are ids (web tab names, accessibility identifiers); `label` is the UI text.
    case posts = "Posts" // i18n-ignore: tab id
    case aboutMe = "About me" // i18n-ignore: tab id
    case bothMet = "We both have met" // i18n-ignore: tab id
    case events = "Events" // i18n-ignore: tab id
    case projects = "Projects" // i18n-ignore: tab id
    public var id: String { rawValue }

    /// The tab's name in the UI language (web ProfilePage `TAB_LABELS`).
    public var label: String {
        switch self {
        case .posts: L10n.Common.posts
        case .aboutMe: L10n.Profile.tabAbout
        case .bothMet: L10n.Profile.tabMutual
        case .events: L10n.Common.events
        case .projects: L10n.Profile.tabProjects
        }
    }

    /// Phone order (web PERSON_TABS); saved contacts open on About me (CONTACT_TABS).
    public static let person: [ProfileTab] = [.posts, .aboutMe, .bothMet, .events, .projects]
    public static let contact: [ProfileTab] = [.aboutMe, .posts, .bothMet, .events, .projects]
    /// Wide screens (≥ 900pt) reorder with CSS: Posts, Events, Projects, About me, We both have met.
    public static let personWide: [ProfileTab] = [.posts, .events, .projects, .aboutMe, .bothMet]
    public static let contactWide: [ProfileTab] = [.aboutMe, .posts, .events, .projects, .bothMet]

    /// The tabs in order. "We both have met" is left out when there are no real shared
    /// connections (web ProfilePage `MUTUAL_TAB` filter; contacts and your own profile never have any).
    public static func order(contact: Bool, wide: Bool, hasMutuals: Bool = false) -> [ProfileTab] {
        let tabs: [ProfileTab]
        switch (contact, wide) {
        case (true, true): tabs = contactWide
        case (true, false): tabs = self.contact
        case (false, true): tabs = personWide
        case (false, false): tabs = person
        }
        return hasMutuals ? tabs : tabs.filter { $0 != .bothMet }
    }

    /// The wanted tab if it is shown, else the first tab (web ProfilePage tab fallback).
    public static func shown(_ wanted: ProfileTab, in tabs: [ProfileTab]) -> ProfileTab {
        tabs.contains(wanted) ? wanted : (tabs.first ?? wanted)
    }
}

public enum ProfileInfo {
    public static func firstName(_ name: String) -> String {
        name.split(separator: " ", omittingEmptySubsequences: true).first.map(String.init) ?? name
    }

    /// "Hamburg, Germany" (home city or legacy location, then country); empty when unknown.
    public static func livesIn(_ person: Person) -> String {
        let city = person.homeCity ?? person.location
        return [city, person.country ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Where you met, only for confirmed connections.
    public static func metAt(_ person: Person) -> String? {
        guard CircleOrder.isMet(person), let place = person.meetingPlace, !place.name.isEmpty else { return nil }
        return MeetingDate.summary(place)
    }

    public static func relation(_ person: Person) -> ProfileRelation {
        person.closeFriend == true ? .closeFriend : .met
    }

    /// "From Hamburg, Germany · @lena" (About me).
    public static func fromLine(_ person: Person) -> String {
        let city = person.homeCity ?? person.location
        if let country = person.country { return L10n.Profile.fromLineCountryHandle(city: city, country: country, handle: person.handle) }
        return L10n.Profile.fromLineHandle(city: city, handle: person.handle)
    }

    /// Screen-reader note after a relation change (web `closeFriendNote`).
    public static func relationNote(_ person: Person, relation: ProfileRelation) -> String {
        let first = firstName(person.name)
        if relation == .closeFriend {
            return person.homeAddress != nil ? L10n.Profile.closeFriendNowHome(name: first) : L10n.Profile.closeFriendNowNoHome(name: first)
        }
        return L10n.Profile.metNow(name: first)
    }

    /// Posts a profile shows: public ones, or all when it's you or you've met.
    public static func posts(of person: Person, in posts: [Post], own: Bool, publicView: Bool = false) -> [Post] {
        posts.filter { post in
            post.authorId == person.id
                && PostCircles.canViewPost(post, author: person, own: own)
                && (!publicView || post.audience == "public")
        }
    }

    public static func events(of person: Person, in events: [EventItem], own: Bool) -> [EventItem] {
        events.filter { event in
            if event.hostId == person.id || (own && event.own == true) { return true }
            if own {
                return event.going && event.rsvp?.approval != .pending && event.rsvp?.approval != .declined
            }
            return event.attendees.contains(person.id) || event.rsvp?.connectionsGoing.contains { $0.id == person.id } == true
        }
    }

    public static func projects(of personId: String, in projects: [Project]) -> [Project] {
        projects.filter { $0.memberIds.contains(personId) }
    }

    /// "We both have met": the saved people you've met, without this person.

    /// "AB" initials for a portrait without a photo (web `initials`).
    public static func initials(_ name: String) -> String {
        var trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("@") || trimmed.hasPrefix("+") { trimmed.removeFirst() }
        let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        if parts.count > 1, let a = parts.first?.first, let b = parts.last?.first {
            return String([a, b]).uppercased()
        }
        let single = parts.first ?? "?"
        return String(single.prefix(2)).uppercased()
    }
}

public enum ProfileChat {
    /// The one-to-one conversation with this person, created at the top when missing
    /// (web `startChat`). Returns the conversation id.
    @discardableResult
    public static func start(with person: Person, in conversations: inout [Conversation]) -> String {
        if let chat = conversations.first(where: { $0.group == nil && $0.personIds.count == 1 && $0.personIds[0] == person.id }) {
            return chat.id
        }
        let chat = Conversation(id: person.id, personIds: [person.id], title: person.name, unread: 0, messages: [])
        conversations.insert(chat, at: 0)
        return chat.id
    }
}

public struct ShareContactMethod: Hashable, Sendable, Identifiable {
    public var name: String
    /// Web path of the round Figma icon ("/figma/profile-share-group49.svg").
    public var asset: String
    public var value: String
    public var id: String { name }
}

public enum ProfileShare {
    /// Where the demo lives; the QR code opens the same page as the web.
    public static let demoOrigin = "https://socialhub-ui-demo.vercel.app"
    public static let channels = ["Public profile", "Phone", "Email", "Signal", "Instagram", "WhatsApp"] // i18n-ignore: channel ids (ShareProfileScreen shows labels)
    public static let quickPresets = ["Just saying hello", "Keep in touch"] // i18n-ignore: preset ids (ShareProfileScreen shows labels)
    /// A channel id's UI text (web `channelLabel`); app names stay as they are.
    public static func channelLabel(_ id: String) -> String {
        switch id {
        case "Public profile": L10n.Profile.channelPublicProfile // i18n-ignore: channel id
        case "Phone": L10n.Profile.channelPhone // i18n-ignore: channel id
        case "Email": L10n.Profile.channelEmail // i18n-ignore: channel id
        default: id
        }
    }
    /// A quick preset id's UI text (web `PRESET_LABELS`).
    public static func quickPresetLabel(_ id: String) -> String {
        switch id {
        case "Just saying hello": L10n.Profile.presetHello // i18n-ignore: preset id
        case "Keep in touch": L10n.Profile.presetKeepInTouch // i18n-ignore: preset id
        default: id
        }
    }

    /// The link the web encodes: own profile with preset and shared name, someone else's
    /// profile in People. Same query order as `sectionHref` + `searchParams.set`.
    public static func url(personId: String, palette: String, preset: SharePreset?, origin: String = demoOrigin) -> String {
        var items: [(String, String)] = [("palette", palette)]
        let section: String
        if personId == "me" {
            section = "profile"
            if let preset {
                items.append(("preset", preset.id))
                items.append(("name", preset.displayName))
            }
        } else {
            section = "people"
            items.append(("person", personId))
            items.append(("panel", "profile:\(personId)")) // i18n-ignore: URL
        }
        let query = items.map { "\($0.0)=\(formEncode($0.1))" }.joined(separator: "&") // i18n-ignore: URL
        return "\(origin)/?\(query)#\(section)" // i18n-ignore: URL
    }

    /// URLSearchParams encoding (application/x-www-form-urlencoded): space → "+".
    static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "*-._")
        let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return encoded.replacingOccurrences(of: "%20", with: "+")
    }

    public static func contactMethods(for person: Person, preset: SharePreset?) -> [ShareContactMethod] {
        let all = [
            ShareContactMethod(name: "Phone", asset: "/figma/profile-share-group49.svg",
                               value: person.contacts?.phone ?? "+49 30 5550 1234"),
            ShareContactMethod(name: "Signal", asset: "/figma/profile-share-group50.svg",
                               value: person.contacts?.signal ?? "@\(person.handle).01"),
            ShareContactMethod(name: "Instagram", asset: "/figma/profile-share-group51.svg",
                               value: person.contacts?.instagram ?? "@\(person.handle).makes"), // i18n-ignore: demo handle
        ]
        guard person.id == "me", let preset else { return all }
        return all.filter { preset.channels.contains($0.name) }
    }

    /// Own profile shares the preset's display name; others their first name.
    public static func displayName(for person: Person, preset: SharePreset?) -> String {
        person.id == "me" ? (preset?.displayName ?? person.name) : ProfileInfo.firstName(person.name)
    }

    /// Channels after a quick preset ("Keep in touch" adds Email).
    public static func channels(forQuickPreset value: String) -> [String] {
        value == "Keep in touch" ? ["Public profile", "Email"] : ["Public profile"] // i18n-ignore: ids
    }
}

// MARK: Saved contacts: Message and Invite (web invite.ts)

public enum ContactInvite {
    /// Demo invite link on a reserved example domain (no personal data in it).
    public static let demoLink = "https://socialhub.example/invite/demo"
    public static var copiedToast: String { L10n.Profile.inviteCopied }
    static let messengers: Set<ContactPlatform> = [.whatsapp, .telegram, .signal, .instagram]
    /// Encrypted first.
    public static let priority: [ContactPlatform] = [.signal, .whatsapp, .telegram, .instagram]

    public enum Kind: String, Sendable { case whatsapp, telegram, sms, signal, instagram, share, link }

    public struct Target: Hashable, Sendable {
        public var kind: Kind
        public var href: String?
        public var prefilled: Bool
        public var copyText: String
        public var message: String
    }

    public struct MessageTarget: Hashable, Sendable {
        public var kind: Kind
        public var href: String
        public var label: String
    }

    public static func displayName(_ contact: SavedContact) -> String {
        let name = contact.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        if let first = contact.accounts?.first(where: { $0.handle != nil || $0.phone != nil }) { return first.label }
        let phone = contact.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        return phone.isEmpty ? L10n.Profile.unnamedContact : phone
    }

    public static func message(firstName: String) -> String {
        firstName.isEmpty ? L10n.Profile.inviteMessageNoName : L10n.Profile.inviteMessage(name: firstName)
    }

    static func digits(_ value: String) -> String { value.filter(\.isNumber) }
    static func dialable(_ value: String) -> String { value.filter { $0.isNumber || $0 == "+" } }
    static func component(_ value: String) -> String {
        // encodeURIComponent: unreserved A–Z a–z 0–9 - _ . ! ~ * ' ( )
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public static func preferredMessenger(_ contact: SavedContact) -> LinkedAccount? {
        let accounts = (contact.accounts ?? []).filter { messengers.contains($0.platform) }
        for platform in priority {
            if let account = accounts.first(where: { $0.platform == platform }) { return account }
        }
        return nil
    }

    /// Message for a saved contact without SocialHub: their messenger, another link, then SMS.
    public static func messageTarget(_ contact: SavedContact) -> MessageTarget? {
        if let account = preferredMessenger(contact) {
            var handle = account.handle ?? ""
            if handle.hasPrefix("@") { handle.removeFirst() }
            let number = digits(account.phone ?? "")
            var href: String? = account.href
            if account.platform == .whatsapp && !number.isEmpty { href = "https://wa.me/\(number)" }
            else if account.platform == .telegram && !handle.isEmpty { href = "https://t.me/\(handle)" }
            else if account.platform == .instagram && !handle.isEmpty { href = "https://instagram.com/\(handle)" }
            let names: [ContactPlatform: String] = [.signal: "Signal", .whatsapp: "WhatsApp", .telegram: "Telegram", .instagram: "Instagram"]
            if let href, let kind = Kind(rawValue: account.platform.rawValue) {
                return MessageTarget(kind: kind, href: href, label: names[account.platform] ?? "")
            }
        }
        if let other = (contact.accounts ?? []).first(where: { !messengers.contains($0.platform) && $0.href != nil }), let href = other.href {
            return MessageTarget(kind: .link, href: href, label: other.label.isEmpty ? L10n.Profile.linkLabel : other.label)
        }
        let phone = dialable(contact.phone)
        if !digits(phone).isEmpty { return MessageTarget(kind: .sms, href: "sms:\(phone)", label: "SMS") } // i18n-ignore: href and the SMS name
        return nil
    }

    /// Destinations available from a saved contact. A number used for WhatsApp or Signal must
    /// be international. Prefer saved messenger details over the contact's general number.
    public static func choices(_ contact: SavedContact, link: String) -> [Target] {
        let text = L10n.Invites.messageNoName
        let copy = "\(text) \(link)" // i18n-ignore: message and link
        let phone = internationalNumber(contact.phone)
        let whatsapp = (contact.accounts ?? []).lazy
            .filter { $0.platform == .whatsapp }
            .compactMap { internationalNumber($0.phone ?? "") }
            .first ?? phone
        let signal = (contact.accounts ?? []).first {
            $0.platform == .signal && ContactLinks.isCoreSignalLink($0.href ?? "")
        }?.href ?? phone.map { "https://signal.me/#p/+\($0)" }
        let sms = dialable(contact.phone)
        var targets: [Target] = []
        if let whatsapp {
            targets.append(Target(kind: .whatsapp, href: "https://wa.me/\(whatsapp)?text=\(component(copy))",
                                  prefilled: true, copyText: copy, message: text))
        }
        if let signal {
            targets.append(Target(kind: .signal, href: signal, prefilled: false, copyText: copy, message: text))
        }
        if !digits(sms).isEmpty {
            targets.append(Target(kind: .sms, href: "sms:\(sms)", prefilled: false, copyText: copy, message: text))
        }
        targets.append(Target(kind: .share, href: nil, prefilled: false, copyText: copy, message: text))
        return targets
    }

    private static func internationalNumber(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^(?:\+|00)[0-9 ().-]+$"#, options: .regularExpression) != nil else { return nil }
        let number = digits(value.hasPrefix("00") ? String(value.dropFirst(2)) : value)
        return number.range(of: #"^[1-9][0-9]{6,14}$"#, options: .regularExpression) == nil ? nil : number
    }

    public static func target(_ contact: SavedContact, firstName: String? = nil, link: String = demoLink) -> Target {
        let first = firstName ?? ProfileInfo.firstName(contact.name.trimmingCharacters(in: .whitespaces))
        let text = message(firstName: first)
        let copyText = "\(text) \(link)" // i18n-ignore: message and link
        let encoded = component(copyText)
        let account = preferredMessenger(contact)
        if account?.platform == .whatsapp {
            let number = digits(account?.phone ?? "")
            if !number.isEmpty {
                return Target(kind: .whatsapp, href: "https://wa.me/\(number)?text=\(encoded)", prefilled: true, copyText: copyText, message: text)
            }
            return Target(kind: .whatsapp, href: account?.href, prefilled: false, copyText: copyText, message: text)
        }
        if account?.platform == .telegram {
            return Target(kind: .telegram, href: "https://t.me/share/url?url=\(component(link))&text=\(component(text))",
                          prefilled: true, copyText: copyText, message: text)
        }
        if let account, account.platform == .signal || account.platform == .instagram {
            return Target(kind: account.platform == .signal ? .signal : .instagram, href: account.href, prefilled: false,
                          copyText: copyText, message: text)
        }
        let phone = contact.phone.trimmingCharacters(in: .whitespaces)
        if !digits(phone).isEmpty {
            return Target(kind: .sms, href: "sms:\(dialable(phone))?&body=\(encoded)", prefilled: true, copyText: copyText, message: text) // i18n-ignore: href
        }
        return Target(kind: .share, href: nil, prefilled: false, copyText: copyText, message: text)
    }
}
