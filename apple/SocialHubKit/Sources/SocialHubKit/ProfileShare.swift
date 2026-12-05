// Share a profile (owner, 5 Dec 2026): on the profile of a signed-up SocialHub user with a PUBLIC
// profile, Share (left of Message) gives a link and a QR code to that public profile, and the
// system share sheet. The link carries only the account id: never keys, private data or the
// in-person "we've met" QR token. Anyone opening it sees the public profile and can send a
// message request if that person allows them. Profiles without a public profile, guests and
// manually saved contacts have no Share.
//
// `/u/<account id>`; demo people (no account) use `/u/~<id>`.
//
// Web counterparts: frontend/src/lib/profile-share.ts (canShareProfile, profileShareUrl),
// frontend/src/lib/profile-share-route.ts (profileSharePath)
import Foundation

public enum PublicProfileShare {
    /// Whether this person's profile can be shared: a SocialHub user with a public profile.
    public static func canShare(_ person: Person?, viewerIsGuest: Bool = false) -> Bool {
        guard let person, !viewerIsGuest, person.dummy != true, person.id != "me" else { return false }
        if person.id.hasPrefix(LiveMirror.personPrefix) || person.id.hasPrefix(PublicPreviewAPI.personPrefix) {
            return person.publicDirectory == true
        }
        // Demo: the sample SocialHub users (saved contacts are never shared).
        return !person.handle.isEmpty && !person.id.hasPrefix("contact")
    }

    /// The public link: `<origin>/u/<account id>` (demo people `/u/~<id>`).
    public static func url(_ personId: String, origin: String) -> String {
        let id: String
        if personId.hasPrefix(LiveMirror.personPrefix) || personId.hasPrefix(PublicPreviewAPI.personPrefix) {
            id = PublicDirectory.accountId(personId)
        } else {
            id = "~" + personId
        }
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        return "\(base)/u/\(ShareLinks.encodeComponent(id))"
    }

    /// The person id a `/u/…` path names (`acct:<id>`, or a demo person's id), or nil.
    public static func personId(path: String) -> String? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" && parts.count == 4 { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "u", !parts[2].isEmpty,
              let raw = parts[2].removingPercentEncoding, !raw.isEmpty, raw.count <= 128 else { return nil }
        return raw.hasPrefix("~") ? String(raw.dropFirst()) : LiveMirror.personPrefix + raw
    }

    /// The person a profile link the app opened names (SocialHub hosts only).
    public static func personId(_ url: URL) -> String? {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased(),
              ShareLinks.hosts.contains(host) else { return nil }
        return personId(path: url.path)
    }

    public static func title(_ first: String) -> String { "Share \(first)’s profile" }
    public static func note(_ first: String) -> String {
        "The link opens \(first)’s public profile. Anyone can see it there and send a message request if \(first) allows it."
    }
    public static let missing = "This profile isn’t available."
}
