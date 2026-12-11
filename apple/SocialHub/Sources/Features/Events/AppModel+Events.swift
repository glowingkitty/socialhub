// Events and Spaces actions: going/saved toggles with their toasts, adding a new event or
// space, lookups and map positions.
//
// Web counterparts: frontend/src/lib/demo.ts (toggleGoing, toggleSpace),
// frontend/src/lib/components/AppShell.tsx (saveNew), frontend/src/lib/gathering-geo.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    func event(_ id: String) -> EventItem? { catalogEvents.first { $0.id == id } }
    func space(_ id: String) -> SpaceItem? { catalogSpaces.first { $0.id == id } }

    var catalogSpaces: [SpaceItem] { guest.isLive ? liveSpaces : state.spaces }
    private static let congressEvents: [EventItem] = {
        guard let url = Bundle.main.url(forResource: "congress-40c3", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? CongressSchedule.events(from: data)) ?? []
    }()

    var catalogEvents: [EventItem] {
        let events = !guest.isLive ? state.events : guest.active ? publicEvents : state.events.filter { $0.live == true }
        return events + Self.congressEvents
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
        Task {
            // The 500 nearest to the current city (web real.ts spaces.refresh).
            let near = hereCenter
            if let live = guest.live, live.isSignedIn, let spaces = try? await live.catalogSpaces(near: near), live.isSignedIn {
                liveSpaces = spaces
                scheduleFeedCacheSave()
            } else if guest.active, let value = try? await publicCatalog(SpaceViews.publicPath(near: near)) {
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
        return ProfileInfo.events(of: person, in: events, own: own)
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
            return MapPlace(id: event.id, title: event.title, point: point(of: event))
        }
    }

    func mapPlaces(_ spaces: [SpaceItem]) -> [MapPlace] {
        spaces.map { MapPlace(id: $0.id, title: $0.title, point: point(of: $0)) }
    }

    func names(_ ids: [String]) -> [String] { ids.map { person($0)?.name ?? $0 } }

    func toggleGoing(_ id: String) {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        state.events[index].going.toggle()
        Haptics.like()
        notify(state.events[index].going ? "You’re going! Added to your events." : "You’re no longer marked as going.")
    }

    func toggleSaved(_ id: String) {
        if guest.isLive {
            guard let live = guest.live, live.isSignedIn, let space = space(id) else {
                notify("Sign in to save a community space."); return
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
        notify(state.spaces[index].saved ? "Space saved." : "Space removed from saved.")
    }

    /// "Add event": a copy of the first event, you are going. Returns false without a name.
    @discardableResult
    func addEvent(title: String, location: String, date: Date, time: String, interests: [String] = []) -> Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let template = state.events.first ?? fixtures.events.first else { return false }
        var event = Gatherings.newEvent(from: template, id: UUID().uuidString.lowercased(), title: title, location: location, date: date, time: time,
                                         interests: interests)
        event.host = nil
        event.hostId = state.me.id
        state.events.insert(event, at: 0)
        notify("Your event has been added to the demo.")
        // The `event` moment for notification permission (docs/specs/notification-permission.md).
        NotificationAskFlow.shared.moment(.event)
        return true
    }

    /// "Add space": a copy of the first space, saved. Returns false without a name.
    @discardableResult
    func addSpace(title: String, location: String, interests: [String] = [], otherPlaces: [String] = []) -> Bool {
        if guest.isLive {
            guard let live = guest.live, live.isSignedIn,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            Task {
                do {
                    try await live.createSpace(title, address: location, interests: interests, meetingPlaces: otherPlaces)
                    refreshSpaces()
                } catch { notify(CoreErrors.message(error)) }
            }
            return true
        }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let template = state.spaces.first ?? fixtures.spaces.first else { return false }
        var space = Gatherings.newSpace(from: template, id: UUID().uuidString.lowercased(), title: title, location: location,
                                         interests: interests)
        space.host = nil
        space.hostId = state.me.id
        let addresses = [location] + otherPlaces
        var seen = Set<String>()
        space.meetingPlaces = addresses.compactMap { address in
            let place = CommunityPlace(address: address)
            return !address.isEmpty && seen.insert(place.id).inserted ? place : nil
        }
        state.spaces.insert(space, at: 0)
        notify("Your community has been added to the demo.")
        return true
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
