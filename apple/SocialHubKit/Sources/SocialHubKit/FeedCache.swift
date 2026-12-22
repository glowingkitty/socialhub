// Offline: the newest posts, events and spaces as this device last showed them, and the offline
// banner's wording (docs/specs/offline.md; web frontend/src/lib/backend/feed-cache.ts and
// frontend/src/lib/offline.ts).
//
// What: the 10 newest feed posts with their media descriptors and the card-sized media bytes
// already decrypted here, the first 20 upcoming events, the 50 first spaces of the list (saved ones
// first), and the authors' names and thumbnails. Only bytes already decrypted on this device.
// How it is kept is the app's part: one sealed file (AES-GCM, key in the Keychain, this device
// only), like the chat list (ChatListCache.swift). Each save replaces the whole record, so older
// items leave the device as soon as a newer feed arrives. Cleared on sign-out, account deletion and
// account change.
//
// Also the events you answered or host, kept after they end (`history`, "Past"; at most
// Joined.historyLimit, newest first): the server only lists events until they end.
import Foundation

/// The offline banner's wording (`shell.offline*` keys, same as the web).
public enum OfflineNotice {
    public static var feed: String { L10n.Shell.offlineFeed }
    public static var chatSaved: String { L10n.Shell.offlineChatSaved }

    /// "You're offline · showing messages as of 02:31" (another day: "as of 7 Dec, 02:31").
    public static func chat(asOf date: Date?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let date else { return chatSaved }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let sameDay = calendar.isDate(date, inSameDayAs: now)
        let time: String
        if L10n.language == "en" {
            // English keeps "02:31" / "7 Dec, 02:31" (web offline-copy.ts).
            time = SharedFormatters.string(date, .format(sameDay ? "HH:mm" : "d MMM, HH:mm"), // i18n-ignore: date pattern
                                           locale: Locale(identifier: "en_GB"), timeZone: timeZone)
        } else {
            time = L10nFormat.date(date, template: sameDay ? "HHmm" : "dMMMHHmm", timeZone: timeZone)
        }
        return L10n.Shell.offlineChatAsOf(time: time)
    }
}

public struct FeedSnapshot: Codable, Equatable, Sendable {
    public static let version = 1
    public static let postLimit = 10
    public static let eventLimit = 20
    public static let spaceLimit = 50
    /// The sealed record stays small: media beyond this many bytes is left out (cards then show
    /// their blurred placeholder offline).
    public static let mediaBudget = 24 * 1024 * 1024
    public static let avatarLimit = 128 * 1024

    public var v: Int
    public var account: String
    public var savedAt: Date
    public var posts: [Post]
    public var events: [EventItem]
    public var spaces: [SpaceItem]
    /// Media descriptors per post or event id (as the core described them).
    public var mediaItems: [String: [LivePostMedia]]
    /// Decrypted card media: key `FeedSnapshot.mediaKey(id, index, part)`.
    public var media: [String: Data]
    public var people: [ChatListSnapshot.CachedPerson]
    public var avatarKeys: [String: String]?
    /// Events you answered or host, kept after they end for "Past" (web event-history.ts).
    public var history: [EventItem]?

    public init(account: String, savedAt: Date, posts: [Post], events: [EventItem], spaces: [SpaceItem],
                mediaItems: [String: [LivePostMedia]], media: [String: Data], people: [ChatListSnapshot.CachedPerson],
                avatarKeys: [String: String]? = nil, history: [EventItem]? = nil) {
        v = Self.version
        self.account = account
        self.savedAt = savedAt
        self.posts = posts
        self.events = events
        self.spaces = spaces
        self.mediaItems = mediaItems
        self.media = media
        self.people = people
        self.avatarKeys = avatarKeys
        self.history = history
    }

    public static func mediaKey(_ id: String, _ index: Int, _ part: PostMediaPart) -> String { "\(id)/\(index)/\(part.rawValue)" }

    /// The newest set only: posts newest first (as the feed lists them), events and spaces in list
    /// order with saved spaces first. `media(id, index, part)` reads bytes already on this device.
    public static func make(account: String, now: Date = Date(), posts: [Post], events: [EventItem], spaces: [SpaceItem],
                            mediaItems: [String: [LivePostMedia]], people: [LivePerson],
                            picture: (_ person: LivePerson) -> Data? = { _ in nil },
                            pictureKey: (_ person: LivePerson) -> String? = { _ in nil },
                            media: (_ id: String, _ index: Int, _ part: PostMediaPart) -> Data?) -> FeedSnapshot {
        let posts = Array(posts.filter { $0.live == true }.prefix(postLimit))
        let events = Array(events.prefix(eventLimit))
        let spaces = Array((spaces.filter(\.saved) + spaces.filter { !$0.saved }).prefix(spaceLimit))
        let ids = posts.map(\.id) + events.map(\.id)
        var items: [String: [LivePostMedia]] = [:]
        var bytes: [String: Data] = [:]
        var used = 0
        for id in ids {
            guard let list = mediaItems[id], !list.isEmpty else { continue }
            items[id] = list
            for item in list.sorted(by: { $0.index < $1.index }) {
                let parts = LivePostMediaPlan.card(item) + (item.mime.hasPrefix("image/") && item.document == nil ? [.full] : [])
                for part in parts where bytes[mediaKey(id, item.index, part)] == nil {
                    guard let data = media(id, item.index, part), used + data.count <= mediaBudget else { continue }
                    used += data.count
                    bytes[mediaKey(id, item.index, part)] = data
                }
            }
        }
        let authors = Set(posts.map(\.authorId))
        var avatarKeys: [String: String] = [:]
        let cached = people.filter { authors.contains($0.id) }.map { person in
            let bytes = picture(person).flatMap { $0.count <= avatarLimit ? $0 : nil }
            if bytes != nil { avatarKeys[person.coreId] = pictureKey(person) }
            return ChatListSnapshot.CachedPerson(id: person.id, coreId: person.coreId, username: person.username,
                                                cardName: person.cardName, name: person.name, connected: person.connected,
                                                closeFriend: person.closeFriend, picture: bytes, pictureAi: bytes != nil && person.pictureAi)
        }
        return FeedSnapshot(account: account, savedAt: now, posts: posts, events: events, spaces: spaces,
                            mediaItems: items, media: bytes, people: cached, avatarKeys: avatarKeys.isEmpty ? nil : avatarKeys)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) -> FeedSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(FeedSnapshot.self, from: data), snapshot.v == version,
              !snapshot.account.isEmpty else { return nil }
        return snapshot
    }
}

extension LiveSession {
    /// Shows a cached feed while the network has not answered yet (offline: until it does). Only
    /// when nothing is loaded, and only this account's. Returns whether it was applied.
    @discardableResult
    public func restoreFeed(_ snapshot: FeedSnapshot) -> Bool {
        guard isSignedIn, let account = status?.accountId, account == snapshot.account else { return false }
        guard posts == nil || events == nil else { return false }
        if posts == nil {
            for person in snapshot.people {
                let existing = people.firstIndex(where: { $0.id == person.id })
                var path: String?
                if let bytes = person.picture, bytes.count <= FeedSnapshot.avatarLimit,
                   peerImages[person.coreId] == nil, existing.map({ people[$0].picture == nil }) ?? true {
                    path = profileImageStore.add(bytes, name: "feed-\(person.coreId)") // i18n-ignore: file name
                    let revision = snapshot.avatarKeys?[person.coreId]
                    let parts = revision?.split(separator: ":", maxSplits: 1) ?? []
                    let kind = parts.count == 2 ? ProfileImageKind(rawValue: String(parts[0])) : nil
                    peerImages[person.coreId] = PeerProfileImage(key: kind == nil ? "cached" : revision ?? "cached",
                                                                 path: path, ai: person.pictureAi, at: snapshot.savedAt, kind: kind)
                }
                if let existing {
                    if let path {
                        people[existing].picture = path
                        people[existing].pictureAi = person.pictureAi
                    }
                } else {
                    people.append(LivePerson(id: person.id, coreId: person.coreId, username: person.username,
                                             cardName: person.cardName, name: person.name, connected: person.connected,
                                             closeFriend: person.closeFriend, picture: path, pictureAi: path != nil && person.pictureAi))
                }
            }
        }
        var applied = false
        if posts == nil {
            posts = snapshot.posts
            applied = true
        }
        if events == nil {
            events = snapshot.events
            applied = true
        }
        guard applied else { return false }
        for (id, items) in snapshot.mediaItems where postMediaItems[id] == nil { postMediaItems[id] = items }
        onChange?()
        return true
    }
}
