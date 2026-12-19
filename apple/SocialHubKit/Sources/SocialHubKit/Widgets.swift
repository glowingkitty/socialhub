// Home Screen, Lock Screen, desktop and StandBy widgets (docs/specs/widgets.md): recent chats,
// the newest posts from people you've met and the next events you joined.
//
// What: the app picks what the widgets show from what is already decrypted on this device (the
// chat list, the feed and the events it shows) and writes it, with small pictures, as one record
// sealed with AES-GCM (`WidgetStore`) into the App Group container. The widget extension only
// reads it; it has no network and no Rust core, and nothing extra goes to the server. Message text
// is left out unless "Show message previews in widgets" is on (off by default). While app lock is
// on, or signed out, the record carries no chats, posts or events at all.
//
// Web counterpart: none (widgets are native-only; docs/specs/widgets.md "Parity").
import Foundation

/// The widget kinds (WidgetKit `kind`), shared by the app (timeline reloads) and the extension.
public enum WidgetKindID: String, CaseIterable, Sendable {
    case chats = "dev.socialhub.widget.chats"
    case posts = "dev.socialhub.widget.posts"
    case events = "dev.socialhub.widget.events"
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public static let version = 1
    public static let chatLimit = 8
    public static let postLimit = 6
    public static let eventLimit = 6
    /// Longest message preview and post excerpt kept (characters).
    public static let previewLimit = 120
    public static let postTextLimit = 160
    /// A picture larger than this is left out (the widget then draws the generated avatar).
    public static let pictureLimit = 24 * 1024
    public static let thumbnailLimit = 48 * 1024

    public enum Status: String, Codable, Sendable {
        /// Signed in (or the demo) and unlocked: the lists are filled.
        case ready
        /// Not signed in: the widgets ask to open SocialHub.
        case signedOut
        /// App lock is on: the widgets show nothing personal.
        case locked
    }

    public struct Chat: Codable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable { case direct, group }
        public var id: String
        public var title: String
        public var kind: Kind
        /// The other person in a one-to-one chat (the call button and the generated avatar).
        public var personId: String?
        public var unread: Int
        public var muted: Bool
        /// The last message's line; nil unless message previews in widgets are on.
        public var preview: String?
        public var activityAt: Date?
        /// A small square JPEG (profile picture or group photo), nil: the generated avatar.
        public var picture: Data?

        public init(id: String, title: String, kind: Kind, personId: String? = nil, unread: Int = 0, muted: Bool = false,
                    preview: String? = nil, activityAt: Date? = nil, picture: Data? = nil) {
            self.id = id; self.title = title; self.kind = kind; self.personId = personId; self.unread = unread
            self.muted = muted; self.preview = preview; self.activityAt = activityAt; self.picture = picture
        }

        /// Seed of the generated avatar: the person, else the chat.
        public var avatarSeed: String { personId ?? id }
        /// Only one-to-one chats get the call button.
        public var callable: Bool { kind == .direct && personId != nil }
    }

    public struct Post: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var authorId: String
        public var authorName: String
        public var authorPicture: Data?
        public var text: String
        /// A small JPEG of the first photo or video frame; nil for text posts.
        public var thumbnail: Data?
        public var video: Bool
        public var createdAt: Date?

        public init(id: String, authorId: String, authorName: String, authorPicture: Data? = nil, text: String,
                    thumbnail: Data? = nil, video: Bool = false, createdAt: Date? = nil) {
            self.id = id; self.authorId = authorId; self.authorName = authorName; self.authorPicture = authorPicture
            self.text = text; self.thumbnail = thumbnail; self.video = video; self.createdAt = createdAt
        }
    }

    public struct Event: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        /// Where: the venue, else the address (never a hidden address).
        public var place: String
        public var startsAt: Date?
        public var endsAt: Date?
        /// "Sat 5 Dec" and "14:00–17:00", as the event card shows them.
        public var dateLabel: String
        public var timeLabel: String

        public init(id: String, title: String, place: String, startsAt: Date? = nil, endsAt: Date? = nil,
                    dateLabel: String, timeLabel: String) {
            self.id = id; self.title = title; self.place = place; self.startsAt = startsAt; self.endsAt = endsAt
            self.dateLabel = dateLabel; self.timeLabel = timeLabel
        }

        /// When the event is over: its end, else three hours after its start (web `eventEnd`).
        public var over: Date? { endsAt ?? startsAt.map { $0.addingTimeInterval(3 * 3600) } }
    }

    public var v: Int
    public var status: Status
    public var savedAt: Date
    /// The app's palette (terracotta, lagoon, orchid), so the widgets match it.
    public var palette: String
    public var showsPreviews: Bool
    public var chats: [Chat]
    /// Unread messages in chats that aren't muted or archived (the Lock Screen count).
    public var unreadTotal: Int
    public var posts: [Post]
    public var events: [Event]

    public init(status: Status, savedAt: Date = Date(), palette: String = "terracotta", showsPreviews: Bool = false,
                chats: [Chat] = [], unreadTotal: Int = 0, posts: [Post] = [], events: [Event] = []) {
        v = Self.version
        self.status = status
        self.savedAt = savedAt
        self.palette = palette
        self.showsPreviews = showsPreviews
        let ready = status == .ready
        self.chats = ready ? chats : []
        self.unreadTotal = ready ? unreadTotal : 0
        self.posts = ready ? posts : []
        self.events = ready ? events : []
    }

    /// Nothing personal: signed out or app lock.
    public static func empty(_ status: Status, palette: String = "terracotta") -> WidgetSnapshot {
        WidgetSnapshot(status: status, palette: palette)
    }

    /// The parts each widget kind shows, so the app reloads only the kinds whose content changed.
    public func changedKinds(from old: WidgetSnapshot?) -> [WidgetKindID] {
        guard let old else { return WidgetKindID.allCases }
        let shared = old.status != status || old.palette != palette || old.showsPreviews != showsPreviews
        var kinds: [WidgetKindID] = []
        if shared || old.chats != chats || old.unreadTotal != unreadTotal { kinds.append(.chats) }
        if shared || old.posts != posts { kinds.append(.posts) }
        if shared || old.events != events { kinds.append(.events) }
        return kinds
    }

    /// The next event that isn't over (the Lock Screen and StandBy's "next event").
    public func nextEvent(now: Date = Date()) -> Event? {
        events.first { event in event.over.map { $0 > now } ?? true }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data), snapshot.v == version else { return nil }
        return snapshot
    }

    /// The Notification Service Extension's update for a new message (it can't run the app's
    /// model): the chat moves to the top with one more unread message; its preview line only when
    /// message previews in widgets are on and the notification's preview opened. Nil when the chat
    /// isn't in the widget list (the app's next refresh brings it).
    public func receivingMessage(in chatId: String, preview: String?, now: Date = Date()) -> WidgetSnapshot? {
        guard status == .ready,
              let index = chats.firstIndex(where: { $0.id.caseInsensitiveCompare(chatId) == .orderedSame }) else { return nil }
        var copy = self
        var chat = copy.chats.remove(at: index)
        chat.unread += 1
        chat.activityAt = now
        chat.preview = showsPreviews ? preview.flatMap { WidgetContent.clip($0, Self.previewLimit) } : nil
        copy.chats.insert(chat, at: 0)
        if !chat.muted { copy.unreadTotal += 1 }
        copy.savedAt = now
        return copy
    }
}

/// What the widgets show, chosen from the app's state (pure, so the rules are tested here).
public enum WidgetContent {
    /// Recent chats: one-to-one and group chats by their last activity, newest first. Not
    /// archived chats, message requests, chats this device is still being added to, pending
    /// groups, community channels or blocked people.
    public static func chats(_ conversations: [Conversation], now: Date = Date(),
                             isBlocked: (String) -> Bool = { _ in false },
                             isMuted: (Conversation) -> Bool = { _ in false },
                             limit: Int = WidgetSnapshot.chatLimit) -> [Conversation] {
        let eligible = conversations.enumerated().filter { _, chat in
            chat.archived != true && chat.request == nil && chat.enrolling != true && chat.group?.pending != true
                && chat.community == nil && chat.previewOnly != true && !chat.personIds.isEmpty
                && !(chat.personIds.count == 1 && !GroupChats.isGroup(chat) && isBlocked(chat.personIds[0]))
        }
        return eligible.sorted { left, right in
            let a = ChatActions.activity(left.element), b = ChatActions.activity(right.element)
            switch (a, b) {
            case let (a?, b?) where a != b: return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.offset < right.offset
            }
        }.prefix(limit).map(\.element)
    }

    /// The Lock Screen count: unread messages in chats that aren't muted, archived or requests.
    public static func unreadTotal(_ conversations: [Conversation], isMuted: (Conversation) -> Bool = { _ in false }) -> Int {
        conversations.filter { $0.archived != true && $0.request == nil && !isMuted($0) }.reduce(0) { $0 + max(0, $1.unread) }
    }

    /// The widget row of a chat. `preview` is the chat list's line, only used when `showsPreviews`.
    public static func chat(_ chat: Conversation, showsPreviews: Bool, muted: Bool, preview: () -> String,
                            picture: Data?) -> WidgetSnapshot.Chat {
        let group = GroupChats.isGroup(chat)
        let line = showsPreviews && !chat.messages.isEmpty ? clip(preview(), WidgetSnapshot.previewLimit) : nil
        return WidgetSnapshot.Chat(id: chat.id, title: chat.title, kind: group ? .group : .direct,
                                   personId: group ? nil : chat.personIds.first, unread: max(0, chat.unread), muted: muted,
                                   preview: line, activityAt: ChatActions.activity(chat),
                                   picture: picture.flatMap { $0.count <= WidgetSnapshot.pictureLimit ? $0 : nil })
    }

    /// The newest posts from people you've met (connected, not your own, not blocked; demo filler
    /// never), newest first.
    public static func posts(_ posts: [Post], people: [Person], me: Person, isBlocked: (String) -> Bool = { _ in false },
                             limit: Int = WidgetSnapshot.postLimit) -> [Post] {
        let visible = PostCircles.visiblePosts(posts, people: people, me: me, filter: .met)
            .filter { $0.authorId != me.id && $0.status == nil && !isBlocked($0.authorId) }
        return visible.enumerated().sorted { left, right in
            let a = date(left.element), b = date(right.element)
            switch (a, b) {
            case let (a?, b?) where a != b: return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.offset < right.offset
            }
        }.prefix(limit).map(\.element)
    }

    static func date(_ post: Post) -> Date? { post.createdAt ?? ListGrouper.postDate(post.time) }

    public static func post(_ post: Post, author: String, authorPicture: Data?, thumbnail: Data?) -> WidgetSnapshot.Post {
        WidgetSnapshot.Post(id: post.id, authorId: post.authorId, authorName: author,
                            authorPicture: authorPicture.flatMap { $0.count <= WidgetSnapshot.pictureLimit ? $0 : nil },
                            text: clip(post.text, WidgetSnapshot.postTextLimit),
                            thumbnail: thumbnail.flatMap { $0.count <= WidgetSnapshot.thumbnailLimit ? $0 : nil },
                            video: post.video != nil || post.attachments?.first?.isVideo == true, createdAt: date(post))
    }

    /// The events you joined (going, or your own) that aren't over, soonest first; events without
    /// a date (demo fixtures) after the dated ones, in list order.
    public static func events(_ events: [EventItem], now: Date = Date(), isBlocked: (String) -> Bool = { _ in false },
                              limit: Int = WidgetSnapshot.eventLimit) -> [WidgetSnapshot.Event] {
        let joined = events.filter { event in
            let status = event.rsvp?.mine ?? (event.going ? .going : nil)
            return (status == .going || event.own == true) && event.status == nil
                && !(event.hostId.map(isBlocked) ?? false) && !event.title.trimmingCharacters(in: .whitespaces).isEmpty
        }
        let items = joined.map(event).filter { item in item.over.map { $0 > now } ?? true }
        return items.enumerated().sorted { left, right in
            switch (left.element.startsAt, right.element.startsAt) {
            case let (a?, b?) where a != b: return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.offset < right.offset
            }
        }.prefix(limit).map(\.element)
    }

    public static func event(_ event: EventItem) -> WidgetSnapshot.Event {
        let start = ItemDates.date(event.startsAt)
        let end = ItemDates.date(event.endsAt)
        let dateLabel = event.startsAt.map { ItemDates.dateLabel($0) }.flatMap { $0.isEmpty ? nil : $0 } ?? event.date
        let timeLabel: String
        if let s = event.startsAt, let e = event.endsAt, case let label = ItemDates.timeLabel(s, e), !label.isEmpty {
            timeLabel = label
        } else if let start {
            timeLabel = ItemDates.clock(start, .current)
        } else {
            timeLabel = event.time
        }
        let venue = event.venue.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = !venue.isEmpty ? venue : (event.addressHidden == true ? "" : event.address)
        return WidgetSnapshot.Event(id: event.id, title: event.title, place: place, startsAt: start, endsAt: end,
                                    dateLabel: dateLabel, timeLabel: timeLabel)
    }

    /// One line, at most `limit` characters (an ellipsis when cut).
    public static func clip(_ text: String, _ limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard line.count > limit else { return line }
        return String(line.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// Smart Stack relevance and timeline dates of the events widget: an event rises to the top of a
/// stack from three hours before it starts until it ends; the widget redraws at those moments.
public enum WidgetRelevance {
    public static let lead: TimeInterval = 3 * 3600

    /// 0…100: 100 from `lead` before the start until the end, 60 on the same day, 30 within two
    /// days, else 5 (0 without events).
    public static func score(_ event: WidgetSnapshot.Event?, at date: Date) -> Float {
        guard let event else { return 0 }
        guard let start = event.startsAt else { return 5 }
        let end = event.over ?? start
        if date >= start.addingTimeInterval(-lead) && date < end { return 100 }
        let until = start.timeIntervalSince(date)
        if until > 0 && until < 24 * 3600 { return 60 }
        if until > 0 && until < 48 * 3600 { return 30 }
        return 5
    }

    /// When the events widget changes: now, then each event's lead, start and end that is still
    /// ahead (at most `limit` dates, soonest first).
    public static func timelineDates(_ events: [WidgetSnapshot.Event], now: Date = Date(), limit: Int = 12) -> [Date] {
        var dates = Set<Date>()
        for event in events {
            guard let start = event.startsAt else { continue }
            for date in [start.addingTimeInterval(-lead), start, event.over ?? start] where date > now { dates.insert(date) }
        }
        return [now] + dates.sorted().prefix(limit - 1)
    }
}

/// The widgets' links into the app: `socialhub://widget/chat/<id>`, `…/chat/<id>/compose` (the
/// message button), `…/post/<id>`, `…/event/<id>` and `…/open/<section>`.
public enum WidgetLink: Equatable, Sendable {
    case chat(String)
    case compose(String)
    case post(String)
    case event(String)
    case section(Section)

    /// `people`: the check-in Live Activity opens People with its banner (docs/specs/check-ins.md).
    public enum Section: String, Sendable { case chats, posts, events, people }

    public static let scheme = "socialhub"
    public static let host = "widget"

    public var url: URL {
        let path: String
        switch self {
        case .chat(let id): path = "chat/\(Self.encode(id))"
        case .compose(let id): path = "chat/\(Self.encode(id))/compose" // i18n-ignore: URL path
        case .post(let id): path = "post/\(Self.encode(id))"
        case .event(let id): path = "event/\(Self.encode(id))"
        case .section(let section): path = "open/\(section.rawValue)"
        }
        return URL(string: "\(Self.scheme)://\(Self.host)/\(path)") ?? URL(string: "\(Self.scheme)://\(Self.host)")!
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, url.host?.lowercased() == Self.host else { return nil }
        let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, parts.count <= 3, let id = parts[1].removingPercentEncoding,
              !id.isEmpty, id.count <= 200 else { return nil }
        switch (parts[0], parts.count) {
        case ("chat", 2): self = .chat(id)
        case ("chat", 3) where parts[2] == "compose": self = .compose(id)
        case ("post", 2): self = .post(id)
        case ("event", 2): self = .event(id)
        case ("open", 2):
            guard let section = Section(rawValue: id) else { return nil }
            self = .section(section)
        default: return nil
        }
    }

    private static func encode(_ id: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
    }
}

#if canImport(CryptoKit)
import CryptoKit

/// The sealed record in the App Group container: AES-GCM under a key derived from the widget key
/// (32 random bytes in the shared Keychain group, this device only, after first unlock). Written
/// with complete-until-first-unlock file protection, excluded from backups.
public struct WidgetStore {
    public static let fileName = "widgets.sealed"
    private static let context = Data("socialhub-widget-snapshot-v1".utf8)
    public let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, widgetKey: Data) {
        self.directory = directory
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: widgetKey),
                                     info: Data("socialhub-widgets-v1".utf8), outputByteCount: 32)
    }

    private var file: URL { directory.appendingPathComponent(Self.fileName) }

    public func write(_ snapshot: WidgetSnapshot) throws {
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var resources = URLResourceValues()
            resources.isExcludedFromBackup = true
            var folder = directory
            try folder.setResourceValues(resources)
        }
        let box = try AES.GCM.seal(snapshot.encoded(), using: key, authenticating: Self.context)
        guard let sealed = box.combined else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        try sealed.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try sealed.write(to: file, options: .atomic)
        #endif
    }

    /// The record, or nil (none yet, another key, or it doesn't open).
    public func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: file), let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Self.context) else { return nil }
        return WidgetSnapshot.decoded(plain)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: file)
    }
}
#endif
