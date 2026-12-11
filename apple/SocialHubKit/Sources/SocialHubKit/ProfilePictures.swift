// Profile picture likes, replies and history (docs/specs/profile-picture-history.md): the
// pictures a viewer may see (`profile_pictures`), who liked one (`profile_picture_likes`), a
// chat message's reference to a picture (`picture_reply`), the per-picture visibility of past
// pictures and the full-screen viewer's carousel. Exact copy shared with the web.
//
// Web counterparts: frontend/src/lib/components/ProfilePictureCarousel.tsx, PictureLikes.tsx,
// the composer's picture quote, frontend/src/lib/backend/real.ts (profile pictures).
import Foundation

/// Who sees a past picture (owner only): Only me (default), People I’ve met, Everyone.
public enum ProfilePictureVisibility: String, CaseIterable, Sendable {
    case owner, met, everyone

    public var label: String {
        switch self {
        case .owner: L10n.Pictures.visibilityOwner
        case .met: L10n.Pictures.visibilityMet
        case .everyone: L10n.Pictures.visibilityEveryone
        }
    }
}

/// One picture of `profile_pictures`: the current private and public ones and past ones.
public struct ProfilePicture: Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ProfileImageKind
    public var current: Bool
    /// End-to-end encrypted (a private picture, current or past, not revealed).
    public var encrypted: Bool
    public var sizes: Int
    public var ai: Bool
    public var setAt: Date
    public var retiredAt: Date?
    public var likes: Int
    public var liked: Bool
    /// Only for the owner's own pictures.
    public var visibility: ProfilePictureVisibility?

    public init(id: String, kind: ProfileImageKind, current: Bool, encrypted: Bool = false, sizes: Int = 3, ai: Bool = false,
                setAt: Date, retiredAt: Date? = nil, likes: Int = 0, liked: Bool = false,
                visibility: ProfilePictureVisibility? = nil) {
        self.id = id; self.kind = kind; self.current = current; self.encrypted = encrypted; self.sizes = sizes
        self.ai = ai; self.setAt = setAt; self.retiredAt = retiredAt; self.likes = likes; self.liked = liked
        self.visibility = visibility
    }

    /// One entry of the core's list; nil without an id or a known kind.
    public init?(wire: JSONValue) {
        guard let id = wire["id"].text, let kind = wire["kind"].string.flatMap(ProfileImageKind.init(rawValue:)) else { return nil }
        let current = wire["current"].bool ?? false
        self.init(id: id, kind: kind, current: current, encrypted: wire["encrypted"].bool ?? false,
                  sizes: wire["sizes"].int ?? 3, ai: wire["ai"].bool ?? false,
                  setAt: Date(timeIntervalSince1970: (wire["set_at"].double ?? 0) / 1000),
                  retiredAt: wire["retired_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) },
                  likes: max(0, wire["likes"].int ?? 0), liked: wire["liked"].bool ?? false,
                  visibility: wire["visibility"].string.flatMap(ProfilePictureVisibility.init(rawValue:)))
    }

    /// `{"pictures":[…]}` in the core's order (current private, current public, past newest first).
    public static func list(_ json: JSONValue) -> [ProfilePicture] {
        (json["pictures"].array ?? []).compactMap(ProfilePicture.init(wire:))
    }

    public var past: Bool { !current }

    /// The `profile_image` kind for this picture's bytes.
    public var imageKind: String { "picture:\(id)" }
}

/// One person who liked a picture (`profile_picture_likes`, owner only), newest first.
public struct ProfilePictureLike: Equatable, Identifiable, Sendable {
    public var accountId: String
    public var username: String
    public var at: Date
    public var id: String { accountId }

    public init(accountId: String, username: String, at: Date) {
        self.accountId = accountId; self.username = username; self.at = at
    }

    public init?(wire: JSONValue) {
        guard let account = wire["account_id"].text else { return nil }
        self.init(accountId: account, username: wire["username"].string ?? "",
                  at: Date(timeIntervalSince1970: (wire["at"].double ?? 0) / 1000))
    }

    public static func list(_ json: JSONValue) -> [ProfilePictureLike] {
        (json["likes"].array ?? []).compactMap(ProfilePictureLike.init(wire:))
    }
}

/// A chat message's reference to a profile picture (`picture_reply`): the owner's account id and
/// the picture id, never the picture itself.
public struct PictureReply: Codable, Hashable, Sendable {
    public var owner: String
    public var picture: String

    public init(owner: String, picture: String) { self.owner = owner; self.picture = picture }

    /// Same rule as the core (`picture_reference`): ids of 1–64 letters, digits, "-" or "_".
    public init?(wire: JSONValue) {
        guard let owner = wire["owner"].text, let picture = wire["picture"].text,
              Self.valid(owner), Self.valid(picture) else { return nil }
        self.init(owner: owner, picture: picture)
    }

    static func valid(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" || $0 == "_" }
    }

    public var wire: JSONValue { ["owner": .string(owner), "picture": .string(picture)] }
}

/// The viewer's and the own sheet's exact copy (web ProfilePictureCarousel / PictureLikes).
public enum ProfilePictureCopy {
    public static var like: String { L10n.Pictures.like }
    public static var unlike: String { L10n.Pictures.unlike }
    /// The reply button's accessibility label; `replyTitle` is its visible word.
    public static var reply: String { L10n.Pictures.replyA11y }
    public static var replyTitle: String { L10n.Pictures.reply }
    public static var delete: String { L10n.Pictures.deleteA11y }
    public static var deleteTitle: String { L10n.Pictures.delete }
    public static var deleted: String { L10n.Pictures.deleted }
    public static var previous: String { L10n.Pictures.previous }
    public static var next: String { L10n.Pictures.next }
    public static var likedBy: String { L10n.Pictures.likedBy }
    public static var noLikes: String { L10n.Pictures.noLikes }
    public static var close: String { L10n.Common.close }
    public static var revealing: String { L10n.Pictures.revealing }
    public static var unavailable: String { L10n.Pictures.unavailable }
    public static var repliedToYours: String { L10n.Pictures.repliedToYours }
    public static var dropReply: String { L10n.Pictures.removeQuote }
    /// The Past tab after the last past picture was deleted (web: the same line).
    public static var noPast: String { L10n.Pictures.noPast }
    public static var visibilityLabel: String { L10n.Pictures.whoCanSee }
    public static var changeFailed: String { L10n.Pictures.changeFailed }
    public static var profilePicture: String { L10n.Pictures.profilePicture }
    public static var pastPicture: String { L10n.Pictures.pastA11y }
    public static var someone: String { L10n.Pictures.someone }

    /// The tab of past pictures, with the count: "Past (3)".
    public static func pastTab(_ count: Int) -> String { L10n.Pictures.pastTab(count: L10nFormat.number(count)) }

    /// "2 of 5" (nothing for a single picture).
    public static func position(_ index: Int, of count: Int) -> String {
        count > 1 ? L10n.Pictures.counter(index: L10nFormat.number(index + 1), count: L10nFormat.number(count)) : ""
    }

    /// "From March 2026" on a past picture (month and year in the UI language).
    public static func from(_ date: Date, timeZone: TimeZone = .current) -> String {
        L10n.Pictures.from(date: L10nFormat.date(date, template: "MMMMy", timeZone: timeZone))
    }

    /// The heart's count: "1 like", "3 likes".
    public static func likes(_ count: Int) -> String { L10n.Pictures.likes(count: count) }

    /// The owner's count button: "1 like. Show who liked it".
    public static func showLikers(_ count: Int) -> String { L10n.Pictures.showLikers(count: count) }

    /// Above the composer: "Replying to Ana’s profile picture".
    public static func replying(to name: String) -> String { L10n.Pictures.replying(name: name) }

    /// In a sent bubble: "Replied to Ana’s profile picture" (the owner reads `repliedToYours`).
    public static func replied(to name: String) -> String { L10n.Pictures.repliedTo(name: name) }
}

/// The full-screen viewer's pictures (current first), swiped sideways (web ProfilePictureCarousel).
public struct ProfilePictureCarousel: Equatable, Sendable {
    public private(set) var pictures: [ProfilePicture]
    public private(set) var index: Int

    public init(pictures: [ProfilePicture], start: String? = nil) {
        self.pictures = pictures
        index = start.flatMap { id in pictures.firstIndex { $0.id == id } } ?? 0
    }

    public var current: ProfilePicture? { pictures.indices.contains(index) ? pictures[index] : nil }
    public var count: Int { pictures.count }
    public var hasPrevious: Bool { index > 0 }
    public var hasNext: Bool { index + 1 < pictures.count }
    /// "2 of 5" (empty for one picture).
    public var position: String { ProfilePictureCopy.position(index, of: pictures.count) }

    /// "From March 2026" for a past picture, nil for a current one.
    public func fromLabel(timeZone: TimeZone = .current) -> String? {
        guard let current, current.past else { return nil }
        return ProfilePictureCopy.from(current.setAt, timeZone: timeZone)
    }

    public var past: [ProfilePicture] { pictures.filter(\.past) }

    public mutating func next() { if hasNext { index += 1 } }
    public mutating func previous() { if hasPrevious { index -= 1 } }

    public mutating func select(_ id: String) {
        if let at = pictures.firstIndex(where: { $0.id == id }) { index = at }
    }

    /// A refreshed list: stays on the same picture when it is still there.
    public mutating func replace(_ list: [ProfilePicture]) {
        let id = current?.id
        pictures = list
        index = id.flatMap { id in list.firstIndex { $0.id == id } } ?? min(index, max(0, list.count - 1))
    }

    /// Like or unlike at once (the count follows); the server's answer may correct it.
    public mutating func setLiked(_ id: String, _ liked: Bool, likes: Int? = nil) {
        guard let at = pictures.firstIndex(where: { $0.id == id }) else { return }
        let before = pictures[at].liked
        pictures[at].liked = liked
        if let likes {
            pictures[at].likes = max(0, likes)
        } else if before != liked {
            pictures[at].likes = max(0, pictures[at].likes + (liked ? 1 : -1))
        }
    }

    public mutating func setVisibility(_ id: String, _ visibility: ProfilePictureVisibility) {
        guard let at = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[at].visibility = visibility
        if visibility == .everyone { pictures[at].encrypted = false }
    }

    /// Deleted (past pictures only): the next one shows, or the previous at the end.
    public mutating func remove(_ id: String) {
        guard let at = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures.remove(at: at)
        if index > at || index >= pictures.count { index = max(0, index - 1) }
    }

    /// Likes are for accounts on someone else's picture (never your own, never a guest).
    public static func canLike(own: Bool, signedIn: Bool) -> Bool { !own && signedIn }
}

/// The demo's pictures, kept in this session (web profile-pictures.ts `fixtureProfilePictures`,
/// same ids, dates, seeded like counts and generated past pictures): every person's current
/// picture (`<id>:now`) and two generated past ones (`<id>:past-1` for Everyone, `<id>:past-2`
/// for People I’ve met, shown to connections only); your own current one (`me:now`) and one past
/// picture `me:past-1` (Only me). Replacing your picture adds the old one as a past picture (Only
/// me), unless it was a Reposition.
public struct DemoProfilePictures: Equatable, Sendable {
    /// Where a demo picture's image comes from.
    public enum Source: Equatable, Sendable {
        /// The generated avatar of this seed ("<person>/past-1"), drawn in code (no media file).
        case generated(String)
        /// A stored picture (the image path your replaced picture had).
        case path(String)
    }

    public struct Past: Equatable, Sendable {
        public var id: String
        public var setAt: Date
        public var retiredAt: Date
        public var visibility: ProfilePictureVisibility
        public var source: Source
    }

    /// A person liking a demo picture ("Liked by"): the fixture people in order.
    public struct Liker: Equatable, Sendable {
        public var id: String
        public var name: String
        public var handle: String
        public init(id: String, name: String, handle: String) { self.id = id; self.name = name; self.handle = handle }
    }

    /// The web fixture's "now": 1 Dec 2026, 00:00 UTC.
    public static let fixtureNow = Date(timeIntervalSince1970: 1_796_083_200)
    static let day: TimeInterval = 24 * 3600
    /// Image paths of generated pictures: "generated-avatar:<seed>".
    public static let generatedPrefix = "generated-avatar:"

    public let now: Date
    public private(set) var liked: [String: Bool] = [:]
    public private(set) var counts: [String: Int] = [:]
    /// Your own past pictures, newest first.
    public private(set) var own: [Past]

    public init(now: Date = DemoProfilePictures.fixtureNow) {
        self.now = now
        own = [Past(id: "me:past-1", setAt: now - 420 * Self.day, retiredAt: now - 60 * Self.day, visibility: .owner,
                    source: .generated("me/past-1"))]
    }

    /// The owner key of the ids: "me" for yourself, else the person id.
    public static func owner(_ personId: String, own: Bool) -> String { own ? "me" : personId }
    public static func currentId(_ personId: String, own: Bool) -> String { "\(owner(personId, own: own)):now" }

    /// The web's seeded count: a 31-hash of the id's UTF-16 units, modulo 7.
    public static func seededCount(_ id: String) -> Int {
        var hash: UInt64 = 0
        for unit in id.utf16 { hash = (hash &* 31 &+ UInt64(unit)) & 0xFFFF_FFFF }
        return Int(hash % 7)
    }

    func likes(_ id: String, own: Bool) -> (likes: Int, liked: Bool) {
        (counts[id] ?? Self.seededCount(id) + (own ? 1 : 0), liked[id] ?? false)
    }

    /// Someone's generated past pictures (both; connections see People I’ve met too).
    public func peoplePast(_ personId: String) -> [Past] {
        [Past(id: "\(personId):past-1", setAt: now - 300 * Self.day, retiredAt: now - 90 * Self.day, visibility: .everyone,
              source: .generated("\(personId)/past-1")),
         Past(id: "\(personId):past-2", setAt: now - 700 * Self.day, retiredAt: now - 300 * Self.day, visibility: .met,
              source: .generated("\(personId)/past-2"))]
    }

    /// The pictures shown of `personId` (current first): `hasAvatar` the person has a picture,
    /// `connected` they are a connection (People I’ve met pictures show).
    public func pictures(personId: String, own: Bool, connected: Bool, hasAvatar: Bool, avatarAi: Bool = false) -> [ProfilePicture] {
        var out: [ProfilePicture] = []
        if hasAvatar || own {
            let id = Self.currentId(personId, own: own)
            let like = likes(id, own: own)
            out.append(ProfilePicture(id: id, kind: own ? .private : .public, current: true, ai: avatarAi,
                                      setAt: now - 30 * Self.day, likes: like.likes, liked: like.liked,
                                      visibility: own ? .met : nil))
        }
        let past = own ? self.own : peoplePast(personId).filter { $0.visibility == .everyone || connected }
        for picture in past {
            let like = likes(picture.id, own: own)
            out.append(ProfilePicture(id: picture.id, kind: .public, current: false, sizes: 1, setAt: picture.setAt,
                                      retiredAt: picture.retiredAt, likes: like.likes, liked: like.liked,
                                      visibility: own ? picture.visibility : nil))
        }
        return out
    }

    /// A past picture's image (nil for a current one: the profile's own picture shows).
    public func source(personId: String, own: Bool, id: String) -> Source? {
        (own ? self.own : peoplePast(personId)).first { $0.id == id }?.source
    }

    /// The image path of a source: a stored path, or "generated-avatar:<seed>".
    public static func path(_ source: Source) -> String {
        switch source {
        case .generated(let seed): generatedPrefix + seed
        case .path(let path): path
        }
    }

    /// The seed of a "generated-avatar:<seed>" path.
    public static func generatedSeed(_ path: String) -> String? {
        path.hasPrefix(generatedPrefix) ? String(path.dropFirst(generatedPrefix.count)) : nil
    }

    public mutating func like(_ id: String, _ liked: Bool) {
        let count = likes(id, own: false).likes
        guard (self.liked[id] ?? false) != liked else { return }
        self.liked[id] = liked
        counts[id] = max(0, count + (liked ? 1 : -1))
    }

    /// Who liked one of your pictures: the first fixture people (not samples), an hour apart.
    public func likers(_ id: String, people: [Liker]) -> [ProfilePictureLike] {
        let count = likes(id, own: true).likes
        return people.prefix(count).enumerated().map { index, person in
            ProfilePictureLike(accountId: person.id, username: person.handle,
                               at: now - TimeInterval(index + 1) * 3600)
        }
    }

    public mutating func setVisibility(_ id: String, _ visibility: ProfilePictureVisibility) {
        if let index = own.firstIndex(where: { $0.id == id }) { own[index].visibility = visibility }
    }

    public mutating func remove(_ id: String) {
        own.removeAll { $0.id == id }
        counts[id] = nil
        liked[id] = nil
    }

    /// Your picture was replaced: the old one (its image path) becomes a past picture, Only me.
    /// A Reposition (`samePicture`) keeps it the same picture.
    public mutating func replaced(previous: String, samePicture: Bool = false, at: Date = Date()) {
        guard !samePicture, !previous.isEmpty else { return }
        let id = "me:past-\(UUID().uuidString.prefix(8).lowercased())"
        own.insert(Past(id: id, setAt: now - 30 * Self.day, retiredAt: at, visibility: .owner, source: .path(previous)), at: 0)
    }
}
