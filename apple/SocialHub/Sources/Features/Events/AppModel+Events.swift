// Events and Spaces actions: going/saved toggles with their toasts, adding a new event or
// space, lookups and map positions.
//
// Web counterparts: frontend/src/lib/demo.ts (toggleGoing, toggleSpace),
// frontend/src/lib/components/AppShell.tsx (saveNew), frontend/src/lib/gathering-geo.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    /// The live list, then the events this device kept after they ended ("Past").
    func event(_ id: String) -> EventItem? {
        catalogEvents.first { $0.id == id } ?? keptEvents.first { $0.id == id } ?? unlistedEvents[id]
    }

    /// An event opened by id that no list has: one that is over (the feed lists only running and
    /// upcoming events), or from an old notice or link. The server decides who may read it; an
    /// event this account can't see stays "not available" (same answer as for one that doesn't exist).
    func openUnlisted(_ id: String) async {
        guard event(id) == nil, let live = liveItems else { return }
        if let found = try? await live.event(id) { unlistedEvents[id] = found }
    }
    func space(_ id: String) -> SpaceItem? { catalogSpaces.first { $0.id == id } }

    var catalogSpaces: [SpaceItem] { guest.isLive ? liveSpaces : state.spaces }
    private static let congressEvents: [EventItem] = {
        guard let url = Bundle.main.url(forResource: "congress-40c3", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? CongressSchedule.events(from: data)) ?? []
    }()

    var catalogEvents: [EventItem] {
        let events = !guest.isLive ? state.events : guest.active ? publicEvents : state.events.filter { $0.live == true }
        // Sessions from the server (the schedule of a conference, the last search); the bundled
        // snapshot only when the server has told nothing about the conference (demo, offline).
        var known = Set(events.map(\.id))
        var extra = (conferenceProgrammes.values.flatMap(\.sessions) + searchedSessions).filter { known.insert($0.id).inserted }
        if conferenceProgrammes.isEmpty && !events.contains(where: { $0.conference != nil }) {
            extra += Self.congressEvents.filter { known.insert($0.id).inserted }
        }
        guard !joinedListings.isEmpty || !interestedEvents.isEmpty else { return events + extra }
        return events + extra.map { event in
            var event = event
            event.going = joinedListings.contains(event.id)
            event.interested = !event.going && interestedEvents.contains(event.id)
            return event
        }
    }

    func gatheringMention(kind: String, id: String) -> ChatMention? {
        switch kind {
        case "event": event(id).map { ChatMentions.mention($0) }
        case "space": space(id).map { ChatMentions.mention($0) }
        case "project": project(id).map { ChatMentions.mention($0) }
        default: nil
        }
    }

    func sessions(of eventId: String) -> [EventItem] {
        catalogEvents.filter { $0.parentEventId == eventId }.sorted { ($0.startsAt ?? "") < ($1.startsAt ?? "") }
    }

    func refreshSpaces() {
        guard guest.isLive else { return }
        restoreFeedCache()
        let revision = spaceCatalogRevision
        Task {
            // The 500 nearest to the current city (web real.ts spaces.refresh).
            let near = hereCenter
            if let live = guest.live, live.isSignedIn, let spaces = try? await live.catalogSpaces(near: near), live.isSignedIn {
                guard revision == spaceCatalogRevision else { return }
                liveSpaces = spaces
                scheduleFeedCacheSave()
            } else if guest.active, let value = try? await publicCatalog(SpaceViews.publicPath(near: near)) {
                guard guest.active, revision == spaceCatalogRevision else { return }
                liveSpaces = (value["spaces"].array ?? []).compactMap(SpaceViews.item)
            }
        }
    }

    /// `name` is a path below `/public/`, optionally with a query ("spaces?limit=500").
    func publicCatalog(_ name: String) async throws -> JSONValue {
        guard let base = publicAPI?.appendingPathComponent("public"),
              let url = URL(string: base.absoluteString + "/" + name) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    func events(at space: String) async throws -> [EventItem] {
        if let live = liveItems { return try await live.events(at: space) }
        if guest.isLive {
            let value = try await publicCatalog("events?space=\(space)")
            return ((value["events"].array ?? []) + (value["community_events"].array ?? [])).compactMap { view in
                ItemViews.event(view, ownId: nil, hostPerson: view["author"].text.map { PublicPreviewAPI.authorPrefix + $0 }) { id, name in
                    ItemPerson(id: id, name: name)
                }
            }.sorted { (ItemDates.date($0.startsAt) ?? .distantFuture) < (ItemDates.date($1.startsAt) ?? .distantFuture) }
        }
        return catalogEvents.filter {
            $0.spaceId == space && (ItemDates.date($0.endsAt) ?? .distantFuture) > Date()
        }.sorted { (ItemDates.date($0.startsAt) ?? .distantFuture) < (ItemDates.date($1.startsAt) ?? .distantFuture) }
    }

    /// "Is it one of these?" while creating an event (web EventComposer, `events.similar`):
    /// accounts ask the server, signed-out visitors the public endpoint, the demo its own events.
    func similarEvents(_ query: SimilarEvents.Query) async -> [EventItem] {
        if let live = liveItems { return (try? await live.similarEvents(query)) ?? [] }
        if guest.isLive {
            guard guest.active, let url = publicAPI.flatMap(query.publicURL) else { return [] }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return [] }
            return (value["events"].array ?? []).compactMap { view in
                ItemViews.event(view, ownId: nil, hostPerson: view["author"].text.map { PublicPreviewAPI.authorPrefix + $0 }) { id, name in
                    ItemPerson(id: id, name: name)
                }
            }
        }
        return SimilarEvents.matches(catalogEvents, query, meId: state.me.id)
    }

    /// Opens a picked suggestion's page instead of creating a duplicate (it joins the list first).
    func openSimilarEvent(_ event: EventItem) {
        if let live = liveItems {
            live.rememberEvent(event)
            mirrorLive()
            loadLiveMedia()
        } else if guest.isLive && guest.active && !publicEvents.contains(where: { $0.id == event.id }) {
            publicEvents.append(event)
        }
        openEvent(event.id)
    }

    func profileEvents(of person: Person, own: Bool) -> [EventItem] {
        let events = guest.isLive && !DemoFiller.isDemoFiller(person)
            ? catalogEvents.filter { $0.live == true } : catalogEvents
        // Upcoming and past: the events this device kept after they ended count too.
        return ProfileInfo.events(of: person, in: Joined.unique(events + keptEvents), own: own)
    }

    func point(of event: EventItem) -> GeoPoint { Gatherings.eventPoint(event, fixtures: fixtures) }
    func point(of space: SpaceItem) -> GeoPoint { Gatherings.point(space, fixtures: fixtures) }

    /// The current city's centre (first map view fits the places around it).
    var hereCenter: GeoPoint? { grouper.knownCity(here) }

    func mapPlaces(_ events: [EventItem]) -> [MapPlace] {
        events.map { event in
            if let area = event.area {
                return MapPlace(id: event.id, title: event.title, point: GeoPoint(latitude: area.latitude, longitude: area.longitude),
                                radiusM: area.radiusM)
            }
            return MapPlace(id: event.id, title: event.title, point: point(of: event),
                            locationName: event.addressHidden == true ? nil : (event.venue.isEmpty ? event.address : event.venue))
        }
    }

    func mapPlaces(_ spaces: [SpaceItem]) -> [MapPlace] {
        spaces.map { MapPlace(id: $0.id, title: $0.title, point: point(of: $0), locationName: $0.address, saved: $0.saved) }
    }

    func names(_ ids: [String]) -> [String] { ids.map { person($0)?.name ?? $0 } }

    func toggleGoing(_ id: String) {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        state.events[index].going.toggle()
        Haptics.like()
        notify(state.events[index].going ? L10n.Events.rsvpNoticeGoing : L10n.Events.rsvpNoticeLeave)
    }

    func toggleSaved(_ id: String) {
        if guest.isLive {
            guard let live = guest.live, live.isSignedIn, let space = space(id) else {
                notify(L10n.Spaces.signInToSave); return
            }
            Task {
                do {
                    try await live.saveSpace(id, saved: !space.saved)
                    refreshSpaces()
                } catch { notify(CoreErrors.message(error)) }
            }
            return
        }
        guard let index = state.spaces.firstIndex(where: { $0.id == id }) else { return }
        state.spaces[index].saved.toggle()
        Haptics.like()
        notify(state.spaces[index].saved ? L10n.Spaces.spaceSaved : L10n.Spaces.spaceUnsaved)
    }

    var gatheringFixtures: Bool {
        #if DEBUG
        return !guest.isLive && DataMode.fixturesRequested && !guest.active
        #else
        return false
        #endif
    }

    /// Sends signed-out visitors to the shared Log in / Create profile sheet.
    func mayComposeGathering() -> Bool {
        if liveItems != nil || gatheringFixtures { return true }
        guest.signupOpen = true
        return false
    }

    @discardableResult
    func writeSpace(_ draft: JSONValue, editing id: String?) async throws -> SpaceItem {
        guard let live = liveItems else { throw CoreError.accountRequired }
        let space = try await live.writeSpace(draft, editing: id)
        guard live.isSignedIn else { throw CoreError.accountRequired }
        spaceCatalogRevision += 1
        liveSpaces.removeAll { $0.id == space.id }
        liveSpaces.insert(space, at: 0)
        scheduleFeedCacheSave()
        return space
    }

    /// The event's venue: switch to Spaces and open the space there (web `venue()`).
    func openVenue(_ spaceId: String, reduced: Bool) {
        guard space(spaceId) != nil else { return }
        prepareSwitch(to: .spaces)
        // Like the shell's tab switch: the slide direction settles before the animated change.
        DispatchQueue.main.async {
            animate(reduced, Motion.section(reduced:)) {
                self.select(.spaces)
                self.show(.space(spaceId))
            }
        }
    }
}
