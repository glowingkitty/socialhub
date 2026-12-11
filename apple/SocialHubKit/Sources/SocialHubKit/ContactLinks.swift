// Platform detection for scanned, pasted or typed contact links (UI prototype only), ported
// one to one from the web. The scanned text is always kept exactly in `raw`; everything else
// is derived for display and for opening the native app. No lookups happen: opaque codes
// (WhatsApp `wa.me/qr/…`, Signal `#eu/…`, Telegram contact tokens) never yield a phone
// number or username. Production parsing belongs in the shared Rust core and replaces this
// module through UniFFI later (the Signal rule mirrors `signal_contact` in
// crates/socialhub-client-core/src/contacts.rs).
//
// Web counterparts: frontend/src/lib/contact-links.ts (tests: frontend/tests/unit/contact-links.spec.ts)
import Foundation

public struct ParsedContactLink: Hashable, Sendable {
    public var platform: ContactPlatform
    /// What the link points to, e.g. profile, phone, qr, username-link, invite.
    public var kind: String
    /// Exactly the scanned / pasted / typed text.
    public var raw: String
    /// Safe https/tel/mailto link that opens the app or site; nil for plain text.
    public var href: String?
    public var handle: String?
    public var phone: String?
    /// Short human value: "@marco.makes", "+49 151…", "Opaque QR code".
    public var label: String
    /// Limits worth knowing before saving, e.g. "Group invite, not a person".
    public var note: String?

    public init(platform: ContactPlatform, kind: String, raw: String, href: String?, label: String,
                handle: String? = nil, phone: String? = nil, note: String? = nil) {
        self.platform = platform; self.kind = kind; self.raw = raw; self.href = href; self.label = label
        self.handle = handle; self.phone = phone; self.note = note
    }

    /// The account saved on a contact (web `toAccount`).
    public func linkedAccount(id: String, addedAt: String, via: String) -> LinkedAccount {
        LinkedAccount(id: id, platform: platform, kind: kind, raw: raw, href: href, label: label,
                      handle: handle, phone: phone, note: note, addedAt: addedAt, via: via)
    }
}

extension ContactPlatform {
    /// Web `platformInfo[platform].name`.
    public var displayName: String {
        switch self {
        case .instagram: "Instagram"
        case .whatsapp: "WhatsApp"
        case .signal: "Signal"
        case .telegram: "Telegram"
        case .linkedin: "LinkedIn"
        case .tiktok: "TikTok"
        case .bluesky: "Bluesky"
        case .mastodon: "Mastodon"
        case .link: L10n.AddContact.platformLink
        case .text: L10n.AddContact.platformText
        }
    }

    public var monogram: String {
        switch self {
        case .instagram: "IG"
        case .whatsapp: "WA"
        case .signal: "S"
        case .telegram: "TG"
        case .linkedin: "in"
        case .tiktok: "TT"
        case .bluesky: "BS"
        case .mastodon: "M"
        case .link: "↗"
        case .text: "Aa"
        }
    }
}

/// Apps a typed handle or number can belong to (web `TypedPlatform`).
public enum TypedPlatform: String, CaseIterable, Hashable, Sendable {
    case instagram, telegram, whatsapp, signal, bluesky, mastodon
    public var platform: ContactPlatform { ContactPlatform(rawValue: rawValue) ?? .text }
    /// The contact form's order (web `formPlatforms`).
    public static let formOrder: [TypedPlatform] = [.signal, .telegram, .instagram, .whatsapp]
}

/// Anything with the identity fields used to recognise the same account.
public protocol ContactAccountIdentity {
    var raw: String { get }
    var platform: ContactPlatform { get }
    var handle: String? { get }
    var phone: String? { get }
}
extension ParsedContactLink: ContactAccountIdentity {}
extension LinkedAccount: ContactAccountIdentity {}

public enum TypedAccountResult: Hashable, Sendable {
    case account(ParsedContactLink)
    case error(String)
}

public enum ContactLinks {
    static let safeSchemes: Set<String> = ["http:", "https:", "tel:", "mailto:", "sms:"]
    static let maxLength = 3000
    static let instagramHosts: Set<String> = ["instagram.com", "www.instagram.com", "m.instagram.com", "instagr.am", "www.instagr.am"]
    static let instagramReserved: Set<String> = [
        "p", "reel", "reels", "tv", "explore", "accounts", "direct", "about",
        "legal", "developer", "web", "s", "share", "stories", "challenge", "emails",
        "privacy", "session", "ar", "qr", "oauth", "api", "static", "graphql",
    ]
    static let instagramUsername = "^[A-Za-z0-9._]{1,30}$"
    static let whatsappHosts: Set<String> = ["wa.me", "www.wa.me", "api.whatsapp.com", "whatsapp.com", "www.whatsapp.com", "web.whatsapp.com"]
    static let telegramHosts: Set<String> = ["t.me", "www.t.me", "telegram.me", "www.telegram.me", "telegram.dog", "www.telegram.dog"]
    static let telegramReserved: Set<String> = [
        "joinchat", "addstickers", "addemoji", "addtheme", "addlist", "setlanguage",
        "share", "proxy", "socks", "c", "s", "iv", "bg", "login", "confirmphone",
        "invoice", "boost", "contact", "m", "giftcode", "nft", "k", "a", "z",
    ]
    static let telegramUsername = "^[A-Za-z][A-Za-z0-9_]{3,31}$"
    static let federatedDomain = "^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$"
    static let otherAtProfileDomains = ["youtube.com", "threads.net", "threads.com", "tiktok.com", "medium.com"]
    static let phoneDigits = "^[0-9]{6,15}$"
    static let knownHosts: Set<String> = instagramHosts.union(["ig.me"]).union(whatsappHosts)
        .union(["chat.whatsapp.com", "signal.me", "signal.group"]).union(telegramHosts)

    // MARK: Helpers

    static func matches(_ pattern: String, _ text: String, ignoreCase: Bool = false) -> Bool {
        groups(pattern, text, ignoreCase: ignoreCase) != nil
    }

    /// Capture groups of the first match (index 0 = whole match); nil without a match.
    static func groups(_ pattern: String, _ text: String, ignoreCase: Bool = false) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        return (0..<match.numberOfRanges).map { index -> String? in
            let found = match.range(at: index)
            guard found.location != NSNotFound, let swiftRange = Range(found, in: text) else { return nil }
            return String(text[swiftRange])
        }
    }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func hasWhitespace(_ text: String) -> Bool { text.rangeOfCharacter(from: .whitespacesAndNewlines) != nil }

    static func digitsToPhone(_ value: String) -> String? {
        let digits = value.hasPrefix("+") ? String(value.dropFirst()) : value
        return matches(phoneDigits, digits) ? "+" + digits : nil
    }

    static func isHTTP(_ url: WebURL) -> Bool { url.scheme == "http" || url.scheme == "https" }

    /// Parse as a URL. Scheme-less text counts only for known platform hosts, a leading www. or
    /// a path ("instagram.com/x", "example.org/me"), so a typed handle such as "marco.makes"
    /// stays a handle.
    static func toURL(_ text: String) -> WebURL? {
        let value = trimmed(text)
        if value.isEmpty || hasWhitespace(value) { return nil }
        if matches("^[a-z][a-z0-9+.-]*:", value, ignoreCase: true) && !matches("^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)+:[0-9]", value) {
            return WebURL.parse(value)
        }
        guard let host = groups("^([A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)+)(?::[0-9]+)?([/?#]|$)", value),
              let name = host[1], let whole = host[0] else { return nil }
        let tail = host.count > 2 ? (host[2] ?? "") : ""
        if knownHosts.contains(name.lowercased())
            || matches("\\.t\\.me$", name, ignoreCase: true)
            || matches("^www\\.", name, ignoreCase: true)
            || (!tail.isEmpty && value.utf16.count > whole.utf16.count) {
            return WebURL.parse("https://" + value)
        }
        return nil
    }

    static func segments(_ url: WebURL) -> [String] {
        url.path.split(separator: "/", omittingEmptySubsequences: true).map { part in
            String(part).removingPercentEncoding ?? String(part)
        }
    }

    static func element(_ parts: [String], _ index: Int) -> String? { parts.indices.contains(index) ? parts[index] : nil }

    static func prefix(_ text: String, _ count: Int) -> String { String(text.prefix(count)) }

    // MARK: Platforms

    /// The encrypted account keeps the generic `link` platform for compatibility.
    static func socialProfilePlatform(_ kind: String) -> ContactPlatform? {
        switch kind {
        case "linkedin-profile": .linkedin
        case "tiktok-profile": .tiktok
        case "bluesky-profile": .bluesky
        case "mastodon-profile": .mastodon
        default: nil
        }
    }

    static func socialProfile(_ raw: String, _ url: WebURL) -> ParsedContactLink? {
        guard isHTTP(url), url.username.isEmpty, url.password.isEmpty, url.port.isEmpty else { return nil }
        let parts = segments(url)
        func profile(_ platform: ContactPlatform, _ href: String, _ handle: String, label: String? = nil) -> ParsedContactLink {
            ParsedContactLink(platform: platform, kind: "\(platform.rawValue)-profile", raw: raw, href: href, // i18n-ignore
                              label: label ?? "@\(handle)", handle: handle)
        }
        if parts.count == 2, parts[0] == "in",
           matches("^(?:(?:www|[a-z]{2})\\.)?linkedin\\.com$", url.hostname),
           matches("^[A-Za-z0-9-]{1,100}$", parts[1]) {
            let slug = parts[1]
            return profile(.linkedin, "https://www.linkedin.com/in/\(slug)/", slug, label: slug)
        }
        if parts.count == 1, ["tiktok.com", "www.tiktok.com", "m.tiktok.com"].contains(url.hostname),
           matches("^@[A-Za-z0-9._]{1,24}$", parts[0]), !parts[0].hasSuffix(".") {
            return profile(.tiktok, "https://www.tiktok.com/\(parts[0])", String(parts[0].dropFirst()))
        }
        if url.hostname == "bsky.app", parts.count == 2, parts[0] == "profile" {
            let actor = parts[1]
            if matches("^did:plc:[a-z2-7]{24}$", actor) {
                return profile(.bluesky, "https://bsky.app/profile/\(actor)", actor, label: "Bluesky profile") // i18n-ignore: canonical text, shown through displayText(_:)
            }
            if actor.utf8.count <= 199,
               matches(federatedDomain, actor, ignoreCase: true) {
                let handle = actor.lowercased()
                return profile(.bluesky, "https://bsky.app/profile/\(handle)", handle)
            }
        }
        if url.scheme == "https", parts.count == 1, parts[0].hasPrefix("@") {
            return mastodonProfile(raw, String(parts[0].dropFirst()), url.hostname)
        }
        return nil
    }

    static func mastodonProfile(_ raw: String, _ username: String, _ hostname: String) -> ParsedContactLink? {
        let host = hostname.lowercased()
        guard matches("^[A-Za-z0-9_]{1,30}$", username),
              matches(federatedDomain, host), username.utf8.count + host.utf8.count <= 198,
              !otherAtProfileDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        let identity = "\(username.lowercased())@\(host)" // i18n-ignore
        return ParsedContactLink(platform: .mastodon, kind: "mastodon-profile", raw: raw,
                                 href: "https://\(host)/@\(username)", label: "@\(identity)", handle: identity)
    }

    static func instagram(_ raw: String, _ url: WebURL) -> ParsedContactLink? {
        let host = url.hostname.lowercased()
        func profile(_ name: String) -> ParsedContactLink {
            ParsedContactLink(platform: .instagram, kind: "profile", raw: raw, href: "https://www.instagram.com/\(name)/", label: "@\(name)", handle: name)
        }
        if url.protocolText == "instagram:" {
            let username = url.queryValue("username") ?? ""
            if url.hostname == "user" && matches(instagramUsername, username) { return profile(username) }
            return ParsedContactLink(platform: .instagram, kind: "app-link", raw: raw, href: nil, label: "Instagram app link", // i18n-ignore: canonical text, shown through displayText(_:)
                                     note: "This app-only link can't be opened from the browser.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        if host == "ig.me" {
            let parts = segments(url)
            let first = element(parts, 0)
            let username = first == "m" ? element(parts, 1) : first
            if let username, !username.isEmpty, first != "j", matches(instagramUsername, username) { return profile(username) }
            return ParsedContactLink(platform: .instagram, kind: first == "j" ? "invite" : "link", raw: raw, href: url.href, label: "Instagram link", // i18n-ignore: canonical text, shown through displayText(_:)
                                     note: first == "j" ? "Group chat invite, not a person." : nil) // i18n-ignore: canonical text, shown through displayText(_:)
        }
        guard instagramHosts.contains(host), isHTTP(url) else { return nil }
        let parts = segments(url)
        var username = element(parts, 0) ?? ""
        if username == "_u" { username = element(parts, 1) ?? "" }
        else if username == "stories" && element(parts, 1) != "highlights" { username = element(parts, 1) ?? "" }
        else if instagramReserved.contains(username.lowercased()) { username = "" }
        if !username.isEmpty && matches(instagramUsername, username) { return profile(username) }
        let first = element(parts, 0)
        let kind = first == "share" ? "share" : (first != nil ? "post" : "link")
        let note: String? = kind == "share" ? "Opaque share link: it doesn't reveal the username." // i18n-ignore: canonical text, shown through displayText(_:)
            : kind == "post" ? "Links to a post, not a profile." : nil // i18n-ignore: canonical text, shown through displayText(_:)
        return ParsedContactLink(platform: .instagram, kind: kind, raw: raw, href: url.href,
                                 label: kind == "share" ? "Instagram share link" : "Instagram link", note: note) // i18n-ignore: canonical text, shown through displayText(_:)
    }

    static func whatsapp(_ raw: String, _ url: WebURL) -> ParsedContactLink? {
        let host = url.hostname.lowercased()
        func phoneResult(_ phone: String, _ kind: String = "phone") -> ParsedContactLink {
            ParsedContactLink(platform: .whatsapp, kind: kind, raw: raw, href: "https://wa.me/\(phone.dropFirst())", label: phone, phone: phone)
        }
        if url.protocolText == "whatsapp:" {
            if let phone = digitsToPhone(url.queryValue("phone") ?? "") { return phoneResult(phone) }
            return ParsedContactLink(platform: .whatsapp, kind: "app-link", raw: raw, href: nil, label: "WhatsApp app link", // i18n-ignore: canonical text, shown through displayText(_:)
                                     note: "This app-only link can't be opened from the browser.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        guard isHTTP(url) else { return nil }
        if host == "chat.whatsapp.com" {
            return ParsedContactLink(platform: .whatsapp, kind: "group", raw: raw, href: url.href, label: "Group invite", note: "Group invite, not a person.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        guard whatsappHosts.contains(host) else { return nil }
        let parts = segments(url)
        let first = element(parts, 0)
        let second = element(parts, 1)
        if host.hasSuffix("wa.me") {
            if first == "qr", second != nil {
                return ParsedContactLink(platform: .whatsapp, kind: "qr", raw: raw, href: url.href, label: "Opaque QR code", // i18n-ignore: canonical text, shown through displayText(_:)
                                         note: "Contains no phone number. It stops working if they reset their WhatsApp QR code.") // i18n-ignore: canonical text, shown through displayText(_:)
            }
            if first == "message", second != nil {
                return ParsedContactLink(platform: .whatsapp, kind: "business", raw: raw, href: url.href, label: "Business message link", // i18n-ignore: canonical text, shown through displayText(_:)
                                         note: "Opaque business link: no phone number.") // i18n-ignore: canonical text, shown through displayText(_:)
            }
            if first == "c", let second, let phone = digitsToPhone(second) { return phoneResult(phone, "catalog") }
            if let first, let phone = digitsToPhone(first) { return phoneResult(phone) }
        }
        if first == nil || first == "send" {
            if let phone = digitsToPhone(url.queryValue("phone") ?? "") { return phoneResult(phone) }
        }
        if first == "channel" {
            return ParsedContactLink(platform: .whatsapp, kind: "channel", raw: raw, href: url.href, label: "Channel", note: "Links to a channel, not a person.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        return ParsedContactLink(platform: .whatsapp, kind: "link", raw: raw, href: url.href, label: "WhatsApp link") // i18n-ignore: canonical text, shown through displayText(_:)
    }

    /// Same acceptance rule as the Rust core's import-signal.
    public static func isCoreSignalLink(_ raw: String) -> Bool {
        let link = trimmed(raw)
        guard let parsed = WebURL.parse(link) else { return false }
        var authority = ""
        if let range = link.range(of: "://") {
            let after = link[range.upperBound...]
            let end = after.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? after.endIndex
            authority = String(after[..<end])
        }
        let hostPart = authority.components(separatedBy: "@").last ?? ""
        return parsed.protocolText == "https:"
            && parsed.hostname == "signal.me"
            && parsed.username.isEmpty
            && parsed.password.isEmpty
            && parsed.port.isEmpty
            && !hostPart.contains(":")
            && parsed.hash.utf16.count > 1
            && link.utf16.count <= maxLength
    }

    /// A signal.me link as Signal shares it (`https://signal.me/…`): a pasted link without a
    /// scheme, with `http://` or with Signal's app scheme `sgnl://` means the same link (core
    /// `signal_https`, web `signalHttps`).
    public static func signalHTTPS(_ raw: String) -> String {
        let link = trimmed(raw)
        let lower = link.lowercased()
        for prefix in ["sgnl://", "http://"] where lower.hasPrefix(prefix) {
            return "https://" + link.dropFirst(prefix.count)
        }
        if lower.hasPrefix("signal.me/") || lower.hasPrefix("signal.me#") { return "https://" + link }
        return link
    }

    static func signal(_ raw: String, _ url: WebURL) -> ParsedContactLink? {
        let host = url.hostname.lowercased()
        if host == "signal.group" && url.protocolText == "https:" {
            return ParsedContactLink(platform: .signal, kind: "group", raw: raw, href: url.href, label: "Group link", note: "Group link, not a person.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        guard host == "signal.me" else { return nil }
        let link = signalHTTPS(raw)
        if !isCoreSignalLink(link) {
            return ParsedContactLink(platform: .link, kind: "url", raw: raw, href: safeSchemes.contains(url.protocolText) ? url.href : nil,
                                     label: url.hostname,
                                     note: "Doesn't match Signal's https://signal.me/#… link format, so it's saved as a plain link.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        let fragment = String(url.hash.dropFirst())
        let href = link
        if fragment.hasPrefix("p/") {
            let number = String(fragment.dropFirst(2))
            if matches("^\\+[0-9]+$", number) {
                return ParsedContactLink(platform: .signal, kind: "phone", raw: raw, href: href, label: number, phone: number)
            }
        }
        if fragment.hasPrefix("eu/") {
            return ParsedContactLink(platform: .signal, kind: "username-link", raw: raw, href: href, label: "Username link", // i18n-ignore: canonical text, shown through displayText(_:)
                                     note: "Encrypted username link: it doesn't reveal the username or phone number. It stops working if they reset it.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        return ParsedContactLink(platform: .signal, kind: "link", raw: raw, href: href, label: "Signal link", note: "Opaque Signal link.") // i18n-ignore: canonical text, shown through displayText(_:)
    }

    static func telegram(_ raw: String, _ url: WebURL) -> ParsedContactLink? {
        let host = url.hostname.lowercased()
        let appOnly = url.protocolText == "tg:"
        func username(_ name: String, _ kind: String = "profile") -> ParsedContactLink {
            ParsedContactLink(platform: .telegram, kind: kind, raw: raw, href: "https://t.me/\(name)", label: "@\(name)", handle: name)
        }
        func phone(_ value: String) -> ParsedContactLink {
            ParsedContactLink(platform: .telegram, kind: "phone", raw: raw, href: "https://t.me/\(value)", label: value, phone: value)
        }
        func invite() -> ParsedContactLink {
            ParsedContactLink(platform: .telegram, kind: "invite", raw: raw, href: appOnly ? nil : url.href, label: "Invite link", // i18n-ignore: canonical text, shown through displayText(_:)
                              note: "Group or channel invite, not a person.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        func token() -> ParsedContactLink {
            ParsedContactLink(platform: .telegram, kind: "contact-token", raw: raw, href: appOnly ? nil : url.href, label: "Temporary profile link", // i18n-ignore: canonical text, shown through displayText(_:)
                              note: "Temporary link: Telegram lets it expire, and it doesn't reveal the username.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        if appOnly {
            let domain = url.queryValue("domain") ?? ""
            let number = digitsToPhone(url.queryValue("phone") ?? "")
            if host == "resolve" && matches(telegramUsername, domain) { return username(domain) }
            if host == "resolve", let number { return phone(number) }
            if host == "contact" { return token() }
            if host == "join" { return invite() }
            return ParsedContactLink(platform: .telegram, kind: "app-link", raw: raw, href: nil, label: "Telegram app link", // i18n-ignore: canonical text, shown through displayText(_:)
                                     note: "This app-only link can't be opened from the browser.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        guard isHTTP(url) else { return nil }
        if let found = groups("^([a-z0-9_]+)\\.t\\.me$", host, ignoreCase: true), let subdomain = found[1],
           subdomain != "www", matches(telegramUsername, subdomain) {
            return username(subdomain)
        }
        guard telegramHosts.contains(host) else { return nil }
        let parts = segments(url)
        let first = element(parts, 0) ?? ""
        let second = element(parts, 1)
        if first.hasPrefix("+") {
            if let number = digitsToPhone(first) { return phone(number) }
            return invite()
        }
        if first == "joinchat" { return invite() }
        if first == "contact", second != nil { return token() }
        if first == "s", let second, matches(telegramUsername, second) { return username(second, "channel") }
        if !telegramReserved.contains(first.lowercased()) && matches(telegramUsername, first) {
            if let second, matches("^[0-9]+$", second) {
                var post = username(first, "post")
                post.note = "Links to a message; saved as its sender's or channel's username." // i18n-ignore: canonical text, shown through displayText(_:)
                return post
            }
            return username(first)
        }
        return ParsedContactLink(platform: .telegram, kind: "link", raw: raw, href: url.href, label: "Telegram link") // i18n-ignore: canonical text, shown through displayText(_:)
    }

    // MARK: Public API

    /// A saved account's label or note in the UI language (web `linkText`): the parser's fixed
    /// labels and notes are canonical English, saved with the account; handles, numbers and host
    /// names pass through unchanged.
    public static func displayText(_ text: String) -> String {
        switch text {
        case "Bluesky profile": return L10n.AddContact.linkBlueskyProfile // i18n-ignore
        case "Instagram app link": return L10n.AddContact.linkInstagramApp // i18n-ignore
        case "Instagram link": return L10n.AddContact.linkInstagram // i18n-ignore
        case "Instagram share link": return L10n.AddContact.linkInstagramShare // i18n-ignore
        case "WhatsApp app link": return L10n.AddContact.linkWhatsappApp // i18n-ignore
        case "Group invite": return L10n.AddContact.linkGroupInvite // i18n-ignore
        case "Opaque QR code": return L10n.AddContact.linkOpaqueQr // i18n-ignore
        case "Business message link": return L10n.AddContact.linkBusiness // i18n-ignore
        case "Channel": return L10n.AddContact.linkChannel // i18n-ignore
        case "WhatsApp link": return L10n.AddContact.linkWhatsapp // i18n-ignore
        case "Group link": return L10n.AddContact.linkGroup // i18n-ignore
        case "Username link": return L10n.AddContact.linkUsername // i18n-ignore
        case "Signal link": return L10n.AddContact.linkSignal // i18n-ignore
        case "Invite link": return L10n.AddContact.linkInvite // i18n-ignore
        case "Temporary profile link": return L10n.AddContact.linkTemporaryProfile // i18n-ignore
        case "Telegram app link": return L10n.AddContact.linkTelegramApp // i18n-ignore
        case "Telegram link": return L10n.AddContact.linkTelegram // i18n-ignore
        case "This app-only link can't be opened from the browser.": return L10n.AddContact.noteAppOnly // i18n-ignore
        case "Group chat invite, not a person.": return L10n.AddContact.noteGroupChatInvite // i18n-ignore
        case "Opaque share link: it doesn't reveal the username.": return L10n.AddContact.noteOpaqueShare // i18n-ignore
        case "Links to a post, not a profile.": return L10n.AddContact.notePost // i18n-ignore
        case "Group invite, not a person.": return L10n.AddContact.noteGroupInvite // i18n-ignore
        case "Contains no phone number. It stops working if they reset their WhatsApp QR code.": return L10n.AddContact.noteWhatsappQr // i18n-ignore
        case "Opaque business link: no phone number.": return L10n.AddContact.noteBusiness // i18n-ignore
        case "Links to a channel, not a person.": return L10n.AddContact.noteChannel // i18n-ignore
        case "Group link, not a person.": return L10n.AddContact.noteGroupLink // i18n-ignore
        case "Doesn't match Signal's https://signal.me/#… link format, so it's saved as a plain link.": return L10n.AddContact.noteSignalFormat // i18n-ignore
        case "Encrypted username link: it doesn't reveal the username or phone number. It stops working if they reset it.": return L10n.AddContact.noteSignalUsername // i18n-ignore
        case "Opaque Signal link.": return L10n.AddContact.noteSignalOpaque // i18n-ignore
        case "Group or channel invite, not a person.": return L10n.AddContact.noteTelegramInvite // i18n-ignore
        case "Temporary link: Telegram lets it expire, and it doesn't reveal the username.": return L10n.AddContact.noteTelegramTemporary // i18n-ignore
        case "Links to a message; saved as its sender's or channel's username.": return L10n.AddContact.noteTelegramMessage // i18n-ignore
        case "Very long text; saved as plain text.": return L10n.AddContact.noteLongText // i18n-ignore
        case "Signal has no public link for a typed username; search it in Signal.": return L10n.AddContact.noteSignalTyped // i18n-ignore
        default:
            let prefix = "Unsupported ", suffix = ": link; saved as text, not as a link." // i18n-ignore
            if text.hasPrefix(prefix), text.hasSuffix(suffix), text.count > prefix.count + suffix.count {
                let scheme = String(text.dropFirst(prefix.count).dropLast(suffix.count))
                return L10n.AddContact.noteUnsupported(scheme: scheme)
            }
            return text
        }
    }

    /// Detect the platform of scanned or pasted text. Returns nil for empty input.
    public static func parse(_ raw: String) -> ParsedContactLink? {
        let value = trimmed(raw)
        if value.isEmpty { return nil }
        if value.utf16.count > maxLength {
            return ParsedContactLink(platform: .text, kind: "text", raw: raw, href: nil, label: prefix(value, 60) + "…",
                                     note: "Very long text; saved as plain text.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        // Signal's app scheme (`sgnl://signal.me/…`) is read as its https link.
        let sgnl = value.lowercased().hasPrefix("sgnl://signal.me/") || value.lowercased().hasPrefix("sgnl://signal.me#")
        if let url = toURL(sgnl ? signalHTTPS(value) : value) {
            if let parsed = instagram(raw, url) ?? whatsapp(raw, url) ?? signal(raw, url) ?? telegram(raw, url) ?? socialProfile(raw, url) { return parsed }
            if safeSchemes.contains(url.protocolText) {
                let label: String
                if url.scheme == "tel" || url.scheme == "mailto" || url.scheme == "sms" {
                    label = url.path.removingPercentEncoding ?? url.path
                } else {
                    label = url.hostname + (url.path == "/" ? "" : url.path)
                }
                return ParsedContactLink(platform: .link, kind: url.scheme, raw: raw, href: url.href, label: label)
            }
            return ParsedContactLink(platform: .text, kind: "text", raw: raw, href: nil, label: prefix(value, 80),
                                     note: "Unsupported \(url.scheme): link; saved as text, not as a link.") // i18n-ignore: canonical text, shown through displayText(_:)
        }
        return ParsedContactLink(platform: .text, kind: "text", raw: raw, href: nil,
                                 label: value.count > 80 ? prefix(value, 80) + "…" : value)
    }

    /// Turn a typed handle or phone number into an account for the chosen platform.
    public static func typedAccount(_ platform: TypedPlatform, _ typed: String) -> TypedAccountResult {
        let value = trimmed(typed)
        let name = value.hasPrefix("@") ? String(value.dropFirst()) : value
        var compact = value.replacingOccurrences(of: "[\\s().-]", with: "", options: .regularExpression)
        if compact.hasPrefix("00") { compact = "+" + compact.dropFirst(2) }
        let phone = compact.hasPrefix("+") ? digitsToPhone(compact) : nil
        if value.isEmpty { return .error(L10n.AddContact.typedEmpty) }
        switch platform {
        case .bluesky:
            let url = matches(federatedDomain, name, ignoreCase: true) ? toURL("https://bsky.app/profile/\(name)") : toURL(value)
            if let url, let link = socialProfile(typed, url), link.platform == .bluesky { return .account(link) }
            return .error(L10n.AddContact.typedBluesky)
        case .mastodon:
            if let url = toURL(value) {
                if let link = socialProfile(typed, url), link.platform == .mastodon { return .account(link) }
            } else {
                let parts = name.split(separator: "@", omittingEmptySubsequences: false)
                if parts.count == 2, let link = mastodonProfile(typed, String(parts[0]), String(parts[1])) { return .account(link) }
            }
            return .error(L10n.AddContact.typedMastodon)
        case .instagram:
            guard matches(instagramUsername, name) else {
                return .error(L10n.AddContact.typedInstagram)
            }
            return .account(ParsedContactLink(platform: .instagram, kind: "profile", raw: typed, href: "https://www.instagram.com/\(name)/", label: "@\(name)", handle: name))
        case .telegram:
            if let phone {
                return .account(ParsedContactLink(platform: .telegram, kind: "phone", raw: typed, href: "https://t.me/\(phone)", label: phone, phone: phone))
            }
            guard matches(telegramUsername, name) else {
                return .error(L10n.AddContact.typedTelegram)
            }
            return .account(ParsedContactLink(platform: .telegram, kind: "profile", raw: typed, href: "https://t.me/\(name)", label: "@\(name)", handle: name))
        case .whatsapp:
            guard let phone else { return .error(L10n.AddContact.typedWhatsapp) }
            return .account(ParsedContactLink(platform: .whatsapp, kind: "phone", raw: typed, href: "https://wa.me/\(phone.dropFirst())", label: phone, phone: phone))
        case .signal:
            if let phone {
                return .account(ParsedContactLink(platform: .signal, kind: "phone", raw: typed, href: "https://signal.me/#p/\(phone)", label: phone, phone: phone))
            }
            guard matches("^[A-Za-z_][A-Za-z0-9_]{2,31}\\.[0-9]{2,9}$", name) else {
                return .error(L10n.AddContact.typedSignal)
            }
            return .account(ParsedContactLink(platform: .signal, kind: "username", raw: typed, href: nil, label: name, handle: name,
                                              note: "Signal has no public link for a typed username; search it in Signal.")) // i18n-ignore: canonical text, shown through displayText(_:)
        }
    }

    /// True when the text looks like a handle or number someone typed rather than a link.
    public static func looksTyped(_ text: String) -> Bool {
        let value = trimmed(text)
        return !value.isEmpty && toURL(value) == nil && matches("^[@+]?[A-Za-z0-9_.\\s()-]{2,40}$", value)
    }

    /// Two accounts are the same person-link when their raw text or platform identity matches.
    public static func sameAccount(_ a: some ContactAccountIdentity, _ b: some ContactAccountIdentity) -> Bool {
        if trimmed(a.raw) == trimmed(b.raw) { return true }
        if a.platform != b.platform { return false }
        if let left = a.handle, !left.isEmpty, let right = b.handle, !right.isEmpty { return left.lowercased() == right.lowercased() }
        guard let phone = a.phone, !phone.isEmpty else { return false }
        return phone == b.phone
    }
}
