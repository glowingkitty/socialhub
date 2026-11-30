// Web counterpart: frontend/src/lib/own-post-route.ts.
import Foundation

struct OwnPostDestination: Hashable {
    static let fixtureComment = Self(id: "my-workbench-update", comments: true)
    let id: String
    var comments = true
    /// Opened from a hidden-post notice (`?notice=<id>`): the post is pinned on top with the next
    /// step and Appeal, and the notice is marked seen (docs/specs/posting.md "Strikes").
    var notice: String?

    init(id: String, comments: Bool = true, notice: String? = nil) {
        self.id = id
        self.comments = comments
        self.notice = notice
    }

    init?(url: URL) {
        let path: [String]
        switch (url.scheme, url.host) {
        case ("socialhub", "profile"):
            path = ["profile"] + Array(url.pathComponents.dropFirst())
        case ("https", "socialhub-ui-demo.vercel.app"):
            path = Array(url.pathComponents.dropFirst())
        default:
            return nil
        }
        guard path.count == 4, Array(path.prefix(3)) == ["profile", "own", "posts"],
              !path[3].isEmpty else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let comments = items.first { $0.name == "comments" }?.value != "0"
        self.init(id: path[3], comments: comments, notice: items.first { $0.name == "notice" }?.value)
    }
}
