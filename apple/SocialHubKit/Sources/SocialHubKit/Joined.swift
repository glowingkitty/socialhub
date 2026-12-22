import Foundation

/// Joined events and saved spaces (docs/specs/events-projects.md "Joining"): what is upcoming,
/// how the Events and Spaces lists order and pin, and when reminders fire.
/// Web counterpart: frontend/src/lib/joined.ts.
public enum Joined {
    /// "My upcoming events" shows this many before "Show all".
    public static let upcomingShown = 3

    public static func start(_ event: EventItem) -> Date? { ItemDates.date(event.startsAt) }
    static func end(_ event: EventItem, start: Date?) -> Date? {
        ItemDates.date(event.endsAt) ?? start?.addingTimeInterval(3 * 3600)
    }

    private static func soonest(_ a: EventItem, _ b: EventItem, _ startOf: (EventItem) -> Date?) -> Bool {
        let left = startOf(a) ?? .distantFuture, right = startOf(b) ?? .distantFuture
        return left != right ? left < right : a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// Joined events that aren't over, soonest first.
    /// Going first, then interested, then the rest.
    private static func rank(_ event: EventItem) -> Int { event.going ? 0 : event.interested ? 1 : 2 }

    /// Events going to or interested in that aren't over: going first, then interested, soonest first.
    public static func upcoming(_ events: [EventItem], now: Date = Date(),
                                startOf: (EventItem) -> Date? = { Joined.start($0) }) -> [EventItem] {
        events.filter { event in
            guard event.going || event.interested else { return false }
            guard let end = end(event, start: startOf(event)) else { return true }
            return end > now
        }.sorted { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : soonest(a, b, startOf) }
    }

    /// It ended before `now` (no end: three hours after the start; no start: never).
    public static func isOver(_ event: EventItem, now: Date = Date(),
                              startOf: (EventItem) -> Date? = { Joined.start($0) }) -> Bool {
        guard let end = end(event, start: startOf(event)) else { return false }
        return end <= now
    }

    private static func newest(_ a: EventItem, _ b: EventItem, _ startOf: (EventItem) -> Date?) -> Bool {
        let left = startOf(a) ?? .distantPast, right = startOf(b) ?? .distantPast
        return left != right ? left > right : a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// The first entry of each id (the live list before the device's history).
    public static func unique(_ events: [EventItem]) -> [EventItem] {
        var seen = Set<String>()
        return events.filter { seen.insert($0.id).inserted }
    }

    /// Your past events: the ones you went to, were interested in or host (`mine`), newest first.
    public static func past(_ events: [EventItem], now: Date = Date(),
                            startOf: (EventItem) -> Date? = { Joined.start($0) },
                            mine: (EventItem) -> Bool = { $0.own == true }) -> [EventItem] {
        unique(events)
            .filter { ($0.going || $0.interested || mine($0)) && isOver($0, now: now, startOf: startOf) }
            .sorted { newest($0, $1, startOf) }
    }

    /// A profile's events: upcoming (in the given order) and past (newest first).
    public static func split(_ events: [EventItem], now: Date = Date(),
                             startOf: (EventItem) -> Date? = { Joined.start($0) }) -> (upcoming: [EventItem], past: [EventItem]) {
        let list = unique(events)
        return (list.filter { !isOver($0, now: now, startOf: startOf) },
                list.filter { isOver($0, now: now, startOf: startOf) }.sorted { newest($0, $1, startOf) })
    }

    /// At most this many events stay on the device for "Past" (FeedSnapshot `history`).
    public static let historyLimit = 200

    /// The device's event history after a fresh list: a fresh copy replaces the kept one, an
    /// event you no longer answered or host leaves, the rest stays (the server drops events once
    /// they end). Newest first, at most `historyLimit`. Web: joined.ts `keepHistory`.
    public static func keepHistory(_ kept: [EventItem], fresh: [EventItem], keep: (EventItem) -> Bool) -> [EventItem] {
        var byId = Dictionary(kept.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for event in fresh {
            if keep(event) { byId[event.id] = event } else { byId[event.id] = nil }
        }
        return Array(byId.values.sorted { newest($0, $1, { Joined.start($0) }) }.prefix(historyLimit))
    }

    public static func joinedFirst(_ events: [EventItem], startOf: (EventItem) -> Date? = { Joined.start($0) }) -> [EventItem] {
        events.sorted { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : soonest(a, b, startOf) }
    }

    public static func savedFirst(_ spaces: [SpaceItem], from: GeoPoint?, pointOf: (SpaceItem) -> GeoPoint?) -> [SpaceItem] {
        let ranked = spaces.enumerated().map { index, space -> (space: SpaceItem, distance: Double, index: Int) in
            var distance = Double.infinity
            if let from, let point = pointOf(space) { distance = Geo.distanceKm(from, point) }
            return (space, distance, index)
        }
        return ranked.sorted { a, b in
            if a.space.saved != b.space.saved { return a.space.saved }
            return a.distance != b.distance ? a.distance < b.distance : a.index < b.index
        }.map(\.space)
    }

    public struct Reminder: Equatable, Sendable {
        public enum Kind: String, Sendable { case morning, soon }
        public var id: String
        public var eventId: String
        public var kind: Kind
        public var date: Date
        public var title: String
        public var body: String
        /// A softer reminder for an event you are only interested in.
        public var interested = false
    }

    /// Every reminder id starts with this, so left events can be withdrawn after a relaunch.
    public static let reminderPrefix = "event-reminder:"
    /// iOS keeps 64 pending notifications per app; the rest belong to chats.
    public static let reminderLimit = 40

    /// The venue's name, and only for what is public anyway: a lock screen shows it.
    public static func reminderPlace(_ event: EventItem) -> String {
        let open = event.audience == nil || event.audience == .everyone
        return open && event.addressHidden != true && event.body?.online == nil ? event.venue : ""
    }

    /// Two reminders per joined event: at 08:00 local on its day (left out when the event starts
    /// before 09:30, where the hour-before one says enough) and an hour before. Past ones are
    /// left out. `locked` (app lock on): no title or place.
    public static func reminders(_ events: [EventItem], now: Date, calendar: Calendar = .current,
                                 locked: Bool = false, time: (Date) -> String) -> [Reminder] {
        // A cancelled session gets no reminder (the change notice says so).
        upcoming(events, now: now).filter { $0.cancelled != true }.flatMap { event -> [Reminder] in
            guard let start = start(event) else { return [] }
            let place = locked ? "" : reminderPlace(event)
            let title = locked ? L10n.Events.reminderPrivate : event.title
            let soft = !event.going
            let ends = end(event, start: start) ?? start
            // The short part in the title, the event and its times in the body (more room there):
            // "In 1 hour · xHain" / "Dream network · 14:00–18:00", "Today 14:00 · xHain" / "Dream network".
            func make(_ kind: Reminder.Kind, _ date: Date) -> Reminder {
                let when = kind == .morning ? L10n.Events.reminderToday(time: time(start)) : L10n.Events.reminderSoon
                let heading = place.isEmpty ? when : L10n.Events.reminderWithPlace(when: when, place: place)
                let body = soft ? L10n.Events.reminderTodayInterested(title: title)
                    : kind == .soon ? L10n.Events.reminderTimes(title: title, start: time(start), end: time(ends))
                    : title
                return Reminder(id: "\(reminderPrefix)\(event.id):\(kind.rawValue)", eventId: event.id, kind: kind, // i18n-ignore: id
                                date: date, title: heading, body: body, interested: soft)
            }
            var out: [Reminder] = []
            if let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: start),
               start.timeIntervalSince(morning) >= 5400 { out.append(make(.morning, morning)) }
            out.append(make(.soon, start.addingTimeInterval(-3600)))
            // Interested: one softer reminder (the morning one, else the hour before).
            if soft { out = Array(out.prefix(1)) }
            return out.filter { $0.date > now }
        }
        .sorted { $0.date < $1.date }
        .prefix(reminderLimit).map { $0 }
    }
}
