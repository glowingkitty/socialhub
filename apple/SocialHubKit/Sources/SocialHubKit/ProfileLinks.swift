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
        return "\(base)/u/\(ShareLinks.encodeComponent(id))#\(fragment)" // i18n-ignore: URL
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
            throw CoreError(json["detail"].string ?? "profile_link_\(status)") // i18n-ignore: error code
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
            return L10n.Profile.linkProblemUnavailable
        }
        if code.contains("own_profile_link") { return L10n.Profile.linkProblemOwn }
        if code.contains("verification_failed") || code.contains("identity_changed") {
            return L10n.Profile.linkProblemMismatch
        }
        if code.contains("profile_link_busy") { return L10n.Profile.linkProblemBusy }
        if code.contains("rate_limited") || code.contains("_429") || code.hasPrefix("429") {
            return L10n.Profile.linkProblemRateLimited
        }
        return L10n.Profile.linkProblemGeneric
    }

    /// The sheet's error stage (the link itself doesn't work) rather than a retry.
    public static func isFinal(_ code: String) -> Bool {
        code.contains("unavailable") || code.contains("own_profile") || code.contains("verification") || code.contains("identity_changed")
    }

    public static var shareText: String { L10n.Profile.shareText }
    public static let shareTitle = "SocialHub" // i18n-ignore: app name
    public static var copied: String { L10n.Profile.profileLinkCopied }
    public static var shareButton: String { L10n.Profile.shareProfileLink }
    public static var copyButton: String { L10n.Profile.copyProfileLink }
    public static var getSocialHub: String { L10n.Profile.getSocialHub }
    public static var newHere: String { L10n.Profile.newHereShort }

    /// The name sheet (web ProfileLinkPanel).
    public enum Sheet {
        public static func title(_ name: String) -> String { L10n.Profile.linkSheetTitle(name: name) }
        public static var note: String { L10n.Profile.linkSheetNote }
        public static func help(_ name: String) -> String {
            L10n.Profile.linkSheetHelp(name: name)
        }
        public static var consentError: String { L10n.Profile.linkSheetConsentError }
        public static var start: String { L10n.Profile.linkSheetStart }
        public static var starting: String { L10n.Profile.linkSheetStarting }
    }

    /// The top of a chat that started through a profile link (web LinkChatTop).
    public enum ChatTop {
        public static var ownerRest: String { L10n.Profile.linkChatOwnerRest }
        public static func owner(_ name: String) -> String { name + " " + ownerRest }
        public static var met: String { L10n.Profile.linkChatMet }
        public static func waiting(_ name: String) -> String { L10n.Profile.linkChatWaiting(name: name) }
        public static func metTitle(_ name: String) -> String { L10n.Profile.linkChatMetTitle(name: name) }
        public static func metBody(_ name: String) -> String {
            L10n.Profile.linkChatMetBody(name: name)
        }
        public static var metConfirm: String { L10n.Profile.linkChatMetConfirm }
        public static var sending: String { L10n.Profile.sending }
        public static var metFailed: String { L10n.Profile.linkChatMetFailed }
        public static func sent(_ name: String) -> String { L10n.Profile.linkChatSent(name: name) }
        public static var notNow: String { L10n.Profile.notNow }
        public static var guestTitle: String { L10n.Profile.guestTitle }
        public static var guestIntro: String { L10n.Profile.guestIntro }
        public static var guestSignup: String { L10n.Profile.guestSignup }
    }

    /// Settings → Privacy and security → Your profile link (web ProfileLinkSettings).
    public enum Settings {
        public static var title: String { L10n.Profile.linkSettingsTitle }
        public static var note: String { L10n.Profile.linkSettingsNote }
        public static var copy: String { L10n.Profile.copyLink }
        public static var reset: String { L10n.Profile.resetLink }
        public static var resetting: String { L10n.Profile.resetting }
        public static var copied: String { L10n.Profile.linkCopied }
        public static var resetDone: String { L10n.Profile.resetDone }
        public static var resetTitle: String { L10n.Profile.resetTitle }
        public static var resetBody: String { L10n.Profile.resetBody }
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
