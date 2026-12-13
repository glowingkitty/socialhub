// Apple Watch navigation (Figma WATCH frames, docs/design/watch-wireframes/): every main screen
// has a pill with the section's icon; tapping it opens the section switcher. The switcher shows
// the account row (••• and Login, or share and your picture), the section's own actions (filter,
// request cards, +) and a carousel of the sections that the Digital Crown or a swipe moves
// through. Releasing on a section opens it after `autoOpenDelay`; a tap opens it at once.
import Foundation

public enum WatchTab: String, CaseIterable, Identifiable, Sendable, Codable {
    case people, posts, events, spaces, chats, search

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .people: L10n.Common.people
        case .posts: L10n.Common.posts
        case .events: L10n.Common.events
        case .spaces: L10n.Common.spaces
        case .chats: L10n.Common.chats
        case .search: L10n.Common.search
        }
    }

    /// The section's own actions in the switcher's middle row, left to right.
    public var actions: [WatchAction] {
        switch self {
        case .people: [.filter, .cards, .add]
        case .posts, .chats: [.filter, .add]
        case .events, .spaces: [.filter]
        case .search: []
        }
    }

    /// The People list's heading on the watch ("People nearby in Berlin").
    public static func peopleTitle(city: String) -> String {
        let place = city.trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? L10n.Shell.peopleNearby : L10n.Shell.peopleNearbyIn(city: place)
    }
}

public enum WatchAction: String, Sendable, Identifiable {
    case filter, cards, add
    public var id: String { rawValue }

    public func label(for tab: WatchTab) -> String {
        switch self {
        case .filter:
            switch tab {
            case .people: L10n.Shell.filterPeople
            case .posts: L10n.Shell.filterPosts
            case .events: L10n.Shell.filterEvents
            case .spaces: L10n.Shell.filterSpaces
            case .chats: L10n.Shell.filterChats
            case .search: L10n.Common.search
            }
        case .cards: L10n.Shell.requests
        case .add:
            switch tab {
            case .people: L10n.A11y.addContact
            case .posts: L10n.Shell.newPost
            case .events: L10n.Shell.newEvent
            case .spaces: L10n.Shell.newSpace
            case .chats: L10n.Shell.newChat
            case .search: L10n.Common.add
            }
        }
    }
}

public enum WatchNavigation {
    /// Releasing the carousel on a section opens it after this many seconds (Marco: 1–2 s).
    public static let autoOpenDelay: Double = 1.4

    /// The carousel index for a Digital Crown value (one detent per section), clamped.
    public static func index(crown value: Double, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count - 1, max(0, Int(value.rounded())))
    }

    /// The section after a horizontal swipe: left (negative) moves forward. A short drag stays.
    public static func index(after drag: Double, from current: Int, count: Int, threshold: Double = 18) -> Int {
        guard count > 0, abs(drag) >= threshold else { return min(max(current, 0), max(count - 1, 0)) }
        let step = max(1, Int((abs(drag) / 60).rounded()))
        let next = drag < 0 ? current + step : current - step
        return min(count - 1, max(0, next))
    }

    /// A post's place on a small card: the label cut to `limit` characters with "…", like
    /// "xHain, Ber…" in the Posts frame.
    public static func shortPlace(_ label: String?, limit: Int = 11) -> String? {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        guard label.count > limit else { return label }
        let cut = label.prefix(max(1, limit - 1)).trimmingCharacters(in: .whitespaces)
        return cut + "…"
    }

    /// The share link under the QR code without the scheme ("socialhub.com/connect#…").
    public static func displayLink(_ url: String, limit: Int = 26) -> String {
        var text = url
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}
