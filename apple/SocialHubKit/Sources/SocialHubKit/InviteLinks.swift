// Personal invite links and the requests they bring (docs/specs/invite-links.md): the link
// format `<web>/i/<token>#f=<fingerprint>&n=<private name>` (build and parse), what a failed link
// means for the visitor, the "These people say you've met" cards (swipe decision, tilt, lean,
// wording), the demo's requesters, and the share screen's height-driven sizes. Pure logic; the
// app draws it (Features/People/RequestCardsView.swift, Features/Profile/ShareProfileScreen.swift,
// Features/Guest/InviteSheet.swift, Features/Privacy/ConnectionSettingsView.swift).
//
// Web counterparts: frontend/src/lib/invite-link.ts (parseInviteLink, inviteUrl),
// frontend/src/lib/components/InviteSheet.tsx (inviteError), RequestCards.tsx (DECIDE_PX, FLICK,
// MAX_TILT, viaText), ShareProfile.tsx + ShareProfile.css (--free, --qr, --portrait),
// frontend/src/lib/demo-requests.ts, frontend/src/lib/backend/fixtures.ts (demo invite link)
import Foundation

/// A received invite link: the token names the owner's current link (the server knows only its
/// hash); the fingerprint pins the owner's identity; the name is how they introduce themselves.
public struct InviteLink: Equatable, Hashable, Sendable {
    public var token: String
    public var fingerprint: String
    /// The owner's private name from the link (may be empty).
    public var name: String
    public var forContact: Bool
    public init(token: String, fingerprint: String, name: String, forContact: Bool = false) {
        self.token = token; self.fingerprint = fingerprint; self.name = name; self.forContact = forContact
    }
}

public enum InviteLinks {
    /// Links work for 7 days after they are made (shown in the share copy).
    public static let validDays = 7
    /// The longest name kept from a link (web `.slice(0, 60)`).
    public static let maxName = 60

    static let tokenCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
    static let hexCharacters = Set("0123456789abcdef")

    static func isToken(_ text: String) -> Bool { text.count == 43 && text.allSatisfy(tokenCharacters.contains) }
    static func isFingerprint(_ text: String) -> Bool { text.count == 64 && text.allSatisfy(hexCharacters.contains) }

    /// `/i/<43 base64url characters>` with an optional trailing slash, and a fragment with a
    /// 64-hex-digit `f`; nil otherwise (web `parseInviteLink`).
    public static func parse(path: String, fragment: String?) -> InviteLink? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 4, parts.last == "" { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "i", isToken(parts[2]) else { return nil }
        let fingerprint = value("f", in: fragment) ?? ""
        guard isFingerprint(fingerprint) else { return nil }
        return InviteLink(token: parts[2], fingerprint: fingerprint, name: cleanName(value("n", in: fragment) ?? ""), forContact: value("a", in: fragment) == "1")
    }

    /// An invite link the app opened (universal link, pasted or scanned): only the SocialHub
    /// web hosts (the same as post share links).
    public static func parse(_ url: URL) -> InviteLink? {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased(),
              ShareLinks.hosts.contains(host) else { return nil }
        // `URL.path` decodes; the token alphabet needs no decoding, so the raw path is fine.
        return parse(path: url.path, fragment: url.fragment)
    }

    public static func parse(_ text: String) -> InviteLink? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { parse($0) }
    }

    /// Control characters removed, trimmed, at most 60 characters.
    static func cleanName(_ name: String) -> String {
        let scalars = name.unicodeScalars.filter { !($0.value < 0x20 || $0.value == 0x7f) }
        let trimmed = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maxName))
    }

    /// `URLSearchParams(fragment).get(name)` ("+" is a space).
    static func value(_ name: String, in fragment: String?) -> String? {
        guard let fragment else { return nil }
        let text = fragment.hasPrefix("#") ? String(fragment.dropFirst()) : fragment
        for pair in text.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard WebURL.formDecode(String(parts[0])) == name else { continue }
            return parts.count > 1 ? WebURL.formDecode(String(parts[1])) : ""
        }
        return nil
    }

    /// `URLSearchParams.toString()` encoding: `A–Z a–z 0–9 * - . _` stay, a space is "+",
    /// everything else is percent-encoded UTF-8.
    public static func formEncode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2A, 0x2D, 0x2E, 0x5F: out.append(Character(UnicodeScalar(byte)))
            case 0x20: out.append("+")
            default: out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    /// The link to share (web `inviteUrl`): the name only when there is one.
    public static func url(_ link: InviteLink, origin: String) -> String {
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        var fragment = "f=" + formEncode(link.fingerprint)
        let name = link.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { fragment += "&n=" + formEncode(name) }
        if link.forContact { fragment += "&a=1" }
        return "\(base)/i/\(link.token)#\(fragment)"
    }

    // MARK: Fixture demo (web fixtures.ts `invites.link`)

    /// The demo's link origin (a reserved example domain: nothing opens it).
    public static let demoOrigin = "https://socialhub.example"

    /// The demo link of a version: `demo` + the version padded to 39 digits, a zero fingerprint.
    public static func demoLink(version: Int, name: String) -> InviteLink {
        let digits = String(version)
        let token = "demo" + String(repeating: "0", count: max(0, 39 - digits.count)) + digits
        return InviteLink(token: token, fingerprint: String(repeating: "0", count: 64), name: name)
    }

    // MARK: Copy

    /// The share sheet's message above the link.
    public static let shareText = "Let’s connect on SocialHub. Open this link to send me a request:"
    public static let shareTitle = "Connect on SocialHub"
    public static let copied = "Invite link copied. It works for 7 days, for anyone you send it to."
    public static let resetDone = "Invite link reset. The old link no longer works."
    public static let resetTitle = "Reset your invite link?"

    /// The reset confirmation's text; with the current link's expiry when known.
    public static func resetMessage(expiry: String?) -> String {
        let base = "The link you shared stops working right away. Requests people already sent stay in People."
        guard let expiry, !expiry.isEmpty else { return base + " Links work for 7 days." }
        return base + " Your current link works until \(expiry)."
    }

    /// What a failed link check or request means for the visitor (web `inviteError`); nil: the
    /// generic friendly error.
    public static func errorMessage(code: String, name: String) -> String? {
        if code.contains("invite_link_unavailable") {
            return "This invite link has expired or was reset. Ask \(name) for a new one, or scan their code when you meet."
        }
        if code.contains("own_invite_link") { return "This is your own invite link. Send it to people you’ve met." }
        if code.contains("verification_failed") || code.contains("identity_changed") {
            return "This link doesn’t match the person it names. Ask them to send it again."
        }
        if code.contains("rate_limited") { return "Too many requests right now. Try again later." }
        return nil
    }

    /// The invite sheet's lines for the owner's name (empty: "them" / "Someone").
    public struct SheetCopy: Equatable, Sendable {
        public var name: String
        public var title: String
        public init(linkName: String) {
            name = linkName.isEmpty ? "them" : linkName
            title = linkName.isEmpty ? "Someone" : linkName
        }
        public var invited: String { "\(title) invited you to connect" }
        public var signUp: String {
            "Sign up to send \(name) a connection request. \(name == "them" ? "They decide" : "\(name) decides") whether you’ve met."
        }
        public static let inPerson = "Without an account you can still connect in person: scan their code when you meet."
        public var ask: String {
            "Send \(name) a connection request? They’ll see your private name and photo, end-to-end encrypted, and decide whether you’ve met."
        }
        public var sent: String {
            "\(name == "them" ? "They’ll" : "\(name) will") see it in People. You’re connected once \(name == "them" ? "they" : name) confirms you’ve met."
        }
        public var connected: String { "You and \(name) are connected." }
    }
}

// MARK: Request cards

/// "These people say you've met": the card's drag (web RequestCards.tsx).
public enum RequestSwipe {
    /// How far (pt) a drag must go before letting go decides; a fast flick decides earlier.
    public static let decideDistance: Double = 96
    /// A flick: at least 30 pt at more than 0.6 pt per millisecond.
    public static let flickDistance: Double = 30
    public static let flickVelocity: Double = 0.6
    /// The largest tilt in degrees, and the tilt per point of offset.
    public static let maxTilt: Double = 14
    public static let tiltPerPoint: Double = 0.07
    /// The stamp shows past this offset.
    public static let leanDistance: Double = 40
    /// How far a decided card flies out.
    public static let exitOffset: Double = 520

    public enum Decision: String, Equatable, Sendable { case accept, reject }

    /// Letting go: accept (right), reject (left) or spring back (nil). `velocity` in pt/ms.
    public static func decide(distance: Double, velocity: Double) -> Decision? {
        if distance > decideDistance || (distance > flickDistance && velocity > flickVelocity) { return .accept }
        if distance < -decideDistance || (distance < -flickDistance && velocity < -flickVelocity) { return .reject }
        return nil
    }

    /// The card's rotation in degrees for an offset, at most ±14°.
    public static func tilt(offset: Double) -> Double {
        max(-maxTilt, min(maxTilt, offset * tiltPerPoint))
    }

    /// Which stamp shows while dragging.
    public static func lean(offset: Double) -> Decision? {
        offset > leanDistance ? .accept : offset < -leanDistance ? .reject : nil
    }
}

public enum RequestCopy {
    public static let title = "These people say you’ve met"

    /// How they asked: `qr`, `link`, or a direct request.
    public static func via(_ via: String?) -> String {
        switch via {
        case "qr": "Scanned your code"
        case "link": "Through your invite link"
        default: "Sent you a request"
        }
    }

    /// Under the card: the other requests waiting; nil when none.
    public static func more(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "1 more request" : "\(count) more requests"
    }

    /// The share screen's bottom circle while requests are pending.
    public static func pending(_ count: Int) -> String {
        count == 1 ? "1 person says you’ve met" : "\(count) people say you’ve met"
    }

    public static func rejected(_ name: String) -> String { "Rejected \(name). You can undo this in Settings." }
    public static func connected(_ name: String) -> String { "Connected with \(name)." }
    public static func acceptLabel(_ name: String) -> String { "We’ve met: accept \(name)" }
    public static func rejectLabel(_ name: String) -> String { "Reject \(name)" }
    public static func cardLabel(_ request: PendingRequest) -> String { "\(request.name) says you’ve met. \(via(request.via))." }
    public static func undoLabel(_ name: String) -> String { "Undo reject: \(name)" }
    public static func restored(_ name: String) -> String { "\(name) is back in your requests in People." }
    public static let rejectedNote = "They aren’t told. To them, the request still looks pending, and they can’t send another until you undo it."
}

/// The demo's connection requests (fixtures): a few fixture people "say you've met".
public enum DemoRequests {
    public static let requesters = ["amina", "sofia", "ellie"]

    static func view(_ person: Person) -> PendingRequest {
        let name = person.privateName.flatMap { $0.isEmpty ? nil : $0 } ?? ProfileInfo.firstName(person.name)
        return PendingRequest(id: "demo-request-\(person.id)", personId: person.id, name: name, avatar: person.avatar, via: "link")
    }

    /// Requests still open: not rejected and not connected.
    public static func pending(people: [Person], dismissed: [String]) -> [PendingRequest] {
        requesters.compactMap { id in
            guard !dismissed.contains(id), let person = people.first(where: { $0.id == id }), !person.connected else { return nil }
            return view(person)
        }
    }

    /// Requests rejected (silently): listed under Settings with Undo.
    public static func rejected(people: [Person], dismissed: [String]) -> [PendingRequest] {
        requesters.compactMap { id in
            guard dismissed.contains(id), let person = people.first(where: { $0.id == id }) else { return nil }
            return view(person)
        }
    }

    public static func personId(ofRequest id: String) -> String {
        id.hasPrefix("demo-request-") ? String(id.dropFirst("demo-request-".count)) : id
    }
}

// MARK: Email notifications

public struct EmailSettings: Equatable, Sendable {
    public var connectionRequests: Bool
    /// An Apple app is registered: pushes reach it, so no emails are sent.
    public var nativeApp: Bool
    /// "New message requests" (docs/specs/message-requests.md; default on).
    public var messageRequests: Bool
    public init(connectionRequests: Bool, nativeApp: Bool, messageRequests: Bool = true) {
        self.connectionRequests = connectionRequests; self.nativeApp = nativeApp; self.messageRequests = messageRequests
    }

    public init(_ json: JSONValue) {
        connectionRequests = json["connection_requests"].bool ?? true
        nativeApp = json["native_app"].bool ?? false
        messageRequests = json["message_requests"].bool ?? true
    }

    public var note: String {
        nativeApp
            ? "The SocialHub app on your iPhone, iPad or Mac notifies you, so no emails are sent."
            : "Sent only while no SocialHub app is installed on your devices. The email says “You have a new connection request” (or message request) and never who it is from."
    }
}

// MARK: Share screen sizes

/// The share screen fits its height without scrolling (web ShareProfile.css): the QR code and
/// the photo share what is left after the fixed parts.
public struct ShareLayout: Equatable, Sendable {
    /// Space above the column (the QR caption starts here).
    public var top: Double
    public var qr: Double
    public var portrait: Double
    /// Space kept free below the column (the pending circle when it shows).
    public var bottom: Double

    public static let qrRange: ClosedRange<Double> = 112...236
    public static let portraitRange: ClosedRange<Double> = 56...170
    /// Caption 18 + 10; portrait margin 16; name 8 + 31; status line 20.
    public static let caption: Double = 28
    public static let portraitGap: Double = 16
    public static let name: Double = 39
    public static let status: Double = 20
    /// The invite row: 13 margin + 40 pill.
    public static let inviteRow: Double = 53
    /// The demo's contact buttons and "Select what to share".
    public static let demoExtras: Double = 96

    public static func compute(height: Double, wide: Bool, canInvite: Bool, live: Bool, pending: Bool) -> ShareLayout {
        let top = wide ? min(51, max(40, height * 0.057)) : min(71, max(46, height * 0.087))
        let bottom: Double = pending ? (wide ? 100 : 86) : 12
        let free = height - top - caption - (canInvite ? inviteRow : 0) - portraitGap - name - status
            - (live ? 0 : demoExtras) - bottom
        func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(range.upperBound, max(range.lowerBound, value)) }
        return ShareLayout(top: top, qr: clamp(free * 0.55, qrRange), portrait: clamp(free * 0.38, portraitRange), bottom: bottom)
    }

    /// Everything the column needs, to check it fits.
    public func columnHeight(canInvite: Bool, live: Bool) -> Double {
        top + Self.caption + qr + (canInvite ? Self.inviteRow : 0) + Self.portraitGap + portrait + Self.name + Self.status
            + (live ? 0 : Self.demoExtras) + bottom
    }
}
