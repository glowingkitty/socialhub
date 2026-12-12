// What a guest sees from the live server before signing up: public profiles and public posts
// (`GET /public/preview`) and the replies to a public post (`GET /public/posts/{id}/replies`).
// No account and no core: plain HTTPS reads of public data.
//
// Web counterparts: frontend/src/lib/pages/GuestBrowse.tsx (fetch, displayPerson),
// frontend/src/lib/pages/PeoplePage.tsx (publicProfiles filter), frontend/src/lib/pages/PostsPage.tsx
// (publicPosts filter, GuestPublicPost), frontend/src/lib/components/PostComments.tsx (public replies).
import Foundation

public struct PublicProfile: Codable, Hashable, Sendable {
    public var id: String
    public var username: String
    public var name: String
    public var city: String?
    /// Their public signing key: the generated avatar (docs/specs/generated-avatars.md).
    public var signingPublicKey: String?
    public var photoVersion: Int?
    enum CodingKeys: String, CodingKey { case id, username, name, city, signingPublicKey = "signing_public_key", photoVersion = "photo_version" }
    public init(id: String, username: String, name: String, city: String? = nil, signingPublicKey: String? = nil) {
        self.id = id; self.username = username; self.name = name; self.city = city; self.signingPublicKey = signingPublicKey
    }
}

public struct PublicPost: Codable, Hashable, Sendable {
    public var id: String
    public var username: String
    public var text: String
    public var createdAt: String
    public var editedAt: String?
    public var profilePinnedAt: String?
    public var poll: PostPollDefinition?
    /// The author's public signing key: their generated avatar.
    public var signingPublicKey: String?
    public var authorId: String?
    public var photoVersion: Int?
    public var location: Location?
    public var media: [LivePostMedia]?
    public var labels: [MediaLabel]?
    public var crosspostLinks: [PublicCrosspostLink]?

    public struct MediaLabel: Codable, Hashable, Sendable {
        public var index: Int
        public var ai: Bool?
    }

    public struct Location: Codable, Hashable, Sendable {
        public var precision: String
        public var label: String
        public var latitude: Int
        public var longitude: Int
        enum CodingKeys: String, CodingKey { case precision, label, latitude = "lat_e6", longitude = "lon_e6" }
        var postLocation: PostLocation {
            PostLocation(precision: precision, label: label, latitude: Double(latitude) / 1e6, longitude: Double(longitude) / 1e6)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, username, text, media, location, labels, poll
        case createdAt = "created_at", editedAt = "edited_at", signingPublicKey = "signing_public_key"
        case profilePinnedAt = "profile_pinned_at"
        case authorId = "author_id", photoVersion = "photo_version", crosspostLinks = "crosspost_links"
    }
    public init(id: String, username: String, text: String, createdAt: String, signingPublicKey: String? = nil) {
        self.id = id; self.username = username; self.text = text; self.createdAt = createdAt; self.signingPublicKey = signingPublicKey
    }
}

public struct PublicPreview: Codable, Hashable, Sendable {
    public var people: [PublicProfile]
    public var posts: [PublicPost]
    public init(people: [PublicProfile] = [], posts: [PublicPost] = []) { self.people = people; self.posts = posts }
}

public enum PublicPreviewAPI {
    /// Person ids of public profiles (web `public-preview:<id>`).
    public static let personPrefix = "public-preview:"
    /// Public post authors have their own route namespace, including when a guest has met them.
    public static let authorPrefix = "public-author:"

    public static func previewURL(api: URL) -> URL { api.appendingPathComponent("public/preview") }
    public static func repliesURL(api: URL, post id: String) -> URL {
        api.appendingPathComponent("public/posts").appendingPathComponent(id).appendingPathComponent("replies")
    }

    public static func photoURL(api: URL?, author id: String?, version: Int?) -> String {
        guard let api, let id, let version else { return "" }
        var parts = URLComponents(url: api.appendingPathComponent("people").appendingPathComponent(id).appendingPathComponent("profile-image"),
                                  resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "size", value: "thumb"), URLQueryItem(name: "v", value: String(version))]
        return parts?.url?.absoluteString ?? ""
    }

    public static func mediaURL(api: URL, post: String, index: Int, part: PostMediaPart) -> URL {
        api.appendingPathComponent("public/posts").appendingPathComponent(post)
            .appendingPathComponent("media").appendingPathComponent(String(index)).appendingPathComponent(part.rawValue)
    }

    public static func decodePreview(_ data: Data) throws -> PublicPreview {
        try JSONDecoder().decode(PublicPreview.self, from: data)
    }

    public static func decodeReplies(_ data: Data) throws -> [Comment] {
        struct Body: Decodable { var replies: [Comment] }
        return try JSONDecoder().decode(Body.self, from: data).replies
    }

    /// A public profile as a People card (web GuestBrowse `displayPerson`): never connected or
    /// followed, generated avatar.
    public static func person(_ profile: PublicProfile) -> Person { person(profile, api: nil) }

    public static func person(_ profile: PublicProfile, api: URL?) -> Person {
        IdentityKeys.shared.remember(personPrefix + profile.id, profile.signingPublicKey)
        return Person(id: personPrefix + profile.id, name: profile.name, handle: profile.username,
               location: profile.city ?? "", tagline: "", about: "", avatar: photoURL(api: api, author: profile.id, version: profile.photoVersion), cover: "",
               connected: false, following: false, mutual: 0, interests: [],
               currentCity: nil, homeCity: nil, country: nil, closeFriend: false,
               privateName: nil, contacts: nil, homeAddress: nil, meetingPlace: nil)
    }

    /// The author of a public post, shown with the username as name (web PostsPage `author`).
    public static func author(username: String, accountId: String? = nil) -> Person {
        Person(id: authorPrefix + (accountId ?? username), name: username, handle: username, location: "", tagline: "",
               about: "", avatar: "", cover: "", connected: false, following: false, mutual: 0, interests: [],
               currentCity: nil, homeCity: nil, country: nil, closeFriend: false,
               privateName: nil, contacts: nil, homeAddress: nil, meetingPlace: nil)
    }

    /// A public post as a post card (no media, no likes; comments load from the server).
    public static func post(_ item: PublicPost) -> Post {
        let authorId = authorPrefix + (item.authorId ?? item.username)
        IdentityKeys.shared.remember(authorId, item.signingPublicKey)
        var post = Post(id: item.id, authorId: authorId, text: item.text,
                        time: item.createdAt, audience: "public", image: nil, imageAlt: nil, video: nil,
                        mediaLayout: nil, ai: nil, liked: false, likes: 0, comments: [], location: item.location?.postLocation)
        let labels = Set((item.labels ?? []).filter { $0.ai == true }.map(\.index))
        let aiMedia = (item.media ?? []).enumerated().compactMap { labels.contains($0.element.index) ? $0.offset : nil }
        if !aiMedia.isEmpty { post.ai = true; post.aiMedia = aiMedia }
        post.mediaCount = item.media?.count
        post.crosspostLinks = item.crosspostLinks
        post.createdAt = LivePosts.date(item.createdAt)
        post.editedAt = item.editedAt.flatMap(SharedFormatters.parseISO)
        post.profilePinnedAt = item.profilePinnedAt.flatMap(SharedFormatters.parseISO)
        post.poll = item.poll
        return post
    }

    public static func isPublicAuthor(_ id: String) -> Bool { id.hasPrefix(authorPrefix) }

    /// Public profiles shown for the People filters (web PeoplePage `publicProfiles`): only for
    /// All and Discover without interest chips, matching the search by name or city.
    public static func profiles(_ preview: PublicPreview, filter: CircleFilter, interests: [String], search: String, api: URL? = nil) -> [Person] {
        guard filter == .all || filter == .discover, interests.isEmpty else { return [] }
        return preview.people.map { person($0, api: api) }.filter { SearchText.matches(search, $0.name, $0.location) }
    }

    /// Public posts shown for the Posts filters (web PostsPage `publicPosts`): the All or Discover
    /// filter with All or Public visibility, matching the search by username or text.
    public static func posts(_ preview: PublicPreview, filterAll: Bool, visibilityAllOrPublic: Bool, search: String) -> [PublicPost] {
        guard filterAll, visibilityAllOrPublic else { return [] }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return preview.posts.filter { query.isEmpty || "\($0.username) \($0.text) \($0.location?.label ?? "")".lowercased().contains(query) }
    }
}
