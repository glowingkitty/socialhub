import Foundation

// The main Posts feed and grid page their posts (no infinite scroll, owner rule): `pageSize`
// posts, then the "Around you" break with people, events and spaces nearby and a "Show more
// posts" button; the next posts render only after a tap. AI labels on post media and the badge
// column in the media's top-right corner.
//
// Web counterparts: frontend/src/lib/components/PostsOverview.tsx (`chunksOf`, paging),
// frontend/src/lib/components/AroundYou.tsx (`aroundYouPicks`), frontend/src/lib/post-ai.ts,
// frontend/src/lib/components/MediaBadges.tsx, frontend/src/lib/backend/real.ts (labels → aiMedia)

public enum PostPaging {
    public static let pageSize = 10

    /// The posts shown: at least `limit`, and always up to the page that holds the deep-link
    /// target (web `shownLimit`). `nil` limit: everything (profiles do not page).
    public static func shownLimit(limit: Int, targetIndex: Int?, pageSize: Int = pageSize) -> Int {
        let size = max(1, pageSize)
        guard let targetIndex, targetIndex >= 0 else { return limit }
        return max(limit, Int((Double(targetIndex + 1) / Double(size)).rounded(.up)) * size)
    }

    /// One group cut to the posts shown, with the position of its first post in the whole feed.
    public struct PagedGroup<T> {
        public var group: ListGroup<T>
        public var start: Int
    }

    /// The first `limit` posts across the groups (later groups drop out, the last one is cut).
    public static func page<T>(_ groups: [ListGroup<T>], limit: Int) -> (groups: [PagedGroup<T>], shown: Int) {
        var result: [PagedGroup<T>] = []
        var shown = 0
        for group in groups {
            if shown >= limit { break }
            var cut = group
            cut.items = Array(group.items.prefix(limit - shown))
            result.append(PagedGroup(group: cut, start: shown))
            shown += cut.items.count
        }
        return (result, shown)
    }

    /// One row of the paged feed, rendered directly by one lazy stack (owner bug, 12 Dec 2026:
    /// nesting a lazy stack per group inside the feed's lazy stack left empty space, showed a
    /// post twice and threw the feed back to the top while scrolling). Every row has a stable,
    /// unique id, so the lazy stack never confuses two rows.
    public enum FeedRow<T: Identifiable>: Identifiable where T.ID == String {
        /// A group's heading; `first` is the feed's first group (less space above it).
        case heading(key: String, heading: ListHeading, first: Bool)
        /// List: one post. Grid: one run of tiles of a group, up to a page boundary.
        case items([T], key: String, start: Int)
        /// The "Around you" break after the post at feed position `end` (exclusive).
        case pageBreak(end: Int)
        /// "Show more posts".
        case more

        public var id: String {
            switch self {
            case .heading(let key, _, _): "heading:\(key)" // i18n-ignore: row id
            case .items(_, let key, _): key
            case .pageBreak(let end): "break:\(end)" // i18n-ignore: row id
            case .more: "more" // i18n-ignore: row id
            }
        }

        public var isItems: Bool {
            if case .items = self { return true }
            return false
        }
    }

    /// The posts of the rows, in order.
    public static func posts<T: Identifiable>(of rows: [FeedRow<T>]) -> [T] where T.ID == String {
        rows.flatMap { row -> [T] in
            if case .items(let items, _, _) = row { return items }
            return []
        }
    }

    /// The rows of the first `limit` posts (`page`), with the breaks and the button where
    /// `breakAfter` puts them. A post already listed in an earlier group is left out (one id, one
    /// row), and two groups with the same key keep separate headings. `grid`: a group's tiles
    /// form one row per page run instead of one row per post.
    public static func rows<T: Identifiable>(_ groups: [ListGroup<T>], limit: Int, hasMore: Bool, grid: Bool = false,
                                             pageSize: Int = pageSize) -> (rows: [FeedRow<T>], shown: Int) where T.ID == String {
        var seen = Set<String>()
        var unique: [ListGroup<T>] = []
        var keys = Set<String>()
        for group in groups {
            var copy = group
            copy.items = group.items.filter { seen.insert($0.id).inserted }
            guard !copy.items.isEmpty else { continue }
            var key = group.key
            var suffix = 2
            while !keys.insert(key).inserted { key = "\(group.key)#\(suffix)"; suffix += 1 } // i18n-ignore: row id
            copy.key = key
            unique.append(copy)
        }
        let paged = page(unique, limit: limit)
        var rows: [FeedRow<T>] = []
        for (index, entry) in paged.groups.enumerated() {
            if let heading = entry.group.heading {
                rows.append(.heading(key: entry.group.key, heading: heading, first: index == 0))
            }
            for range in chunks(count: entry.group.items.count, start: entry.start, pageSize: pageSize) {
                let posts = Array(entry.group.items[range])
                if grid {
                    rows.append(.items(posts, key: "tiles:\(entry.group.key):\(range.lowerBound)", start: entry.start + range.lowerBound)) // i18n-ignore: row id
                } else {
                    for (offset, post) in posts.enumerated() {
                        rows.append(.items([post], key: "post:\(post.id)", start: entry.start + range.lowerBound + offset)) // i18n-ignore: row id
                    }
                }
                let end = entry.start + range.upperBound
                if breakAfter(end: end, shown: paged.shown, hasMore: hasMore, pageSize: pageSize) {
                    rows.append(.pageBreak(end: end))
                    if end >= paged.shown { rows.append(.more) }
                }
            }
        }
        if hasMore && !endsAtBreak(shown: paged.shown, pageSize: pageSize) { rows.append(.more) }
        return (rows, paged.shown)
    }

    /// Split a group's items where the global position reaches a page boundary (web `chunksOf`).
    /// The ranges index into the group's items.
    public static func chunks(count: Int, start: Int, pageSize: Int = pageSize) -> [Range<Int>] {
        let size = max(1, pageSize)
        var ranges: [Range<Int>] = []
        var lower = 0
        for index in 0..<max(0, count) where (start + index + 1) % size == 0 {
            ranges.append(lower..<(index + 1))
            lower = index + 1
        }
        if lower < count { ranges.append(lower..<count) }
        return ranges
    }

    /// More posts follow: loaded ones behind the button, or older ones on the server.
    public static func hasMore(total: Int, shown: Int, hasOlder: Bool) -> Bool {
        total > shown || hasOlder
    }

    /// A break after the post at global position `end` (exclusive): only at a page boundary and
    /// only where more posts follow, on screen or behind the button.
    public static func breakAfter(end: Int, shown: Int, hasMore: Bool, pageSize: Int = pageSize) -> Bool {
        // Never past the posts shown: with fewer than a page on screen, the button follows them.
        guard end > 0, end <= shown, end % max(1, pageSize) == 0 else { return false }
        return end < shown || hasMore
    }

    /// Which break this is (0 for the first): each break shows the next few nearby picks.
    public static func block(end: Int, pageSize: Int = pageSize) -> Int { max(0, end / max(1, pageSize) - 1) }

    /// The shown posts end exactly at a break, so the button goes with that break; otherwise it
    /// follows the last post.
    public static func endsAtBreak(shown: Int, pageSize: Int = pageSize) -> Bool {
        shown > 0 && shown % max(1, pageSize) == 0
    }

    /// The limit after "Show more posts".
    public static func nextLimit(after shownLimit: Int, pageSize: Int = pageSize) -> Int { shownLimit + max(1, pageSize) }

    /// The next page needs older posts from the server first.
    public static func needsOlder(loaded: Int, next: Int, hasOlder: Bool) -> Bool { loaded < next && hasOlder }

    /// The posts just after the rendered ones whose images to fetch ahead (web: the next 4 in the
    /// list and the first 4 behind the button).
    public static func prefetch<T>(_ ordered: [T], after last: Int, shown: Int, hasMore: Bool, count: Int = 4) -> [T] {
        let start = min(max(0, last + 1), shown)
        var items = Array(ordered[start..<min(shown, start + count)])
        if hasMore, shown < ordered.count { items += ordered[shown..<min(ordered.count, shown + count)] }
        return items
    }
}

// MARK: AI labels

public enum PostAI {
    /// One media item (by its position in the post) is labelled AI generated. Live posts carry
    /// per-media labels (`aiMedia`); fixture posts only know `ai`, which describes their one image.
    public static func mediaIsAi(_ post: Post, position: Int) -> Bool {
        if let positions = post.aiMedia { return positions.contains(position) }
        return post.ai == true && position == 0
    }

    public static func hasAi(_ post: Post) -> Bool {
        if let positions = post.aiMedia { return !positions.isEmpty }
        return post.ai == true
    }

    /// The disclosure line below the card's media (web `aiDisclosure`).
    public static func disclosure(_ post: Post, total: Int, video: Bool) -> String {
        let positions = post.aiMedia ?? (post.ai == true ? [0] : [])
        if total <= 1 { return video ? L10n.Posts.aiDisclosureVideo : L10n.Posts.aiDisclosureImage }
        if positions.count >= total { return L10n.Posts.aiDisclosureAll }
        if positions.count == 1 { return L10n.Posts.aiDisclosureItem(number: String(positions[0] + 1), total: String(total)) }
        return L10n.Posts.aiDisclosureSome(count: String(positions.count), total: String(total))
    }

    /// The `?` hint after the disclosure.
    public static var hint: String { L10n.Posts.aiInfo }
    public static var label: String { L10n.Posts.aiGenerated }

    /// Server labels → media positions (web real.ts): `labels[].index` names a media item index,
    /// the app counts attachments by position (items sorted by index, as they are loaded).
    public static func positions(labels: JSONValue, media: [LivePostMedia]) -> [Int] {
        let indexes = Set((labels.array ?? []).compactMap { label -> Int? in
            guard label["ai"].bool == true else { return nil }
            return label["index"].int
        })
        guard !media.isEmpty else { return indexes.sorted() }
        return media.sorted { $0.index < $1.index }.enumerated().compactMap { indexes.contains($0.element.index) ? $0.offset : nil }
    }
}

/// The badges in the top-right corner of a post's media, top to bottom (web MediaBadges): the
/// "AI generated" label first, then the video duration (the play badge on grid tiles), then the
/// photo count.
public enum MediaBadgeKind: Equatable, Sendable {
    case ai
    /// Cards: the video's duration.
    case duration(String)
    /// Grid tiles: the play symbol with the duration when it is known.
    case video(String?)
    case photos(Int)

    /// The column for a feed card (`tile: false`) or a grid tile.
    public static func column(ai: Bool, isVideo: Bool, duration: String?, count: Int, tile: Bool) -> [MediaBadgeKind] {
        var badges: [MediaBadgeKind] = ai ? [.ai] : []
        if tile {
            if isVideo { badges.append(.video(duration)) }
        } else if let duration {
            badges.append(.duration(duration))
        }
        if count > 1 { badges.append(.photos(count)) }
        return badges
    }
}

// MARK: Around you

/// The people, events and spaces of one "Around you" break.
public struct NearbyPicks: Equatable, Sendable {
    public var people: [Person]
    public var events: [EventItem]
    public var spaces: [SpaceItem]
    public var isEmpty: Bool { people.isEmpty && events.isEmpty && spaces.isEmpty }

    public init(people: [Person], events: [EventItem], spaces: [SpaceItem]) {
        self.people = people; self.events = events; self.spaces = spaces
    }

    /// Picks for the break after page `block` (web `aroundYouPicks`): people nearby in circle
    /// order (then by id), events and spaces within the nearby distance of the current city;
    /// each break rotates on to the next few (4 people, 2 events, 2 spaces).
    public static func make(me: Person, people: [Person], events: [EventItem], spaces: [SpaceItem], city: String,
                            block: Int, grouper: ListGrouper, fixtures: DemoFixtures? = nil) -> NearbyPicks {
        let centre = grouper.knownCity(city)
        func near(_ point: GeoPoint) -> Bool {
            guard let centre else { return true }
            return Geo.distanceKm(point, centre) <= Double(CircleOrder.nearbyKm)
        }
        var placed: [(person: Person, circle: Int)] = []
        for person in people where person.id != me.id {
            let placement = CircleOrder.placement(person, here: city, grouper: grouper)
            if placement.nearby { placed.append((person, placement.circle)) }
        }
        placed.sort { (a: (person: Person, circle: Int), b: (person: Person, circle: Int)) -> Bool in
            a.circle != b.circle ? a.circle < b.circle : a.person.id < b.person.id
        }
        let nearEvents = events.filter { near(Gatherings.eventPoint($0, fixtures: fixtures)) }
        let nearSpaces = spaces.filter { near(Gatherings.point($0, fixtures: fixtures)) }
        return NearbyPicks(people: rotate(placed.map(\.person), block: block, count: 4),
                           events: rotate(nearEvents, block: block, count: 2),
                           spaces: rotate(nearSpaces, block: block, count: 2))
    }

    static func rotate<T>(_ items: [T], block: Int, count: Int) -> [T] {
        guard items.count > count else { return items }
        let start = (max(0, block) * count) % items.count
        return Array((items[start...] + items[..<start]).prefix(count))
    }
}

extension Post {
    /// Media items of a live post whose thumbs are not on this device yet (the card and the tile
    /// reserve a media box for them).
    public var pendingMediaCount: Int {
        (attachments?.isEmpty ?? true) && image == nil && video == nil ? (mediaCount ?? 0) : 0
    }
}
