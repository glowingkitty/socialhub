// Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026).
//
// `/u/<account id>#c=<code>&f=<fingerprint>`: someone's public profile with their one stable secret
// code. Anyone holding it, guests and people without any account included, sees the public profile
// straight away (no sign-up wall) and can message them at once: the chat arrives in the owner's
// Chats as a normal chat "via your profile link". The fragment carries the code and the owner's
// identity fingerprint (the opener's device checks the server's answer against it). Links shared
// before (`/i/<code>#f=…&n=…`, without `a=1`) lead to the same profile. Without the code only
// signed-up accounts can send a quiet message request.
//
// Here: the parser and URL, the inspect request (no session needed), the copy, and the live ops
// (`profile_link`, `profile_link_chat`, `profile_link_met`), all run in the shared Rust core.
//
// Web counterparts: frontend/src/lib/profile-link.ts, frontend/src/lib/backend/real.ts
// (`profileLinks`), frontend/src/lib/components/LinkChatTop.tsx, ProfileLinkPanel.tsx,
// ProfileLinkSettings.tsx
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ProfileLink: Equatable, Hashable, Sendable {
    /// The owner's account id (from `/u/<id>`); old `/i/` links have none until opened.
    public var ownerId: String?
    public var code: String
    /// The owner's identity fingerprint; may be empty (then the server's answer is trusted).
    public var fingerprint: String
    public init(ownerId: String?, code: String, fingerprint: String) {
        self.ownerId = ownerId; self.code = code; self.fingerprint = fingerprint
    }

    /// Whether this link belongs to the person shown (`acct:<id>` signed in, `public-preview:<id>`
    /// for guests; web `linkFor`).
    public func belongs(to personId: String) -> Bool {
        guard let ownerId, personId.hasPrefix(LiveMirror.personPrefix) || personId.hasPrefix(PublicPreviewAPI.personPrefix) else { return false }
        return PublicDirectory.accountId(personId) == ownerId
    }
}

/// What the server says about a link (`POST /profile-links/inspect`).
public struct OpenedProfileLink: Equatable, Sendable {
    public var ownerId: String
    /// The link is the viewer's own (signed in only).
    public var own: Bool
    public var profile: DirectoryPerson?
    public init(ownerId: String, own: Bool, profile: DirectoryPerson?) {
        self.ownerId = ownerId; self.own = own; self.profile = profile
    }
}

public enum ProfileLinks {
    static let ownerCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    static func isOwner(_ text: String) -> Bool {
        (1...64).contains(text.count) && text.allSatisfy(ownerCharacters.contains)
    }

    public static func parse(path: String, fragment: String?) -> ProfileLink? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 4, parts.last == "" { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty else { return nil }
        let raw = InviteLinks.value("f", in: fragment) ?? ""
        let fingerprint = InviteLinks.isFingerprint(raw) ? raw : ""
        if parts[1] == "u", isOwner(parts[2]) {
            let code = InviteLinks.value("c", in: fragment) ?? ""
            return InviteLinks.isToken(code) ? ProfileLink(ownerId: parts[2], code: code, fingerprint: fingerprint) : nil
        }
        if parts[1] == "i", InviteLinks.isToken(parts[2]), InviteLinks.value("a", in: fragment) != "1" {
            return ProfileLink(ownerId: nil, code: parts[2], fingerprint: fingerprint)
        }
        return nil
    }

    public static func parse(_ url: URL) -> ProfileLink? {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased(),
              ShareLinks.hosts.contains(host) else { return nil }
        return parse(path: url.path, fragment: url.fragment)
    }

    public static func parse(_ text: String) -> ProfileLink? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { parse($0) }
    }

    /// `<origin>/u/<id>#c=<code>&f=<fingerprint>` (web `profileLinkUrl`).
    public static func url(id: String, code: String, fingerprint: String, origin: String) -> String {
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        var fragment = "c=" + InviteLinks.formEncode(code)
        if !fingerprint.isEmpty { fragment += "&f=" + InviteLinks.formEncode(fingerprint) }
        return "\(base)/u/\(ShareLinks.encodeComponent(id))#\(fragment)"
    }

    /// The demo's own link (web fixtures.ts `profileLinks`).
    public static func demoURL(version: Int) -> String {
        let digits = String(version)
        let code = "demo" + String(repeating: "0", count: max(0, 39 - digits.count)) + digits
        return url(id: "~me", code: code, fingerprint: "", origin: InviteLinks.demoOrigin)
    }

    // MARK: Inspect (no session)

    /// `POST <api>/profile-links/inspect` with the code in the body only (never in a URL).
    public static func inspectRequest(api: URL, link: ProfileLink) -> URLRequest {
        var request = URLRequest(url: api.appendingPathComponent("profile-links").appendingPathComponent("inspect"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var body: [String: JSONValue] = ["token": .string(link.code)]
        if let owner = link.ownerId { body["owner_id"] = .string(owner) }
        request.httpBody = try? JSONEncoder().encode(JSONValue.object(body))
        return request
    }

    /// The server's answer, or the error code it gave (`profile_link_unavailable`, `…_404`).
    public static func decodeInspect(_ data: Data, status: Int) throws -> OpenedProfileLink {
        let json = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
        guard (200..<300).contains(status) else {
            throw CoreError(json["detail"].string ?? "profile_link_\(status)")
        }
        var profile: DirectoryPerson?
        if !json["profile"].isNull, let raw = try? JSONEncoder().encode(json["profile"]) {
            profile = try? PublicDirectory.decodePerson(raw)
        }
        return OpenedProfileLink(ownerId: json["owner_id"].text ?? "", own: json["own"].bool ?? false, profile: profile)
    }

    // MARK: Copy

    /// What a link that can't be used means for the visitor (web `profileLinkProblem`).
    public static func problem(_ code: String) -> String {
        if code.contains("profile_link_unavailable") || code.contains("_404") || code.hasPrefix("404") {
            return "This link doesn’t work anymore. Ask them for their current profile link."
        }
        if code.contains("own_profile_link") { return "This is your own profile link. Share it with people you want to hear from." }
        if code.contains("verification_failed") || code.contains("identity_changed") {
            return "This link doesn’t match the person it names. Ask them to send it again."
        }
        if code.contains("profile_link_busy") { return "They’re getting a lot of new messages right now. Try again later." }
        if code.contains("rate_limited") || code.contains("_429") || code.hasPrefix("429") {
            return "Too many new chats right now. Try again later."
        }
        return "Couldn’t open this profile link. Try again."
    }

    /// The sheet's error stage (the link itself doesn't work) rather than a retry.
    public static func isFinal(_ code: String) -> Bool {
        code.contains("unavailable") || code.contains("own_profile") || code.contains("verification") || code.contains("identity_changed")
    }

    public static let shareText = "Message me on SocialHub:"
    public static let shareTitle = "SocialHub"
    public static let copied = "Profile link copied. Anyone you send it to can message you."
    public static let shareButton = "Share profile link"
    public static let copyButton = "Copy profile link"
    public static let getSocialHub = "Get SocialHub"
    public static let newHere = "New here?"

    /// The name sheet (web ProfileLinkPanel).
    public enum Sheet {
        public static func title(_ name: String) -> String { "Message \(name)" }
        public static let note = "End-to-end encrypted · No account needed"
        public static func help(_ name: String) -> String {
            "How \(name) sees you. End-to-end encrypted; it stays on this device until you create an account."
        }
        public static let consentError = "Accept the Terms of Use and the Privacy Policy to start the chat."
        public static let start = "Start chat"
        public static let starting = "Starting…"
    }

    /// The top of a chat that started through a profile link (web LinkChatTop).
    public enum ChatTop {
        public static let ownerRest = "wrote via your profile link. You haven’t met in person."
        public static func owner(_ name: String) -> String { "\(name) \(ownerRest)" }
        public static let met = "We’ve met in person"
        public static func waiting(_ name: String) -> String { "Waiting for \(name) to confirm" }
        public static func metTitle(_ name: String) -> String { "Met \(name) in person?" }
        public static func metBody(_ name: String) -> String {
            "Only if you really have. \(name) gets a request to confirm. Once they do, you’re connected and see each other’s private profiles."
        }
        public static let metConfirm = "Yes, we’ve met"
        public static let sending = "Sending…"
        public static let metFailed = "Couldn’t send it. Try again."
        public static func sent(_ name: String) -> String { "Request sent. Waiting for \(name) to confirm." }
        public static let notNow = "Not now"
        public static let guestTitle = "This is SocialHub"
        public static let guestIntro = "A private social network for the people you’ve met in person. Your chats are end-to-end encrypted."
        public static let guestSignup = "Sign up to keep your chats on all your devices, post, and use everything else. This chat comes with you."
    }

    /// Settings → Privacy and security → Your profile link (web ProfileLinkSettings).
    public enum Settings {
        public static let title = "Your profile link"
        public static let note = "Anyone you send it to can open your public profile and message you, also without an account. It doesn’t expire. Reset it if it reached people it shouldn’t have."
        public static let copy = "Copy link"
        public static let reset = "Reset link"
        public static let resetting = "Resetting…"
        public static let copied = "Profile link copied."
        public static let resetDone = "Profile link reset. Links you shared before no longer work."
        public static let resetTitle = "Reset your profile link?"
        public static let resetBody = "Links you shared before stop working right away. Chats that already started stay; block someone to stop them."
    }
}

extension LiveSession {
    /// Accounts have a profile link; guests share their in-person code only.
    public var profileLinksAvailable: Bool { isSignedIn }

    /// Your link (made on first use). `reset` gives a new code: old links stop working at once.
    public func profileLink(reset: Bool = false, origin: String = ShareLinks.liveOrigin) async throws -> String {
        let result = try await call("profile_link", ["reset": .bool(reset)])
        guard let id = result["id"].text, let code = result["code"].text else { throw CoreError("invalid_profile_link") }
        return ProfileLinks.url(id: id, code: code, fingerprint: result["fingerprint"].text ?? "", origin: origin)
    }

    /// Starts (or reopens) the chat with a link's owner and returns its id. Without an identity
    /// the device gets a guest identity first (the name sheet already asked for name and consent).
    public func profileLinkChat(_ link: ProfileLink, personId: String) async throws -> String {
        try await connectDevice(.chat)
        let owner = link.ownerId ?? PublicDirectory.accountId(personId)
        let member = LiveMirror.personPrefix + owner
        let existing = chats.first { $0.group == nil && $0.personIds == [member] }?.id ?? ""
        let started = try await call("profile_link_chat", ["code": .string(link.code), "owner_id": .string(owner),
                                                           "fingerprint": .string(link.fingerprint),
                                                           "existing": .string(existing)])
        guard let chatId = started["chat_id"].text else { throw CoreError("404: profile_link_unavailable") }
        let info = try await call("group_info", ["id": .string(chatId)])
        await applyChat(chatId, info)
        onChange?()
        return chatId
    }

    /// "We’ve met in person" in a chat that came through your link: the normal met request. They
    /// confirm it like any request ("From your chat"); only then are you connected and see each
    /// other’s private profiles. A link chat never shares the private profile by itself.
    public func profileLinkMet(_ personId: String) async throws {
        try await call("profile_link_met", ["peer_id": .string(PublicDirectory.accountId(personId))])
    }
}
