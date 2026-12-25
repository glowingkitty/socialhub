// Where you met someone, for the person's page of the refined design: your own note wins over what the
// other person shared when you connected.
//
// Web counterpart: frontend/src/lib/met-place.ts
import Foundation
import SocialHubKit

extension AppModel {
    func metPlace(of person: Person) -> MeetingPlace? {
        let place = PrivateMessengers.record(for: person.id, in: state.contacts)?.meetingPlace ?? person.meetingPlace
        return place.flatMap { $0.name.isEmpty ? nil : $0 }
    }

    /// Kept in your private, end-to-end encrypted record for them (the one with your ways to reach them).
    /// Nothing is sent to the other person.
    func saveMetPlace(_ place: MeetingPlace, for person: Person) {
        let record = PrivateMessengers.record(for: person.id, in: state.contacts)
        var draft = PrivateMessengers.draft(record: record, personId: person.id, name: person.name)
        draft.meetingPlace = place
        saveContact(draft, id: record?.id)
    }

    /// The same for a saved contact.
    func saveMetPlace(_ place: MeetingPlace, contact: SavedContact) {
        var draft = ContactDraft(contact: contact)
        draft.meetingPlace = place
        saveContact(draft, id: contact.id)
    }

    /// The live app also holds the sample people: nobody met them anywhere.
    func metSuggestions(_ current: MeetingPlace?) -> [MeetingPlace] {
        let people = state.people.filter { $0.connected && (guest.live == nil || $0.id.hasPrefix(LiveMirror.personPrefix)) }
        return MetSuggestions.tiles(current: current, places: state.contacts.compactMap(\.meetingPlace) + people.compactMap(\.meetingPlace))
    }

    /// What the place picker hands back, as the place where you met.
    func metPlace(from choice: PlaceChoice) -> MeetingPlace? {
        switch choice {
        case .event(let mention, let place, _):
            if let event = catalogEvents.first(where: { $0.id == mention.id }) {
                return MetDefault.eventPlace(event, spaces: catalogSpaces, fixtures: fixtures)
            }
            var met = place ?? MeetingPlace(name: mention.name, source: "nearby")
            met.name = mention.name
            met.eventId = mention.id
            return met
        case .space(let mention, let place, _):
            if let space = catalogSpaces.first(where: { $0.id == mention.id }) { return MetDefault.spacePlace(space, fixtures: fixtures) }
            var met = place ?? MeetingPlace(name: mention.name, source: "nearby")
            met.name = mention.name
            met.spaceId = mention.id
            return met
        case .place(let place), .city(let place), .country(let place): return place
        }
    }

    /// The own picture of the event or space a place is.
    func metPictures(_ place: MeetingPlace) -> GatheringPictures? {
        let event = place.eventId.flatMap { id in catalogEvents.first { $0.id == id } }.map { gatheringPictures($0) }
        let space = place.spaceId.flatMap { id in catalogSpaces.first { $0.id == id } }.map { gatheringPictures($0) }
        return [event, space].compactMap { $0 }.first { $0.own }
    }
}
