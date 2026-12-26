// "Is it one of these?" when publishing an event for everyone (docs/specs/events-projects.md
// "Duplicate check"): upcoming public events of other people whose title shares a word with the
// new one's, around its start and near its place. Nothing is searched while typing. Accounts ask
// the server through the core (`events_similar`); signed out the app reads
// `/public/events/similar`; the demo applies the same rules to its own events here.
//
// Web counterparts: frontend/src/lib/similar-events.ts, frontend/src/lib/backend/real.ts
// (events.similar). Server: crates/socialhub-server/src/gatherings.rs `similar_ids`.
import Foundation

public enum SimilarEvents {
    /// Shorter titles are not compared.
    public static let minChars = 3
    /// Publishing waits at most this long (seconds) for the answer.
    public static let wait = 2.0
    /// At most this many suggestions.
    public static let max = 5
    /// A suggestion overlaps this window around the chosen start.
    public static let window: TimeInterval = 24 * 60 * 60
    /// A suggestion with a map point lies within this distance of the chosen one.
    public static let radiusKm = 10.0

    public static var heading: String { L10n.Events.similarHeading }
    public static var hint: String { L10n.Events.similarHint }
    public static var dismiss: String { L10n.Events.similarDismiss }

    /// The event about to be published. The point is its place, unless it is online.
    public struct Query: Equatable, Sendable {
        public var title: String
        public var startsAt: String?
        public var latE6: Int?
        public var lonE6: Int?
        public init(title: String, startsAt: String? = nil, latE6: Int? = nil, lonE6: Int? = nil) {
            self.title = title; self.startsAt = startsAt; self.latE6 = latE6; self.lonE6 = lonE6
        }

        /// The core op's arguments (`events_similar`).
        public var args: JSONValue {
            var args: JSONValue = ["title": .string(title)]
            if let startsAt { args["starts_at"] = .string(startsAt) }
            if let latE6, let lonE6 { args["lat_e6"] = .number(Double(latE6)); args["lon_e6"] = .number(Double(lonE6)) }
            return args
        }

        /// The signed-out request's query items (`/public/events/similar`).
        public var queryItems: [URLQueryItem] {
            var items = [URLQueryItem(name: "q", value: title)]
            if let startsAt { items.append(URLQueryItem(name: "starts_at", value: startsAt)) }
            if let latE6, let lonE6 {
                items.append(URLQueryItem(name: "lat_e6", value: String(latE6)))
                items.append(URLQueryItem(name: "lon_e6", value: String(lonE6)))
            }
            return items
        }

        /// `/public/events/similar` under the API base, with `+` of a time offset escaped.
        public func publicURL(_ api: URL) -> URL? {
            guard var parts = URLComponents(url: api.appendingPathComponent("public/events/similar"), resolvingAgainstBaseURL: false) else { return nil }
            parts.queryItems = queryItems
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            return parts.url
        }
    }

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "our", "your", "you", "from", "into", "der", "die", "das", "und",
        "mit", "für", "von", "les", "des", "une", "con", "por", "del", "los", "las",
    ]

    /// Lowercase letter/digit words of 3+ characters, no stopwords, at most six, each once.
    public static func words(_ title: String) -> [String] {
        var out: [String] = []
        for word in title.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init) {
            if word.count >= 3 && !stopwords.contains(word) && !out.contains(word) { out.append(word) }
            if out.count == 6 { break }
        }
        return out
    }

    /// What to look for, or nil: only an event for everyone is compared. Any other audience is
    /// end-to-end encrypted, so its title never leaves the device readable.
    public static func query(title: String, audience: ItemAudience, startsAt: String? = nil, latE6: Int? = nil, lonE6: Int? = nil) -> Query? {
        guard audience == .everyone, shouldSearch(title) else { return nil }
        return Query(title: title.trimmingCharacters(in: .whitespacesAndNewlines), startsAt: startsAt, latE6: latE6, lonE6: lonE6)
    }

    /// The answer in time, or nothing: a slow search never holds up publishing. Cancelling the
    /// caller stops the search as well.
    public static func inTime(_ wait: TimeInterval = SimilarEvents.wait, _ search: @escaping @MainActor @Sendable () async -> [EventItem]) async -> [EventItem] {
        let (answers, answer) = AsyncStream<[EventItem]>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let asking = Task { @MainActor in
            answer.yield(await search())
        }
        let clock = Task {
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { answer.yield([]) }
        }
        defer {
            asking.cancel()
            clock.cancel()
            answer.finish()
        }
        for await found in answers { return found }
        return []
    }

    /// Whether the composer should search: 3+ characters and at least one meaningful word.
    public static func shouldSearch(_ title: String) -> Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).count >= minChars && !words(title).isEmpty
    }

    /// The demo's suggestions from `events` (the server's rules): public, not one's own, not over,
    /// sharing a title word; overlapping a day around the chosen start and within 10 km of the
    /// chosen point when those are known (sample events without times or points are kept). Best
    /// first: most shared words, then the closest start (undated last), then the nearest place.
    public static func matches(_ events: [EventItem], _ query: Query, meId: String = "me", now: Date = Date()) -> [EventItem] {
        guard shouldSearch(query.title) else { return [] }
        let words = words(query.title)
        let start = ItemDates.date(query.startsAt)
        let point = query.latE6.flatMap { lat in query.lonE6.map { GeoPoint(latitude: Double(lat) / 1e6, longitude: Double($0) / 1e6) } }
        var ranked: [(event: EventItem, shared: Int, apart: Double, distance: Double)] = []
        for event in events {
            if event.own == true || event.hostId == meId || (event.audience.map { $0 != .everyone } ?? false) || event.status != nil { continue }
            let begins = ItemDates.date(event.startsAt ?? event.body?.startsAt)
            let ends = ItemDates.date(event.endsAt ?? event.body?.endsAt)
            if let ends, ends <= now { continue }
            let title = event.title.lowercased()
            let shared = words.filter { title.contains($0) }.count
            if shared == 0 { continue }
            if let start, let begins {
                let until = ends ?? begins
                guard begins < start.addingTimeInterval(window), until > start.addingTimeInterval(-window) else { continue }
            }
            var distance = 0.0
            if let point {
                if event.body?.online != nil { continue }
                if let lat = event.latitude, let lon = event.longitude {
                    distance = Geo.distanceKm(point, GeoPoint(latitude: lat, longitude: lon))
                    if distance > radiusKm { continue }
                }
            }
            let apart: Double = start == nil ? 0 : begins.map { abs($0.timeIntervalSince(start!)) } ?? .infinity
            ranked.append((event, shared, apart, distance))
        }
        ranked.sort { a, b in
            if a.shared != b.shared { return a.shared > b.shared }
            if a.apart != b.apart { return a.apart < b.apart }
            return a.distance < b.distance
        }
        return ranked.prefix(max).map(\.event)
    }
}

extension LiveSession {
    /// "Is it one of these?" from the server (web `events.similar`): at most five public events of
    /// other people, opened like the events list (cover manifest and RSVP state).
    public func similarEvents(_ query: SimilarEvents.Query) async throws -> [EventItem] {
        guard phase == .signedIn else { return [] }
        let result = try await call("events_similar", query.args)
        return mapEvents(result["items"].array ?? [])
    }

    /// Keeps a picked suggestion in the events list so its page opens (web: added to `demo.events`).
    public func rememberEvent(_ event: EventItem) {
        if events?.contains(where: { $0.id == event.id }) == true { return }
        events = (events ?? []) + [event]
        onChange?()
    }
}
