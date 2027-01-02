// What this device already holds, as the input of Home's shared logic (docs/specs/home.md). Nothing here
// leaves the device: no request is made for Home, and nothing it shows is reported.
//
// Web counterpart: frontend/src/lib/home/data.ts
import Foundation

/// When someone's shared city last changed, as this device saw it: presence itself carries no time.
public struct HomeSeenPlace: Codable, Equatable, Sendable {
    public var city: String
    public var since: Date?
    public init(city: String, since: Date? = nil) { self.city = city; self.since = since }
}

public struct HomeInput {
    public var now: Date
    public var timeZone = TimeZone.current
    /// You, with the place you are shown in.
    public var me: Person
    /// The city Home is about, and its centre.
    public var city: String
    public var centre: GeoPoint?
    public var grouper: ListGrouper
    public var people: [Person] = []
    public var chats: [Conversation] = []
    public var events: [EventItem] = []
    public var spaces: [SpaceItem] = []
    public var posts: [Post] = []
    public var marks: [String: [EventMarks.Mark]] = [:]
    public var birthdays: [String: BirthdayDay] = [:]
    public var blocked: Set<String> = []
    /// Sample content is never on Home.
    public var samplePeople: Set<String> = []
    public var sampleEvents: Set<String> = []
    public var sampleSpaces: Set<String> = []
    public var samplePosts: Set<String> = []
    public var picks: [HomePick] = []
    public var checkin: Checkins.EventCheckin?
    public var here: [String] = []
    public var checkinsOff = false
    public var history: JSONValue = .null
    public var seen: Set<String> = []
    public var places: [String: HomeSeenPlace] = [:]
    public var meId = "me"

    public init(now: Date, me: Person, city: String, centre: GeoPoint?, grouper: ListGrouper) {
        self.now = now; self.me = me; self.city = city; self.centre = centre; self.grouper = grouper
    }

    // MARK: Times

    public static func start(_ event: EventItem) -> Date? {
        ItemDates.date(event.startsAt) ?? ListGrouper.eventDate(event.date, time: event.time)
    }

    /// Without an end three hours count.
    public static func end(_ event: EventItem) -> Date? {
        if let end = ItemDates.date(event.endsAt) { return end }
        guard let start = start(event) else { return nil }
        if event.startsAt == nil, let clock = event.time.split(whereSeparator: { "–-".contains($0) }).dropFirst().last {
            let parts = clock.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0.prefix(2)) }
            if parts.count == 2, let end = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: start), end > start { return end }
        }
        return start.addingTimeInterval(3 * 3600)
    }

    public static func opensNow(_ space: SpaceItem, now: Date) -> OpeningWeek.Hours? {
        guard let next = OpeningWeek(space.hours)?.next(now: now), next.open else { return nil }
        return next.hours
    }

    /// The other person of a 1:1 chat.
    public static func partner(_ chat: Conversation) -> String? {
        chat.group == nil && chat.personIds.count == 1 ? chat.personIds[0] : nil
    }

    private static func lastMessage(_ chat: Conversation) -> Message? { chat.messages.last { $0.system == nil } }
    public static func lastMessageAt(_ chat: Conversation) -> Date? {
        lastMessage(chat)?.sentAt ?? chat.lastActivityAt.flatMap(SharedFormatters.parseISO)
    }
    public static func wroteLast(_ chat: Conversation) -> String? { lastMessage(chat)?.authorId }

    // MARK: Places

    /// Every UTC offset (minutes) a city can have: solar time, an hour earlier, up to two later. Unknown: none.
    static func possibleOffsets(_ city: String?, here: String, now: Date, timeZone: TimeZone, grouper: ListGrouper) -> [Int] {
        if PeopleOrder.nearby(city, here, grouper: grouper) { return [timeZone.secondsFromGMT(for: now) / 60] }
        guard let point = grouper.knownCity(city) else { return [] }
        let solar = Int((point.longitude / 15).rounded()) * 60
        return [-60, 0, 60, 120].map { solar + $0 }
    }

    /// What this device knows of where people are; the first time it sees someone says nothing.
    public static func note(_ known: [String: HomeSeenPlace], people: [Person], now: Date) -> [String: HomeSeenPlace] {
        var next: [String: HomeSeenPlace] = [:]
        for person in people where person.connected {
            guard let city = person.currentCity, !city.isEmpty else { continue }
            if let before = known[person.id] {
                next[person.id] = before.city == city ? before : HomeSeenPlace(city: city, since: now)
            } else {
                next[person.id] = HomeSeenPlace(city: city)
            }
        }
        return next
    }

    private func distance(_ latitude: Double?, _ longitude: Double?) -> JSONValue {
        guard let latitude, let longitude, let centre else { return .null }
        return .number(Geo.distanceKm(centre, GeoPoint(latitude: latitude, longitude: longitude)))
    }

    // MARK: Lists

    private func events(filtered: Bool) -> JSONValue {
        let picked = Set(filtered ? picks.flatMap(\.interests) : [])
        return .array(events.compactMap { event -> JSONValue? in
            guard event.parentEventId == nil, let start = Self.start(event), let end = Self.end(event) else { return nil }
            let declined = event.rsvp?.approval == .declined
            let going = event.going && !declined && event.rsvp?.approval != .pending
            let interests = event.interests ?? []
            let missed = !going && !picked.isEmpty && picked.isDisjoint(with: interests)
            let out = event.cancelled == true || sampleEvents.contains(event.id) || declined || blocked.contains(event.hostId ?? "")
                || (event.own == true && !going) || missed
            let goers = EventMarks.going(event, marks: marks).filter { $0 != meId && !blocked.contains($0) }
            var value: [String: JSONValue] = ["id": .string(event.id), "start_ms": Self.ms(start), "end_ms": Self.ms(end)]
            value["going"] = .bool(going)
            value["interests"] = Self.list(interests)
            value["people"] = Self.list(goers)
            value["distance_km"] = distance(event.latitude ?? event.area?.latitude, event.longitude ?? event.area?.longitude)
            value["excluded"] = .bool(out)
            return .object(value)
        })
    }

    private func spaces(filtered: Bool) -> JSONValue {
        let picked = Set(filtered ? picks.flatMap(\.interests) : [])
        return .array(spaces.map { space -> JSONValue in
            let interests = space.interests ?? []
            let missed = !picked.isEmpty && picked.isDisjoint(with: interests)
            var value: [String: JSONValue] = ["id": .string(space.id), "interests": Self.list(interests)]
            value["open_now"] = .bool(Self.opensNow(space, now: now) != nil)
            value["distance_km"] = distance(space.latitude, space.longitude)
            value["excluded"] = .bool(missed || sampleSpaces.contains(space.id) || blocked.contains(space.hostId ?? ""))
            return .object(value)
        })
    }

    private func person(_ person: Person, chat: Conversation?, whereabouts: PeopleOrder.Whereabouts) -> JSONValue {
        let relation = CircleOrder.relation(person)
        let home = PeopleOrder.home(of: person)
        let place = relation == .other ? .elsewhere : PeopleOrder.metPlace(person, whereabouts, grouper: grouper)
        let since = Self.ms(places[person.id]?.since)
        let offsets = Self.possibleOffsets(person.currentCity ?? home, here: whereabouts.here, now: now, timeZone: timeZone, grouper: grouper)
        let quiet = chat.map { $0.archived == true || ChatActions.isMuted($0, now: now) } ?? false
        var out: [String: JSONValue] = ["id": .string(person.id), "relation": .string(relation.rawValue)]
        switch place {
        case .inTown: out["place"] = "in_town"; out["arrived_ms"] = since
        case .local: out["place"] = "local"; out["returned_ms"] = since
        case .elsewhere: out["place"] = "elsewhere"
        }
        out["met_ms"] = Self.ms(person.meetingPlace?.date.flatMap { MeetingDate.parse($0) })
        out["met_event"] = Self.text(person.meetingPlace?.eventId)
        out["last_talk_ms"] = Self.ms(chat.flatMap(Self.lastMessageAt))
        out["needs_reply"] = .bool(chat.map(ReplyReminders.isUnanswered) ?? false)
        if let day = birthdays[person.id] { out["birthday"] = ["m": .number(Double(day.m)), "d": .number(Double(day.d))] }
        out["interests"] = Self.list(Interests.keys(of: person, met: relation != .other))
        out["utc_offsets"] = .array(offsets.map { JSONValue.number(Double($0)) })
        out["excluded"] = .bool(blocked.contains(person.id) || quiet)
        return .object(out)
    }

    // MARK: The two inputs

    public func plan() -> JSONValue {
        let whereabouts = PeopleOrder.whereabouts(me, fallback: city, grouper: grouper)
        let real = people.filter { !samplePeople.contains($0.id) }
        var talks: [String: Conversation] = [:]
        for chat in chats { if let id = Self.partner(chat), talks[id] == nil { talks[id] = chat } }
        let authors = Dictionary(real.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A post that is on Home now stays until the next part of the day, seen or not.
        let shown = Set((history["current"].array ?? []).compactMap(\.string))
        var input: JSONValue = ["now_ms": Self.ms(now), "utc_offset": .number(Double(timeZone.secondsFromGMT(for: now) / 60))]
        input["interests"] = Self.list(Interests.ownInterests(me).map(\.key))
        input["people"] = .array(real.map { person($0, chat: talks[$0.id], whereabouts: whereabouts) })
        input["chats"] = .array(chats.map { chat -> JSONValue in
            let last = Self.lastMessageAt(chat)
            let out = last == nil || chat.archived == true || chat.request != nil || ChatActions.isMuted(chat, now: now)
                || (chat.group == nil && chat.personIds.contains { blocked.contains($0) })
            return ["id": .string(chat.id), "person": Self.text(Self.partner(chat)), "last_ms": .number(Self.number(last)),
                    "needs_reply": .bool(ReplyReminders.isUnanswered(chat)), "excluded": .bool(out)]
        })
        input["events"] = events(filtered: true)
        input["spaces"] = spaces(filtered: true)
        input["posts"] = .array(posts.compactMap { post -> JSONValue? in
            guard let author = authors[post.authorId], let at = post.createdAt ?? ListGrouper.postDate(post.time) else { return nil }
            let old = seen.contains(post.id) && !shown.contains("post:\(post.id)")
            let out = samplePosts.contains(post.id) || blocked.contains(author.id)
                || !PostCircles.canViewPost(post, author: author, own: author.id == meId)
            return ["id": .string(post.id), "author": .string(author.id), "at_ms": Self.ms(at), "seen": .bool(old), "excluded": .bool(out)]
        })
        input["checkins_off"] = .bool(checkinsOff)
        if let checkin {
            input["checkin"] = ["event": .string(checkin.eventId), "ends_ms": Self.ms(checkin.endsAt), "here": Self.list(here)]
        }
        if !history.isNull { input["history"] = history }
        return input
    }

    public func visitor(people listed: [Person]) -> JSONValue {
        ["now_ms": Self.ms(now), "picks": .array(picks.map(\.json)), "topics": HomePicks.topicChoices(),
         "people": .array(listed.map { ["id": .string($0.id), "interests": Self.list(Interests.keys(of: $0, met: false))] }),
         "events": events(filtered: false), "spaces": spaces(filtered: false)]
    }

    public static func hide(_ key: String, forGood: Bool, history: JSONValue, now: Date, timeZone: TimeZone = .current) -> JSONValue {
        ["history": history.isNull ? [:] : history, "key": .string(key), "now_ms": ms(now),
         "utc_offset": .number(Double(timeZone.secondsFromGMT(for: now) / 60)), "for_good": .bool(forGood)]
    }

    private static func number(_ date: Date?) -> Double { ((date?.timeIntervalSince1970 ?? 0) * 1000).rounded() }
    static func ms(_ date: Date?) -> JSONValue { date == nil ? .null : .number(number(date)) }
    private static func text(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }
    private static func list(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }
}
