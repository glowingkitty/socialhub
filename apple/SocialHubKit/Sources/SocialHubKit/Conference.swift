// Conferences: venues, parent events and imported schedules (docs/specs/conference-schedules.md).
// Models of the server's `conference` summary and `imported` block, their decoding (tolerant:
// every key may be missing), the programme grouping (days → rooms), search and the label of a
// search result. Change notices are in ConferenceChanges.swift.
// Web counterpart: frontend/src/lib/conference.ts.
import Foundation

public struct ConferenceSource: Codable, Hashable, Sendable {
    public var name: String
    public var url: String
    public var licence: String? = nil
    public var attribution: String? = nil
    public init(name: String, url: String, licence: String? = nil, attribution: String? = nil) {
        self.name = name; self.url = url; self.licence = licence; self.attribution = attribution
    }
}

/// `conference: {id, name, short_name, parent_event_id, ticket_required, timezone, starts_on, ends_on, session_count, source}`.
public struct ConferenceSummary: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var shortName: String? = nil
    public var parentEventId: String? = nil
    public var ticketRequired = false
    public var timezone: String? = nil
    public var startsOn: String? = nil
    public var endsOn: String? = nil
    public var sessionCount = 0
    public var source: ConferenceSource? = nil

    public init(id: String, name: String, shortName: String? = nil, parentEventId: String? = nil, ticketRequired: Bool = false,
                timezone: String? = nil, startsOn: String? = nil, endsOn: String? = nil, sessionCount: Int = 0,
                source: ConferenceSource? = nil) {
        self.id = id; self.name = name; self.shortName = shortName; self.parentEventId = parentEventId
        self.ticketRequired = ticketRequired; self.timezone = timezone; self.startsOn = startsOn; self.endsOn = endsOn
        self.sessionCount = sessionCount; self.source = source
    }

    /// "40C3" (the short name when the config has one).
    public var label: String { shortName ?? name }
    public var zone: TimeZone { timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Berlin") ?? .current }
}

/// What the time and room were before the last change (`imported.change.previous`).
public struct ImportedChange: Codable, Hashable, Sendable {
    /// "time", "room", "time_room" or "restored".
    public var kind: String
    public var at: String? = nil
    public var previousStartsAt: String? = nil
    public var previousEndsAt: String? = nil
    public var previousRoom: String? = nil
    public init(kind: String, at: String? = nil, previousStartsAt: String? = nil, previousEndsAt: String? = nil, previousRoom: String? = nil) {
        self.kind = kind; self.at = at; self.previousStartsAt = previousStartsAt; self.previousEndsAt = previousEndsAt
        self.previousRoom = previousRoom
    }
}

/// `imported: {feed_kind, revision, cancelled, change, page_url}` plus the session's own details.
public struct ImportedInfo: Codable, Hashable, Sendable {
    /// "official" or "self_organised".
    public var feedKind: String? = nil
    public var revision = 0
    public var cancelled = false
    public var change: ImportedChange? = nil
    public var pageUrl: String? = nil
    public var track: String? = nil
    public var sessionType: String? = nil
    public var speakers: [String]? = nil
    public init(feedKind: String? = nil, revision: Int = 0, cancelled: Bool = false, change: ImportedChange? = nil,
                pageUrl: String? = nil, track: String? = nil, sessionType: String? = nil, speakers: [String]? = nil) {
        self.feedKind = feedKind; self.revision = revision; self.cancelled = cancelled; self.change = change
        self.pageUrl = pageUrl; self.track = track; self.sessionType = sessionType; self.speakers = speakers
    }
    public var selfOrganised: Bool { feedKind == "self_organised" }
}

/// `GET /events/{id}/schedule`: the conference and its whole programme.
public struct ConferenceProgramme: Equatable, Sendable {
    public var conference: ConferenceSummary?
    public var sessions: [EventItem]
    public var generatedAt: String?
    public init(conference: ConferenceSummary?, sessions: [EventItem], generatedAt: String? = nil) {
        self.conference = conference; self.sessions = sessions; self.generatedAt = generatedAt
    }
}

public enum ConferenceViews {
    public static func summary(_ value: JSONValue) -> ConferenceSummary? {
        guard let id = value["id"].text else { return nil }
        var source: ConferenceSource?
        if let name = value["source"]["name"].text {
            source = ConferenceSource(name: name, url: value["source"]["url"].string ?? "", licence: value["source"]["licence"].text,
                                      attribution: value["source"]["attribution"].text)
        }
        return ConferenceSummary(id: id, name: value["name"].string ?? id, shortName: value["short_name"].text,
                                 parentEventId: value["parent_event_id"].text, ticketRequired: value["ticket_required"].bool ?? false,
                                 timezone: value["timezone"].text, startsOn: value["starts_on"].text, endsOn: value["ends_on"].text,
                                 sessionCount: value["session_count"].int ?? 0, source: source)
    }

    static func change(_ value: JSONValue) -> ImportedChange? {
        guard let kind = value["kind"].text else { return nil }
        let previous = value["previous"]
        return ImportedChange(kind: kind, at: value["at"].text, previousStartsAt: previous["starts_at"].text,
                              previousEndsAt: previous["ends_at"].text, previousRoom: previous["room"].text)
    }

    /// The extra fields of an event view: ticket flag, the conference of a parent or a search result, and
    /// everything of an imported session. Called by `ItemViews.event`.
    static func apply(_ view: JSONValue, body: EventBody, to item: inout EventItem) {
        let conference = summary(view["conference"])
        item.conference = conference
        item.ticketRequired = body.ticketRequired ?? view["item"]["ticket_required"].bool
            ?? (conference?.ticketRequired == true ? true : nil)
        let imported = view["imported"]
        guard imported.object != nil else {
            item.cancelled = view["item"]["cancelled"].bool
            return
        }
        let details = view["item"]
        item.room = details["room"].text
        let cancelled = imported["cancelled"].bool ?? details["cancelled"].bool ?? false
        item.cancelled = cancelled
        // A session's place is its room; without one the page says "Room to be announced".
        item.venue = item.room ?? ""
        let speakers = details["speakers"].array?.compactMap(\.text)
        item.imported = ImportedInfo(feedKind: imported["feed_kind"].text, revision: imported["revision"].int ?? 0, cancelled: cancelled,
                                     change: change(imported["change"]),
                                     pageUrl: imported["page_url"].text ?? view["listing_source"]["url"].text,
                                     track: details["track"].text, sessionType: details["session_type"].text, speakers: speakers)
        if let speakers, !speakers.isEmpty { item.host = speakers.joined(separator: ", ") }
        // Times are the conference's, whatever this device's zone is.
        let zone = TimeZone(identifier: body.timezone) ?? conference?.zone ?? .current
        item.date = ItemDates.dateLabel(body.startsAt, timeZone: zone)
        item.time = ItemDates.timeLabel(body.startsAt, body.endsAt, timeZone: zone)
        if item.parentEventId == nil { item.parentEventId = conference?.parentEventId }
    }

    /// One session or event view of the schedule or the search.
    public static func session(_ view: JSONValue, conference: ConferenceSummary? = nil) -> EventItem? {
        guard var item = ItemViews.event(view, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:)) else { return nil }
        if item.conference == nil { item.conference = conference }
        if item.parentEventId == nil { item.parentEventId = conference?.parentEventId }
        if item.ticketRequired == nil, let conference, conference.ticketRequired { item.ticketRequired = true }
        return item
    }

    public static func programme(_ response: JSONValue) -> ConferenceProgramme {
        let conference = summary(response["conference"])
        let sessions = (response["sessions"].array ?? []).compactMap { session($0, conference: conference) }
        return ConferenceProgramme(conference: conference, sessions: sessions, generatedAt: response["generated_at"].text)
    }

    /// `GET /events/search`: sessions and events, each with its `conference`.
    public static func searchResults(_ response: JSONValue) -> [EventItem] {
        (response["events"].array ?? response["results"].array ?? response["items"].array ?? []).compactMap { session($0) }
    }

    public static let minimumSearch = 2

    /// The path below `/public/` for the server search, nil under two characters.
    public static func searchPath(_ query: String, limit: Int = 20) -> String? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= minimumSearch else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return "events/search?q=\(encoded)&limit=\(limit)" // i18n-ignore: URL path
    }

    public static func schedulePath(_ eventId: String) -> String { "events/\(eventId)/schedule" } // i18n-ignore: URL path
}

// MARK: Programme: days and rooms

public struct ProgrammeRoom: Equatable, Sendable {
    /// nil: the feed gave no room yet ("Room to be announced").
    public var name: String?
    public var sessions: [EventItem]
}

public struct ProgrammeDay: Equatable, Sendable {
    /// "2026-12-27" in the conference's zone.
    public var key: String
    public var start: Date?
    public var rooms: [ProgrammeRoom]
}

public enum Programme {
    public static func dayKey(_ startsAt: String?, timeZone: TimeZone) -> String? {
        guard let date = ItemDates.date(startsAt) else { return nil }
        return SharedFormatters.string(date, .format("yyyy-MM-dd"), locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone) // i18n-ignore: date key
    }

    public static func roomName(_ session: EventItem) -> String? {
        let room = (session.room ?? session.venue).trimmingCharacters(in: .whitespacesAndNewlines)
        return room.isEmpty ? nil : room
    }

    public static func before(_ a: EventItem, _ b: EventItem) -> Bool {
        let left = ItemDates.date(a.startsAt) ?? .distantFuture, right = ItemDates.date(b.startsAt) ?? .distantFuture
        return left != right ? left < right : a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// Days in order, each with its rooms (by the first session in them; rooms without a name last),
    /// each room's sessions by start. Cancelled sessions stay in place.
    public static func days(_ sessions: [EventItem], timeZone: TimeZone) -> [ProgrammeDay] {
        var byDay: [String: [EventItem]] = [:]
        for session in sessions {
            guard let key = dayKey(session.startsAt, timeZone: timeZone) else { continue }
            byDay[key, default: []].append(session)
        }
        return byDay.keys.sorted().map { key in
            let list = (byDay[key] ?? []).sorted(by: before)
            var order: [String] = []
            var named: [String: [EventItem]] = [:]
            var pending: [EventItem] = []
            for session in list {
                if let room = roomName(session) {
                    if named[room] == nil { order.append(room) }
                    named[room, default: []].append(session)
                } else {
                    pending.append(session)
                }
            }
            var rooms = order.map { ProgrammeRoom(name: $0, sessions: named[$0] ?? []) }
            if !pending.isEmpty { rooms.append(ProgrammeRoom(name: nil, sessions: pending)) }
            return ProgrammeDay(key: key, start: ItemDates.date(list.first?.startsAt), rooms: rooms)
        }
    }

    /// Every word of the query is in the title, room, speakers, track, type or text (any case, any accent).
    public static func search(_ sessions: [EventItem], query: String) -> [EventItem] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return sessions }
        return sessions.filter { session in
            let text = [session.title, session.room ?? session.venue, session.host ?? "", session.imported?.track ?? "",
                        session.imported?.sessionType ?? "", session.description].joined(separator: "\n")
            return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

// MARK: Labels

public enum ConferenceCopy {
    /// "At 40C3 · ticket required" on a session in the results; nil for anything else.
    public static func resultLabel(_ event: EventItem) -> String? {
        guard event.parentEventId != nil, let conference = event.conference else { return nil }
        return ConferenceText.searchResult(name: conference.label, ticketRequired: event.ticketRequired ?? conference.ticketRequired)
    }

    /// "Alex is interested in this talk" / "Alex and 2 others you met are interested in this talk".
    public static func talkInterest(names: [String]) -> String {
        guard let first = names.first else { return "" }
        let name = Gatherings.firstName(first)
        return names.count == 1 ? ConferenceText.interestedTalkOne(name: name)
            : ConferenceText.interestedTalkMore(name: name, others: names.count - 1)
    }

    public static func isTicketed(_ event: EventItem) -> Bool { event.ticketRequired ?? event.conference?.ticketRequired ?? false }
}

extension EventItem {
    /// A community listing, an imported session or a conference: joined and starred in the private list
    /// (never a sign-up on the server).
    public var isListingLike: Bool { listingSource != nil || imported != nil || conference != nil }
}
