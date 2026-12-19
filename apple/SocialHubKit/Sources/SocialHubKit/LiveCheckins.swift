// The live side of check-ins (docs/specs/check-ins.md): the shared Rust core's ops
// (`crates/socialhub-web-core/src/lib.rs` "Check-ins"). Event check-ins go to the server; space
// check-ins only into the sealed peer cards of the chosen audience. Swift only calls the ops and
// maps their JSON; nothing here sends a position.
//
// Web counterpart: frontend/src/lib/backend/real.ts (`checkins`).
import Foundation

/// A person checked in at the same event: a public directory card plus whether you've met.
public struct HerePerson: Equatable, Sendable {
    public var person: Person
    public var met: Bool
    public init(person: Person, met: Bool) { self.person = person; self.met = met }
}

public struct HereList: Equatable, Sendable {
    public var eventId: String
    public var people: [HerePerson]
    /// Everyone else checked in, people without a public profile included.
    public var count: Int
    public init(eventId: String, people: [HerePerson], count: Int) {
        self.eventId = eventId; self.people = people; self.count = count
    }
}

extension LiveSession {
    /// "I'm here" at an event (already the parent of a sub-event). The window goes along for
    /// events the server can't read the time of; it ignores it for its own.
    public func checkIn(event: EventItem) async throws -> Checkins.EventCheckin {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        var args: [String: JSONValue] = ["id": .string(event.id)]
        if let window = Checkins.window(event) {
            args["starts_at"] = .string(window.startsAt)
            args["ends_at"] = .string(window.endsAt)
        }
        let out = try await call("event_checkin", .object(args))
        guard let checkin = Checkins.EventCheckin(out) else { throw CoreError("invalid_response") }
        return checkin
    }

    public func checkOut(eventId: String) async throws {
        guard phase == .signedIn else { return }
        _ = try await call("event_checkout", ["id": .string(eventId)])
    }

    /// Own running check-ins (event from the server, space from the encrypted preferences).
    public func ownCheckins() async throws -> (event: Checkins.EventCheckin?, space: Checkins.SpaceCheckin?) {
        guard phase == .signedIn else { return (nil, nil) }
        let event = try await call("event_checkin_own")
        let space = try await call("space_checkin_own")
        return (Checkins.EventCheckin(event["checkin"]), Checkins.SpaceCheckin(space["checkin"]))
    }

    /// Who else is here (only while checked in here): public cards, met first from the server.
    public func here(eventId: String) async throws -> HereList {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let out = try await call("event_checkins", ["id": .string(eventId)])
        let api = directoryAPI
        let people: [HerePerson] = (out["people"].array ?? []).compactMap { raw in
            guard let data = try? JSONEncoder().encode(raw),
                  let entry = try? JSONDecoder().decode(DirectoryPerson.self, from: data) else { return nil }
            return HerePerson(person: PublicDirectory.person(entry, api: api, signedIn: true), met: raw["met"].bool ?? false)
        }
        return HereList(eventId: out["event_id"].string ?? eventId, people: people, count: out["count"].int ?? people.count)
    }

    /// "I'm here" at a saved space: sealed peer cards for `audience`, optionally a notification.
    public func checkIn(space: SpaceItem, audience: Checkins.Audience, notify: Bool) async throws -> Checkins.SpaceCheckin {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let out = try await call("space_checkin", ["space": .string(space.id), "title": .string(space.title),
                                                   "audience": .string(audience.rawValue), "notify": .bool(notify)])
        guard let checkin = Checkins.SpaceCheckin(out["checkin"]) else { throw CoreError("invalid_response") }
        return checkin
    }

    public func checkOutSpace() async throws {
        guard phase == .signedIn else { return }
        _ = try await call("space_checkout")
    }

    public func checkinSettings() async throws -> Checkins.Settings {
        guard phase == .signedIn else { return Checkins.Settings() }
        return Checkins.Settings(try await call("checkin_settings"))
    }

    public func setCheckinSettings(_ change: [String: JSONValue]) async throws -> Checkins.Settings {
        guard phase == .signedIn else { return Checkins.Settings() }
        return Checkins.Settings(try await call("checkin_settings_set", ["change": .object(change)]))
    }

    /// Switching to another account: only the active one can be checked in.
    public func endAllCheckins() async throws {
        guard phase == .signedIn else { return }
        _ = try await call("checkins_end_all")
    }

    /// The `space_checkins` of a `peer_cards_sync` answer, by person id.
    func applySpaceCheckins(_ raw: [String: JSONValue]?) {
        guard let raw else { return }
        var next: [String: Checkins.PeerSpaceCheckin] = [:]
        for person in people {
            if let value = raw[person.coreId], let entry = Checkins.PeerSpaceCheckin(value) { next[person.id] = entry }
        }
        if next != peerSpaceCheckins { peerSpaceCheckins = next; onChange?() }
    }
}
