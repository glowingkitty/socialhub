// Which name to show (owner request, 29 Nov 2026). The own profile shows the private name large
// with @username small below. Posts show the name their audience sees: met and close-friends
// posts the author's private name, public posts (and posts opened by share link) the public
// username, so strangers never see a private name.
//
// Web counterparts: frontend/src/lib/display-name.ts (usernameOf, privateNameOf, postAuthorName),
// frontend/src/lib/components/ProfileHeader.tsx (`data-profile-handle`)
import Foundation

public enum DisplayName {
    /// The public username without a leading "@".
    public static func username(_ handle: String?) -> String {
        guard let handle else { return "" }
        return handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
    }

    public static func username(_ person: Person) -> String { username(person.handle) }

    /// The private name, else the shown name.
    public static func privateName(name: String, privateName: String?) -> String {
        if let privateName, !privateName.isEmpty { return privateName }
        return name
    }

    public static func privateName(_ person: Person) -> String { privateName(name: person.name, privateName: person.privateName) }

    /// The author's name on a post, by who can see it (web `postAuthorName`).
    public static func postAuthor(name: String, handle: String?, privateName: String?, audience: String, sharedLink: Bool = false, own: Bool = false) -> String {
        if own && !sharedLink { return Self.privateName(name: name, privateName: privateName) }
        if audience == "public" || sharedLink {
            let user = username(handle)
            return user.isEmpty ? name : user
        }
        return Self.privateName(name: name, privateName: privateName)
    }

    public static func postAuthor(_ author: Person, post: Post, sharedLink: Bool = false, own: Bool = false) -> String {
        postAuthor(name: author.name, handle: author.handle, privateName: author.privateName, audience: post.audience, sharedLink: sharedLink, own: own)
    }

    /// The "@username" line under the own profile's name; nil when it would repeat the name.
    public static func ownHandleLine(name: String, handle: String?) -> String? {
        let user = username(handle)
        return user.isEmpty || user == name ? nil : "@" + user
    }
}
