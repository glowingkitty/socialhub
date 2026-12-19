// Change notices for starred sessions (docs/specs/conference-schedules.md "Who is notified"):
// the server cannot know who starred a session, so each device compares `imported.revision` and
// `cancelled` of the sessions it has marked with the last state it announced, and tells the person
// in the app (banner on the session) and with a local notification. Pure logic; the announced
// state (which sessions this person starred) is private and kept in the sealed PrivatePrefs. Web counterpart: frontend/src/lib/conference-changes.ts.
import Foundation

/// The state of a session when it was last announced (or first seen).
public struct ConferenceSeen: Codable, Equatable, Sendable {
    public var revision: Int
    public var cancelled: Bool
    public init(revision: Int, cancelled: Bool) { self.revision = revision; self.cancelled = cancelled }
}

public struct ConferenceNotice: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case moved, room, movedRoom, cancelled, restored }
    public var eventId: String
    public var title: String
    public var kind: Kind
    public var revision: Int
    /// The new room as shown ("Room to be announced" when there is none) and the new time ("Sun 27 Dec 11:35").
    public var room: String
    public var time: String
    public var id: String { "\(eventId):\(revision):\(kind.rawValue)" } // i18n-ignore: notification id
    public var text: String { ConferenceChanges.message(kind, title: title, room: room, time: time) }
}

public enum ConferenceChanges {
    public static let defaultsKey = "conferenceChangesSeen" // i18n-ignore: defaults key

    /// "Open Hardware: Moved to Sun 27 Dec 11:35, Hexenhaus" (the web's `changeLine`).
    public static func message(_ kind: ConferenceNotice.Kind, title: String, room: String, time: String) -> String {
        let change: String
        switch kind {
        case .moved: change = L10n.Events.changeMoved(time: time)
        case .room: change = L10n.Events.changeRoom(room: room)
        case .movedRoom: change = L10n.Events.changeMovedRoom(time: time, room: room)
        case .cancelled: change = L10n.Events.changeCancelled
        case .restored: change = L10n.Events.changeRestored
        }
        return L10n.Events.changeLine(title: title, change: change)
    }

    /// The conference's zone: its summary, the event's own, else Hamburg's.
    static func zone(_ item: EventItem) -> TimeZone {
        item.conference?.zone ?? item.body.flatMap { TimeZone(identifier: $0.timezone) } ?? TimeZone(identifier: "Europe/Berlin") ?? .current
    }

    /// "Sun 27 Dec 11:35".
    static func timeLabel(_ item: EventItem) -> String {
        guard let start = item.startsAt, let date = ItemDates.date(start) else { return item.time }
        let zone = zone(item)
        return "\(ItemDates.dateLabel(start, timeZone: zone)) \(ItemDates.clock(date, zone))" // i18n-ignore: no words (date and time)
    }

    static func state(_ item: EventItem) -> ConferenceSeen? {
        guard let imported = item.imported else { return nil }
        return ConferenceSeen(revision: imported.revision, cancelled: item.cancelled ?? imported.cancelled)
    }

    /// What changed since `seen`, from the session's own `change`.
    static func kind(_ item: EventItem, since seen: ConferenceSeen, now: ConferenceSeen) -> ConferenceNotice.Kind? {
        if now.cancelled && !seen.cancelled { return .cancelled }
        if !now.cancelled && seen.cancelled { return .restored }
        guard now.revision > seen.revision else { return nil }
        switch item.imported?.change?.kind {
        case "room": return .room
        case "time_room": return .movedRoom
        case "restored": return .restored
        default: return .moved
        }
    }

    /// Compares the sessions the person marked (Going or Interested) with what was announced.
    /// A session seen for the first time is only remembered (it was starred as it is now), so a
    /// change that happened before the star never notifies. Sessions no longer marked are forgotten.
    public static func check(marked: [EventItem], seen: [String: ConferenceSeen]) -> (notices: [ConferenceNotice], seen: [String: ConferenceSeen]) {
        var next: [String: ConferenceSeen] = [:]
        var notices: [ConferenceNotice] = []
        for item in marked {
            guard let now = state(item) else { continue }
            next[item.id] = now
            guard let before = seen[item.id], before != now, let kind = kind(item, since: before, now: now) else { continue }
            notices.append(ConferenceNotice(eventId: item.id, title: item.title, kind: kind, revision: now.revision,
                                            room: item.room ?? L10n.Events.roomPending, time: timeLabel(item)))
        }
        return (notices, next)
    }

    /// The remembered state with `marked` added as it is now (called when a session gets starred).
    public static func seeded(_ item: EventItem, in seen: [String: ConferenceSeen]) -> [String: ConferenceSeen] {
        guard let now = state(item), seen[item.id] == nil else { return seen }
        var next = seen
        next[item.id] = now
        return next
    }

    public static func load(_ defaults: UserDefaults = .standard) -> [String: ConferenceSeen] {
        PrivatePrefs.for(defaults).data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode([String: ConferenceSeen].self, from: $0) } ?? [:]
    }

    public static func save(_ seen: [String: ConferenceSeen], _ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(seen) { PrivatePrefs.for(defaults).set(data, forKey: defaultsKey) }
    }

    /// The banner on a marked session page: cancelled, or what changed and what it was before.
    public static func banner(_ item: EventItem, timeZone: TimeZone) -> String? {
        guard let imported = item.imported else { return nil }
        let room = item.room ?? L10n.Events.roomPending
        let time = timeLabel(item)
        if item.cancelled ?? imported.cancelled { return message(.cancelled, title: item.title, room: room, time: time) }
        guard imported.revision > 0, let change = imported.change else { return nil }
        let kind: ConferenceNotice.Kind
        switch change.kind {
        case "room": kind = .room
        case "time_room": kind = .movedRoom
        case "restored": return message(.restored, title: item.title, room: room, time: time)
        default: kind = .moved
        }
        var was: [String] = []
        if kind != .room, let start = change.previousStartsAt, let date = ItemDates.date(start) {
            was.append("\(ItemDates.dateLabel(start, timeZone: timeZone)) \(ItemDates.clock(date, timeZone))")
        }
        if kind != .moved { was.append(change.previousRoom ?? L10n.Events.roomPending) }
        let text = message(kind, title: item.title, room: room, time: time)
        return was.isEmpty ? text : "\(text) \(ConferenceText.wasAt(was.joined(separator: " · ")))" // i18n-ignore: no words (translated parts)
    }
}
