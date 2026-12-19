// Public Congress calendar snapshot. Web counterpart: frontend/src/lib/conference-schedule.ts.
import Foundation

public enum CongressSchedule {
    public static let id = "40c3"

    private struct Feed: Decodable {
        let scheduleUrl: String
        let sessions: [Session]
    }

    private struct Session: Decodable {
        let id: String
        let title: String
        let startsAt: String
        let endsAt: String
        let url: String
        let room: String?
        let organizer: String?
    }

    public static func day(_ startsAt: String?) -> String? {
        guard let startsAt, let instant = ISO8601DateFormatter().date(from: startsAt) else { return nil }
        return localFormatter("yyyy-MM-dd").string(from: instant)
    }

    private static func localFormatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "Europe/Berlin")
        formatter.dateFormat = pattern
        return formatter
    }

    public static func events(from data: Data) throws -> [EventItem] {
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        var parent = EventItem(id: id, title: "40C3: Chaos Communication Congress", venue: "Hamburg Messe", // i18n-ignore: published conference title and venue
                               spaceId: "", date: "27–30 December 2026", time: "Hamburg local time", image: "", // i18n-ignore: canonical conference metadata
                               description: "Model Citizens, the 40th Chaos Communication Congress.", // i18n-ignore: published conference description
                               category: "Conference", attendees: [], going: false, address: "Hamburg, Germany", // i18n-ignore: canonical conference metadata
                               x: 0, y: 0, latitude: 53.5623, longitude: 9.9756,
                               startsAt: "2026-12-27T00:00:00+01:00", endsAt: "2026-12-31T00:00:00+01:00",
                               listingSource: ListingSource(name: "Chaos Computer Club", url: feed.scheduleUrl)) // i18n-ignore: organisation name
        parent.ticketRequired = true
        let iso = ISO8601DateFormatter()
        let date = localFormatter("EEE d MMM") // i18n-ignore: canonical date format for imported records
        let time = localFormatter("HH:mm")
        return [parent] + feed.sessions.compactMap { session in
            guard let start = iso.date(from: session.startsAt), let end = iso.date(from: session.endsAt) else { return nil }
            return EventItem(host: session.organizer, id: "\(id)-\(session.id)", title: session.title,
                             venue: session.room ?? "", spaceId: "", date: date.string(from: start),
                             time: "\(time.string(from: start))–\(time.string(from: end))",
                             image: "", description: "", category: "Session", attendees: [], going: false,
                             address: session.room == nil ? "" : parent.venue, x: 0, y: 0,
                             startsAt: session.startsAt, endsAt: session.endsAt,
                             listingSource: ListingSource(name: "Chaos Computer Club", url: session.url), // i18n-ignore: organisation name
                             parentEventId: id, ticketRequired: true, room: session.room, cancelled: false,
                             imported: ImportedInfo(feedKind: "official", pageUrl: session.url))
        }
    }
}
