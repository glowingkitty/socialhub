// Events and Spaces actions: going/saved toggles with their toasts, adding a new event or
// space, lookups and map positions.
//
// Web counterparts: frontend/src/lib/demo.ts (toggleGoing, toggleSpace),
// frontend/src/lib/components/AppShell.tsx (saveNew), frontend/src/lib/gathering-geo.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    func event(_ id: String) -> EventItem? { state.events.first { $0.id == id } }
    func space(_ id: String) -> SpaceItem? { state.spaces.first { $0.id == id } }

    func profileEvents(of person: Person, own: Bool, origin: GeoPoint? = nil) -> [EventItem] {
        let items = state.events
        guard guest.isLive && !DemoFiller.isDemoFiller(person) else {
            return ProfileInfo.events(of: person, in: items, own: own)
        }
        let real = items.filter { $0.live == true && $0.dummy != true }
        guard own else { return real.filter { $0.hostId == person.id || $0.attendees.contains(person.id) } }
        let center = origin ?? hereCenter
        func distance(_ event: EventItem) -> Double {
            guard let center, let lat = event.latitude, let lon = event.longitude else { return .infinity }
            return Geo.distanceKm(center, GeoPoint(latitude: lat, longitude: lon))
        }
        return real.filter { $0.own == true || $0.going || $0.rsvp?.mine == .going || distance($0) < 80 }
            .sorted { distance($0) < distance($1) }
    }

    func point(of event: EventItem) -> GeoPoint { Gatherings.eventPoint(event, fixtures: fixtures) }
    func point(of space: SpaceItem) -> GeoPoint { Gatherings.point(space, fixtures: fixtures) }

    /// The current city's centre (first map view fits the places around it).
    var hereCenter: GeoPoint? { grouper.knownCity(here) }

    func mapPlaces(_ events: [EventItem]) -> [MapPlace] {
        events.map { MapPlace(id: $0.id, title: $0.title, point: point(of: $0)) }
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
        return true
    }

    /// "Add space": a copy of the first space, saved. Returns false without a name.
    @discardableResult
    func addSpace(title: String, location: String, interests: [String] = []) -> Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let template = state.spaces.first ?? fixtures.spaces.first else { return false }
        var space = Gatherings.newSpace(from: template, id: UUID().uuidString.lowercased(), title: title, location: location,
                                         interests: interests)
        space.host = nil
        space.hostId = state.me.id
        state.spaces.insert(space, at: 0)
        notify("Your space has been added to the demo.")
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
