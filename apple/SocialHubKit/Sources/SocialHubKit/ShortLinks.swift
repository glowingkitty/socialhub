// Short share links for spaces, events, posts and profiles (web counterpart: the shared share
// sheet in frontend/src/lib/components, short-link helper beside share-link.ts).
//
// Server contract: `POST /short-links {kind, id}` (signed in) -> `{code}`; `GET /short-links/{code}`
// (public) -> `{kind, id}`. The link is `<origin>/s/<code>`; a code is 3...15 characters of
// `a-z 0-9 -`. The older private-post links `/s/<token>#k=<key>` carry 16...64 character tokens
// (`ShareLinks`), so the two never overlap, and the long `?panel=<kind>:<id>` links keep working.
import Foundation

public enum ShortLinkKind: String, CaseIterable, Sendable {
    case space, event, post, profile
}

public struct ShortLinkTarget: Equatable, Hashable, Sendable {
    public var kind: ShortLinkKind
    public var id: String
    public init(kind: ShortLinkKind, id: String) { self.kind = kind; self.id = id }
}

public enum ShortLinks {
    public static let codeLengths = 3...15

    /// `a-z 0-9 -`, 3 to 15 characters.
    public static func isCode(_ text: String) -> Bool {
        guard codeLengths.contains(text.count) else { return false }
        return text.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// The code of a `/s/<code>` path (a trailing slash is allowed); nil for anything else,
    /// including the long private-post tokens.
    public static func code(inPath path: String) -> String? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" && parts.count == 4 { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "s", isCode(parts[2]) else { return nil }
        return parts[2]
    }

    /// The code in a URL the app opened (same hosts as the other share links).
    public static func code(_ url: URL) -> String? {
        guard url.scheme == "https" || url.scheme == "http", url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), ShareLinks.hosts.contains(host) else { return nil }
        return code(inPath: url.path)
    }

    public static func code(_ text: String) -> String? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { code($0) }
    }

    /// `<origin>/s/<code>`.
    public static func url(origin: String, code: String) -> String {
        ShareLinks.url(origin: origin, path: "/s/\(code)", key: nil) // i18n-ignore: URL
    }

    /// The link as shown and typed: without `https://`.
    public static func display(_ link: String) -> String {
        for prefix in ["https://", "http://"] where link.hasPrefix(prefix) { return String(link.dropFirst(prefix.count)) }
        return link
    }

    /// The code in a create answer `{code}`; nil when it is missing or malformed.
    public static func code(created json: JSONValue) -> String? {
        json["code"].string.flatMap { isCode($0) ? $0 : nil }
    }

    /// What a resolve answer `{kind, id}` points at.
    public static func target(resolved json: JSONValue) -> ShortLinkTarget? {
        guard let kind = json["kind"].string.flatMap(ShortLinkKind.init(rawValue:)), let id = json["id"].text else { return nil }
        return ShortLinkTarget(kind: kind, id: id)
    }

    /// `<api>/short-links/<code>`.
    public static func resolveURL(api: URL, code: String) -> URL {
        api.appendingPathComponent("short-links").appendingPathComponent(code) // i18n-ignore: URL
    }

    // MARK: Fixture demo

    /// A fixed code for a demo item (there is no server to issue one): 8 characters of
    /// `a-z 0-9`, the same every time (FNV-1a over `<kind>:<id>`).
    public static func demoCode(kind: ShortLinkKind, id: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(kind.rawValue):\(id)".utf8 { // i18n-ignore: id
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        var out = ""
        for _ in 0..<8 {
            out.append(digits[Int(hash % 36)])
            hash /= 36
        }
        return out
    }

    /// The demo item a code names, among the items the demo knows.
    public static func demoMatch(code: String, candidates: [ShortLinkTarget]) -> ShortLinkTarget? {
        candidates.first { demoCode(kind: $0.kind, id: $0.id) == code }
    }
}

/// Makes short codes for items. The demo backend returns fixed codes; the live session asks the
/// server (`LiveSession.shortLinkCode`).
@MainActor
public protocol ShortLinksBackend: AnyObject {
    func shortLinkCode(kind: ShortLinkKind, id: String) throws -> String
}

extension FixtureBackend: ShortLinksBackend {
    public var shortLinks: ShortLinksBackend { self }
    public func shortLinkCode(kind: ShortLinkKind, id: String) throws -> String {
        ShortLinks.demoCode(kind: kind, id: id)
    }
}

extension LiveSession {
    /// `POST /short-links {kind, id}` through the core's `short_link_create` operation.
    public func shortLinkCode(kind: ShortLinkKind, id: String) async throws -> String {
        let result = try await call("short_link_create", ["kind": .string(kind.rawValue), "id": .string(id)])
        guard let code = ShortLinks.code(created: result) else { throw CoreError("invalid_short_link") }
        return code
    }
}

extension PublicProfileShare {
    /// The id a profile short link stores: the same account id (demo `~<id>`) the `/u/…` link carries.
    public static func shortLinkId(_ personId: String) -> String {
        guard let last = url(personId, origin: "https://x.invalid").split(separator: "/").last,
              let raw = String(last).removingPercentEncoding else { return personId }
        return raw
    }

    /// The person a stored profile short-link id names.
    public static func personId(shortLinkId id: String) -> String? {
        personId(path: "/u/" + ShareLinks.encodeComponent(id)) // i18n-ignore: URL
    }
}
