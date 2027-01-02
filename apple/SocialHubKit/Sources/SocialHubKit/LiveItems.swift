// Events and projects on the live core: the upcoming events list, one event, a person's
// projects, creating and editing (media through the post upload queue), deleting, RSVPs, the
// host's attendee list, the calendar file, in-app notices and reports. The ops and their JSON
// are the web worker's (crates/socialhub-web-core `Session::call`, docs/specs/events-projects.md).
//
// Web counterparts: frontend/src/lib/backend/real.ts (events, projects, saveItem, toEvent),
// frontend/src/lib/backend/types.ts (EventsBackend, ProjectsBackend, ItemNotice)
import Foundation

/// What saving an event or project returns (web `PublishResult`).
public struct ItemSaveOutcome: Equatable, Sendable {
    public var id: String
    public var status: String
    public var reason: String?
    public var blocked: Bool { status == PostStatus.blocked.rawValue }
    public init(id: String, status: String, reason: String? = nil) { self.id = id; self.status = status; self.reason = reason }
}

extension LiveSession {
    /// Account id → the app's person id and shown name (connections as everywhere else).
    func itemPerson(_ id: String, _ username: String) -> ItemPerson {
        let person = remember(["id": .string(id), "username": .string(username)])
        return ItemPerson(id: person, name: displayName(id, fallback: username))
    }

    func mapEvents(_ rows: [JSONValue]) -> [EventItem] {
        rows.compactMap { row in
            let host = row["author_id"].text.map { author in
                remember(["id": .string(author), "username": row["author"], "signing_public_key": row["author_key"]])
            }
            guard let event = ItemViews.event(row, ownId: status?.accountId, hostPerson: host, person: itemPerson) else { return nil }
            let media = LivePosts.media(row)
            if !media.isEmpty { postMediaItems[event.id] = media } else { postMediaItems[event.id] = nil }
            return event
        }
    }

    /// Reloads the upcoming events (web `events.refresh`); `interests`: only public events with one of them.
    public func refreshEvents(interests: [String] = []) async throws {
        guard phase == .signedIn else { return }
        let args: JSONValue = interests.isEmpty ? [:] : ["interests": .string(interests.joined(separator: ","))]
        let result = try await call("events", args)
        events = mapEvents(result["items"].array ?? [])
        onChange?()
        // The built-in conference schedule isn't in the server's list: it needs the same ids.
        if let preferences = try? await loadPreferences() {
            joinedListings = Self.joinedIds(preferences)
            interestedEvents = Self.interestedIds(preferences)
        }
        onChange?()
    }

    static func joinedIds(_ preferences: JSONValue) -> Set<String> {
        Set(preferences["joined_listings"].array?.compactMap(\.text) ?? [])
    }

    /// Join or leave a community listing: private to the account, synced, unknown to the server.
    public func joinListing(_ id: String, joined: Bool) async throws {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let settings = try await call("listing_join", ["id": .string(id), "joined": .bool(joined)])
        joinedListings = Self.joinedIds(settings)
        interestedEvents = Self.interestedIds(settings)
        if let index = events?.firstIndex(where: { $0.id == id }) {
            events?[index].going = joined
            if joined { events?[index].interested = false }
        }
        onChange?()
    }

    public func events(at space: String) async throws -> [EventItem] {
        let result = try await call("events_at_space", ["space": .string(space)])
        return mapEvents(result["items"].array ?? [])
    }

    /// One event, fresh from the core (also one that is not in the list, e.g. from a notice).
    public func event(_ id: String) async throws -> EventItem? {
        let view = try await call("event_get", ["id": .string(id)])
        guard let event = mapEvents([view]).first else { return nil }
        if let index = events?.firstIndex(where: { $0.id == id }) { events?[index] = event }
        onChange?()
        return event
    }

    /// The `item_create`/`item_update` arguments (web real.ts `saveItem`).
    public static func itemArgs(kind: String, item: JSONValue, audience: ItemAudience, invitees: [String],
                                media: [JSONValue], id: String?) -> JSONValue {
        var args: JSONValue = ["kind": .string(kind), "item": item, "audience": .string(audience.rawValue),
                               "invitees": .array(invitees.map { .string($0.hasPrefix(LiveMirror.personPrefix) ? String($0.dropFirst(LiveMirror.personPrefix.count)) : $0) }),
                               "media": .array(media)]
        if let id { args["id"] = .string(id) }
        return args
    }

    func saveItem(kind: String, item: JSONValue, audience: ItemAudience, invitees: [String], media: [ItemMediaRef],
                  id: String?, progress: (@MainActor (PostingStage) -> Void)?) async throws -> ItemSaveOutcome {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let fresh = media.compactMap { if case .new(let m) = $0 { m } else { nil } }
        let handles = try await uploads.ready(fresh, progress: progress)
        progress?(audience == .everyone ? .checking : .sending)
        var next = 0
        let refs: [JSONValue] = media.map { ref in
            switch ref {
            case .keep(let index): return ["keep": .number(Double(index))]
            case .new:
                defer { next += 1 }
                return .string(handles[next])
            }
        }
        let result = try await call(id == nil ? "item_create" : "item_update",
                                    Self.itemArgs(kind: kind, item: item, audience: audience,
                                                  invitees: audience == .invited ? invitees : [], media: refs, id: id))
        uploads.consumed(fresh.map(\.id))
        let status = result["status"].text ?? PostStatus.published.rawValue
        if status == PostStatus.blocked.rawValue { for item in fresh { uploads.add(item) } }
        if let id { postMediaItems[id] = nil }
        return ItemSaveOutcome(id: result["id"].text ?? id ?? "", status: status, reason: result["moderation"]["reason"].text)
    }

    /// Create (`id` nil) or edit an event; the list reloads unless it was blocked.
    public func saveEvent(_ body: EventBody, audience: ItemAudience, invitees: [String], media: [ItemMediaRef], id: String?,
                          progress: (@MainActor (PostingStage) -> Void)? = nil) async throws -> ItemSaveOutcome {
        let outcome = try await saveItem(kind: "event", item: ItemViews.json(body), audience: audience, invitees: invitees,
                                         media: media, id: id, progress: progress)
        if !outcome.blocked {
            try? await refreshEvents()
            if events?.contains(where: { $0.id == outcome.id }) != true,
               let created = try? await event(outcome.id), isSignedIn {
                rememberEvent(created)
            }
        }
        return outcome
    }

    public func saveProject(_ body: ProjectBody, audience: ItemAudience, media: [ItemMediaRef], id: String?,
                            progress: (@MainActor (PostingStage) -> Void)? = nil) async throws -> ItemSaveOutcome {
        let outcome = try await saveItem(kind: "project", item: ItemViews.json(body), audience: audience, invitees: [],
                                         media: media, id: id, progress: progress)
        if !outcome.blocked { _ = try? await projects(of: "me") }
        return outcome
    }

    /// Deletes one's own event or project (people who answered an event are told).
    public func deleteItem(_ id: String) async throws {
        try await call("item_delete", ["id": .string(id)])
        events?.removeAll { $0.id == id }
        for key in projects.keys { projects[key]?.removeAll { $0.id == id } }
        postMediaItems[id] = nil
        onChange?()
    }

    /// Going, interested, not going; nil leaves. The event's counts update in place.
    /// Without an account: going or not, for public events (the star is kept in an account).
    public func rsvp(_ id: String, status: RsvpStatus?) async throws {
        guard phase == .signedIn || (phase == .guest && status != .interested) else { throw CoreError.accountRequired }
        // Interested is private (never sent to the server); not going and leaving clear it.
        if status == .interested {
            try await setInterested(id, true, listing: isListing(id))
            return
        }
        if events?.first(where: { $0.id == id })?.interested == true || interestedEvents.contains(id) {
            try await setInterested(id, false, listing: isListing(id))
            if status == nil { return }
        }
        let result = try await call(status == nil ? "event_leave" : "event_rsvp",
                                    status.map { ["id": .string(id), "status": .string($0.rawValue)] } ?? ["id": .string(id)])
        try await applyRsvp(id, result)
    }

    /// A community listing or an imported session: marks live in the private list only.
    func isListing(_ id: String) -> Bool {
        events?.first { $0.id == id }?.listingSource != nil || knownListingIds.contains(id)
    }

    /// Sign up ("going") with the event's form; the core seals the answers to the host (web
    /// real.ts `events.signup`).
    public func signup(_ id: String, answers: [String: String]) async throws {
        guard phase == .signedIn || phase == .guest else { throw CoreError.accountRequired }
        let result = try await call("event_signup", ["id": .string(id), "answers": .object(answers.mapValues { .string($0) })])
        try await applyRsvp(id, result)
    }

    /// The new RSVP state onto the shown event; an answer that changes who sees the address
    /// reloads the event so the place matches (web real.ts `applyRsvp`).
    func applyRsvp(_ id: String, _ result: JSONValue) async throws {
        guard let index = events?.firstIndex(where: { $0.id == id }) else { return }
        let rsvp = ItemViews.rsvp(["rsvp": result], person: itemPerson)
        events?[index].rsvp = rsvp
        events?[index].going = rsvp.mine == .going && rsvp.approval != .pending && rsvp.approval != .declined
        onChange?()
        if events?[index].body?.place?.visibility == .attendees && events?[index].own != true {
            _ = try? await event(id)
        }
    }

    /// The host's list: going (also sign-ups waiting or declined) and interested, with each
    /// sign-up's answers opened on this device.
    public func attendees(_ id: String) async throws -> [ItemAttendee] {
        let result = try await call("event_attendees", ["id": .string(id)])
        return (result["attendees"].array ?? []).compactMap { ItemViews.attendee($0, person: itemPerson) }
    }

    /// The host accepts or declines a sign-up (`person`: the app's person id).
    public func decideSignup(_ id: String, person: String, accepted: Bool) async throws {
        let account = person.hasPrefix(LiveMirror.personPrefix) ? String(person.dropFirst(LiveMirror.personPrefix.count)) : person
        _ = try await call("event_decide", ["id": .string(id), "account": .string(account), "decision": .string(accepted ? "accepted" : "declined")])
        try? await refreshEvents()
    }

    /// Accepts or declines exactly these people together; with `who`, the host's setting changes in the same step.
    @discardableResult
    public func decideSignups(_ id: String, people: [String], accepted: Bool, who: WhoCanJoin? = nil) async throws -> EventJoining {
        let accounts = people.map { $0.hasPrefix(LiveMirror.personPrefix) ? String($0.dropFirst(LiveMirror.personPrefix.count)) : $0 }
        var args: [String: JSONValue] = ["id": .string(id), "accounts": .array(accounts.map { .string($0) }),
                                         "decision": .string(accepted ? "accepted" : "declined")]
        if let who { args["who"] = .string(who.rawValue) }
        let result = try await call("event_decide_all", .object(args))
        try? await refreshEvents()
        return EventJoining(result)
    }

    /// Who can join; with `who`, changed first (only the host's own events).
    public func eventJoining(_ id: String, who: WhoCanJoin? = nil) async throws -> EventJoining {
        let setting = EventJoining(try await call("event_joining", who.map { ["id": .string(id), "who": .string($0.rawValue)] } ?? ["id": .string(id)]))
        if who != nil, let index = events?.firstIndex(where: { $0.id == id }) {
            events?[index].whoCanJoin = setting.who
            onChange?()
        }
        return setting
    }

    /// The event's calendar file, written by the core: `(ics, filename)`.
    public func eventCalendar(_ id: String) async throws -> (ics: String, filename: String) {
        let result = try await call("event_ics", ["id": .string(id)])
        return (result["ics"].string ?? "", result["filename"].text ?? "event.ics")
    }

    public func itemNotices() async throws -> [ItemNotice] {
        guard phase == .signedIn else { return [] }
        return ItemViews.notices(try await call("item_notices"))
    }

    public func itemNoticesSeen(_ ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try await call("item_notices_seen", ["ids": .array(ids.map { .string($0) })])
    }

    /// Reports an event or project (private ones disclose only their own content key); it is hidden for you.
    public func reportItem(_ id: String, reason: String, note: String) async throws {
        try await call("report", ["kind": "post", "id": .string(id), "reason": .string(reason), "note": .string(note)])
        events?.removeAll { $0.id == id }
        for key in projects.keys { projects[key]?.removeAll { $0.id == id } }
        onChange?()
    }

    /// A person's projects as this account may see them: "me" or "acct:<id>" (profile Projects tab).
    @discardableResult
    public func projects(of personId: String) async throws -> [Project] {
        guard phase == .signedIn else { return [] }
        let author: String? = personId == "me" ? "me"
            : personId.hasPrefix(LiveMirror.personPrefix) ? String(personId.dropFirst(LiveMirror.personPrefix.count)) : nil
        guard let author else { return [] }
        let result = try await call("author_items", ["id": .string(author), "kind": "project"])
        let found = (result["items"].array ?? []).compactMap { liveProject($0) }
        projects[personId] = found
        onChange?()
        return found
    }

    /// One project by id as this account may see it (a project page opened from a link or a
    /// notice; end-to-end encrypted ones are opened by the core). nil when it isn't available
    /// (deleted, or not shared with this account). Web: real.ts `projects.get`.
    public func project(_ id: String) async throws -> Project? {
        guard phase == .signedIn else { return nil }
        let row: JSONValue
        do { row = try await call("item_get", ["id": .string(id)]) } catch { return nil }
        guard let project = liveProject(row) else { return nil }
        projects[Self.openedKey, default: []].removeAll { $0.id == project.id }
        projects[Self.openedKey, default: []].append(project)
        onChange?()
        return project
    }

    /// Where projects opened by id are kept (not a person's list).
    public static let openedKey = "opened"

    /// A project view from the core → the card/page entry; its media go to the media store.
    private func liveProject(_ row: JSONValue) -> Project? {
        guard let owner = row["author_id"].text, row["kind"].string.map({ $0 == "project" }) ?? true else { return nil }
        let member = remember(["id": .string(owner), "username": row["author"], "signing_public_key": row["author_key"]])
        guard let project = ItemViews.project(row, ownId: status?.accountId, memberId: member) else { return nil }
        let media = LivePosts.media(row)
        postMediaItems[project.id] = media.isEmpty ? nil : media
        return project
    }
}
