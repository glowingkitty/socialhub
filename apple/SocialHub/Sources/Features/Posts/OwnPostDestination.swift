// Web counterpart: frontend/src/lib/own-post-route.ts.
import Foundation

struct OwnPostDestination: Hashable {
    static let fixtureComment = Self(id: "my-workbench-update", comments: true)
    let id: String
    var comments = true

    init(id: String, comments: Bool = true) {
        self.id = id
        self.comments = comments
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
        let comments = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "comments" }?.value != "0"
        self.init(id: path[3], comments: comments)
    }
}
