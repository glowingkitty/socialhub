import Foundation

/// Check-ins (docs/specs/check-ins.md): when "I'm here" is offered, what the People banner says,
/// who shows in "At 40C3 now" and in which order, which received space check-ins this device
/// shows, and which Live Activity state an event is in. Pure; nothing here sends a position.
/// Web counterpart: frontend/src/lib/checkins.ts.
public enum Checkins {
    /// Check-in opens this long before the start.
    public static let early: TimeInterval = 15 * 60
    /// A space check-in lasts at most this long.
    public static let spaceLength: TimeInterval = 3 * 3600
    /// "Near a saved space" and the geofence radius.
    public static let nearMetres: Double = 150
    /// An event without an end counts as three hours long (like the Events list).
    static let defaultLength: TimeInterval = 3 * 3600
    /// A Live Activity lasts at most this long (ActivityKit), so a longer event's activity is
    /// replaced by a fresh one shortly before (`liveRenewal`) when the app is in the foreground.
    public static let liveActivityLength: TimeInterval = 8 * 3600
    /// How long before its planned end a running activity of an ongoing event is replaced.
    public static let liveRenewal: TimeInterval = 10 * 60
    /// An event's Live Activity may start this long before the event starts (title, place, times
    /// and a countdown; "I'm here" once the window opens 15 minutes before).
    public static let liveActivityLead: TimeInterval = 2 * 3600
    /// iOS monitors at most this many regions per app.
    public static let maxRegions = 20

    public enum Audience: String, Codable, CaseIterable, Sendable { case nobody, met, close }

    public struct Settings: Codable, Equatable, Sendable {
        public var enabled = true
        public var audience: Audience = .met
        public var notify = false
        /// The first space check-in asked who to tell.
        public var asked = false
        /// Suggest check-ins near saved spaces (geofences).
        public var nearby = false
        /// Saved spaces never suggested.
        public var muted: [String] = []
        public init() {}

        /// From the core's `checkin_settings` (defaults for anything missing).
        public init(_ value: JSONValue) {
            enabled = value["enabled"].bool ?? true
            audience = value["audience"].string.flatMap(Audience.init(rawValue:)) ?? .met
            notify = value["notify"].bool ?? false
            asked = value["asked"].bool ?? false
            nearby = value["nearby"].bool ?? false
            muted = (value["muted"].array ?? []).compactMap(\.string)
        }
    }

    /// The first ask preselects the strongest privacy.
    public static let firstAskAudience: Audience = .nobody

    public struct EventCheckin: Equatable, Sendable {
        public var eventId: String
        public var endsAt: Date
        public init(eventId: String, endsAt: Date) { self.eventId = eventId; self.endsAt = endsAt }
        public init?(_ value: JSONValue) {
            guard let id = value["event_id"].string, let ends = ItemDates.date(value["ends_at"].string) else { return nil }
            self.init(eventId: id, endsAt: ends)
        }
    }

    public struct SpaceCheckin: Equatable, Sendable {
        public var spaceId: String
        public var until: Date
        public var audience: Audience
        public var notify: Bool
        public init(spaceId: String, until: Date, audience: Audience, notify: Bool) {
            self.spaceId = spaceId; self.until = until; self.audience = audience; self.notify = notify
        }
        /// The core's `{"s","u","a","n"}` (`u` in ms).
        public init?(_ value: JSONValue) {
            guard let space = value["s"].string, let until = value["u"].double,
                  let audience = value["a"].string.flatMap(Audience.init(rawValue:)) else { return nil }
            self.init(spaceId: space, until: Date(timeIntervalSince1970: until / 1000), audience: audience,
                      notify: value["n"].bool ?? false)
        }
    }

    /// A received space check-in (peer card): the space and when it ends.
    public struct PeerSpaceCheckin: Equatable, Sendable {
        public var spaceId: String
        public var until: Date
        public init(spaceId: String, until: Date) { self.spaceId = spaceId; self.until = until }
        public init?(_ value: JSONValue) {
            guard let space = value["s"].string, let until = value["u"].double,
                  value.object?.count == 2 else { return nil }
            self.init(spaceId: space, until: Date(timeIntervalSince1970: until / 1000))
        }
    }

    static func start(_ event: EventItem) -> Date? { ItemDates.date(event.startsAt) }
    public static func end(_ event: EventItem) -> Date? {
        ItemDates.date(event.endsAt) ?? start(event)?.addingTimeInterval(defaultLength)
    }

    /// The event a check-in belongs to: the parent of a sub-event (a conference talk), if known.
    public static func target(_ event: EventItem, in events: [EventItem]) -> EventItem {
        guard let parent = event.parentEventId else { return event }
        return events.first { $0.id == parent } ?? event
    }

    /// Whether `now` is within the event's check-in window.
    public static func windowOpen(_ event: EventItem, now: Date) -> Bool {
        guard let start = start(event), let end = end(event) else { return false }
        return now >= start.addingTimeInterval(-early) && now < end
    }

    /// Events "I'm here" is offered for now: joined or interested, the window open, once per
    /// parent, soonest first. `isFiller` leaves out demo filler.
    public static func offered(_ events: [EventItem], now: Date, isFiller: (EventItem) -> Bool = { _ in false }) -> [EventItem] {
        var seen = Set<String>()
        var out: [EventItem] = []
        for event in events where !isFiller(event) && (event.going || event.interested) {
            let target = target(event, in: events)
            guard !seen.contains(target.id), windowOpen(target, now: now) else { continue }
            seen.insert(target.id)
            out.append(target)
        }
        return out.sorted { a, b in
            let left = start(a) ?? .distantFuture, right = start(b) ?? .distantFuture
            return left != right ? left < right : a.title.localizedCompare(b.title) == .orderedAscending
        }
    }

    /// The window the server gets for an event it can't read the time of (private or bundled).
    public static func window(_ event: EventItem) -> (startsAt: String, endsAt: String)? {
        guard let start = start(event), let end = end(event) else { return nil }
        return (SharedFormatters.isoSeconds(start), SharedFormatters.isoSeconds(end))
    }

    /// A saved, not muted space within `nearMetres` of `at`, nearest first.
    public static func nearSavedSpace(_ spaces: [SpaceItem], at: GeoPoint?, muted: [String]) -> SpaceItem? {
        guard let at else { return nil }
        var best: (space: SpaceItem, metres: Double)?
        for space in spaces where space.saved && !muted.contains(space.id) {
            guard let latitude = space.latitude, let longitude = space.longitude else { continue }
            let metres = Geo.distanceMetres(at, GeoPoint(latitude: latitude, longitude: longitude))
            if metres <= nearMetres, best == nil || metres < best!.metres { best = (space, metres) }
        }
        return best?.space
    }

    public enum Banner: Equatable, Sendable {
        case event(EventItem)
        case space(SpaceItem)
        public var id: String {
            switch self {
            case .event(let event): event.id
            case .space(let space): space.id
            }
        }
    }

    /// The People banner: an event that is on (not checked in, not dismissed today) first, else a
    /// saved space you're near. Nothing while checked in somewhere or with check-ins off.
    public static func banner(settings: Settings, events: [EventItem], spaces: [SpaceItem],
                              event ownEvent: EventCheckin?, space ownSpace: SpaceCheckin?,
                              near: GeoPoint?, dismissed: [String], now: Date,
                              isFiller: (EventItem) -> Bool = { _ in false }) -> Banner? {
        guard settings.enabled else { return nil }
        if let ownEvent, ownEvent.endsAt > now { return nil }
        if let event = offered(events, now: now, isFiller: isFiller).first(where: { !dismissed.contains($0.id) }) {
            return .event(event)
        }
        if let ownSpace, ownSpace.until > now { return nil }
        guard settings.nearby, let space = nearSavedSpace(spaces, at: near, muted: settings.muted),
              !dismissed.contains(space.id) else { return nil }
        return .space(space)
    }

    /// The day "Not now" lasts for (local time).
    public static func dismissDay(_ now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// "At 40C3 now": people you've met first, then by how many interests you share, then the
    /// order the server gave (who checked in first).
    public static func orderHere<T>(_ people: [T], met: (T) -> Bool, shared: (T) -> Int) -> [T] {
        people.enumerated().map { (index: $0.offset, person: $0.element, met: met($0.element), score: shared($0.element)) }
            .sorted { a, b in
                if a.met != b.met { return a.met }
                if a.score != b.score { return a.score > b.score }
                return a.index < b.index
            }
            .map(\.person)
    }

    /// Received space check-ins this device shows: running, at a space it saved, not muted.
    public static func visible(_ received: [String: PeerSpaceCheckin], saved: Set<String>, muted: [String],
                               now: Date) -> [String: PeerSpaceCheckin] {
        received.filter { _, entry in entry.until > now && saved.contains(entry.spaceId) && !muted.contains(entry.spaceId) }
    }

    /// Received check-ins grouped by space (person ids sorted for a stable order).
    public static func bySpace(_ visible: [String: PeerSpaceCheckin]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (peer, entry) in visible { out[entry.spaceId, default: []].append(peer) }
        return out.mapValues { $0.sorted() }
    }

    // MARK: - Live Activity

    public enum LivePhase: String, Codable, Hashable, Sendable { case upcoming, onNow, checkedIn }

    /// When an event's Live Activity runs today: from `liveActivityLead` before the start (or
    /// now) for at most `liveActivityLength`, never past the event's end. Nil when it shouldn't
    /// start at `now` (too early, over, or today's part already done).
    public static func liveWindow(_ event: EventItem, now: Date) -> (start: Date, end: Date)? {
        guard let start = start(event), let end = end(event), now < end else { return nil }
        guard now >= start.addingTimeInterval(-liveActivityLead) else { return nil }
        return (now, min(end, now.addingTimeInterval(liveActivityLength)))
    }

    /// Events whose Live Activity may run at `now`: joined or interested (as their parent), from
    /// `liveActivityLead` before the start until the end, once per parent, soonest first.
    public static func offeredOrSoon(_ events: [EventItem], now: Date, isFiller: (EventItem) -> Bool = { _ in false }) -> [EventItem] {
        var seen = Set<String>()
        var out: [EventItem] = []
        for event in events where !isFiller(event) && (event.going || event.interested) {
            let target = target(event, in: events)
            guard !seen.contains(target.id), liveWindow(target, now: now) != nil else { continue }
            seen.insert(target.id)
            out.append(target)
        }
        return out.sorted { (start($0) ?? .distantFuture) < (start($1) ?? .distantFuture) }
    }

    /// The space or venue an event's Live Activity shows: the reminder's rules (public events with
    /// a visible address only), nothing while app lock is on.
    public static func livePlace(_ event: EventItem, locked: Bool) -> String {
        locked ? "" : Joined.reminderPlace(event)
    }

    /// "14:00–18:00" (the day's part of the event on the Live Activity).
    public static func liveTimes(start: Date, end: Date) -> String {
        "\(L10nFormat.time(start))–\(L10nFormat.time(end))" // i18n-ignore: a time range from formatted times
    }

    /// The Live Activity's Navigate link: the default maps app's directions to the event, or nil
    /// (app lock on, a hidden address, an online event or no address). `googleAppInstalled` comes
    /// from `canOpenURL(comgooglemaps://)`.
    public static func liveNavigate(_ event: EventItem, locked: Bool, app: MapsApp, googleAppInstalled: Bool) -> URL? {
        guard !locked, event.addressHidden != true, event.body?.online == nil,
              !event.address.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let place = MapDestination(name: event.venue, address: event.address, latitude: event.latitude, longitude: event.longitude)
        return app.navigateURL(place, googleAppInstalled: googleAppInstalled)
    }

    /// The phase an event's Live Activity shows at `now`.
    public static func livePhase(_ event: EventItem, checkedIn: Bool, now: Date) -> LivePhase {
        if checkedIn { return .checkedIn }
        return windowOpen(event, now: now) ? .onNow : .upcoming
    }

    /// The "started" mark of an activity: `"<day>|<event id>|<planned end, seconds>"`.
    public static func startedKey(eventId: String, until: Date, now: Date) -> String {
        "\(dismissDay(now))|\(eventId)|\(Int(until.timeIntervalSince1970))"
    }

    /// Whether the Live Activity for `eventId` may start now: not dismissed with "Not now" today,
    /// and not started today already, unless every activity started today for it ran (nearly) to
    /// its planned end while the event goes on (the 8-hour limit: a fresh one follows). A swiped
    /// away activity therefore doesn't come back the same day. `started` holds `startedKey`s
    /// (older builds wrote `"<day>|<event id>"`, which counts as started for the whole day).
    public static func mayStartLiveActivity(eventId: String, started: Set<String>, dismissed: [String], now: Date) -> Bool {
        guard !dismissed.contains(eventId) else { return false }
        let prefix = dismissDay(now) + "|" + eventId
        let marks = started.filter { $0 == prefix || $0.hasPrefix(prefix + "|") }
        return marks.allSatisfy { mark in
            guard let seconds = Double(mark.dropFirst(prefix.count + 1)), mark != prefix else { return false }
            return now >= Date(timeIntervalSince1970: seconds).addingTimeInterval(-liveRenewal)
        }
    }

    /// Whether a running activity planned to end at `until` should be replaced by a fresh one:
    /// the event goes on past it and its end is near (ActivityKit's 8-hour limit).
    public static func needsRenewal(until: Date, eventEnd: Date?, now: Date) -> Bool {
        guard let eventEnd, until < eventEnd, now < eventEnd else { return false }
        return now >= until.addingTimeInterval(-liveRenewal)
    }

    /// The regions to monitor: saved, not muted spaces with a position, nearest to `from` first
    /// (or in the given order without a position), at most `maxRegions`.
    public static func regions(_ spaces: [SpaceItem], from: GeoPoint?, settings: Settings) -> [SpaceItem] {
        guard settings.enabled, settings.nearby else { return [] }
        let candidates = spaces.filter { $0.saved && !settings.muted.contains($0.id) && $0.latitude != nil && $0.longitude != nil }
        guard let from else { return Array(candidates.prefix(maxRegions)) }
        return Array(candidates.enumerated().sorted { a, b in
            let left = Geo.distanceMetres(from, GeoPoint(latitude: a.element.latitude!, longitude: a.element.longitude!))
            let right = Geo.distanceMetres(from, GeoPoint(latitude: b.element.latitude!, longitude: b.element.longitude!))
            return left != right ? left < right : a.offset < b.offset
        }.map(\.element).prefix(maxRegions))
    }

    /// The notification a received space check-in push raises, or nil when this device must stay
    /// silent (space not saved, muted, check-ins off, expired, or not a check-in at all).
    public struct Notice: Equatable, Sendable {
        public var from: String
        public var spaceId: String
        public var spaceTitle: String
        public var until: Date
    }

    public static func notice(_ plaintext: Data, saved: Set<String>, settings: Settings, now: Date) -> Notice? {
        guard settings.enabled, let value = try? JSONDecoder().decode(JSONValue.self, from: plaintext),
              value["v"].double == 1, let from = value["from"].string,
              let space = value["checkin"]["s"].string, let until = value["checkin"]["u"].double else { return nil }
        let ends = Date(timeIntervalSince1970: until / 1000)
        guard ends > now, saved.contains(space), !settings.muted.contains(space) else { return nil }
        return Notice(from: from, spaceId: space, spaceTitle: value["checkin"]["t"].string ?? "", until: ends)
    }
}
