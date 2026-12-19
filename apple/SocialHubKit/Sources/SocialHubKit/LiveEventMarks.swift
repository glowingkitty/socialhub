import Foundation

extension LiveSession {
    /// Interested (or not any more): private to the account and the audience it chose. A member
    /// event's sign-up is dropped on the server; the mark itself never reaches it (web `events.interest`).
    public func setInterested(_ id: String, _ interested: Bool, listing: Bool) async throws {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        if interested && !listing { _ = try? await call("event_rsvp", ["id": .string(id), "status": .string("interested")]) }
        else {
            _ = try await call("event_mark", ["id": .string(id), "mark": interested ? .string("interested") : .null])
        }
        let settings = try await loadPreferences() ?? [:]
        joinedListings = Self.joinedIds(settings)
        interestedEvents = Self.interestedIds(settings)
        if let index = events?.firstIndex(where: { $0.id == id }) {
            events?[index].interested = interested
            if interested { events?[index].going = false }
        }
        onChange?()
    }

    public func loadEventAudience() async throws -> EventMarks.Audience {
        guard phase == .signedIn else { return .standard }
        return Self.audience(try await loadPreferences() ?? [:])
    }

    public func setEventAudience(_ audience: EventMarks.Audience) async throws -> EventMarks.Audience {
        guard phase == .signedIn else { return .standard }
        return Self.audience(try await call("event_audience", ["audience": .string(audience.rawValue)]))
    }

    static func audience(_ settings: JSONValue) -> EventMarks.Audience {
        settings["event_audience"].string.flatMap(EventMarks.Audience.init(rawValue:)) ?? .standard
    }

    /// The ids marked interested in the encrypted preferences (`i:<id>`).
    static func interestedIds(_ settings: JSONValue) -> Set<String> {
        Set((settings["event_marks"].array ?? []).compactMap(\.text).filter { $0.hasPrefix("i:") }.map { String($0.dropFirst(2)) })
    }
}
