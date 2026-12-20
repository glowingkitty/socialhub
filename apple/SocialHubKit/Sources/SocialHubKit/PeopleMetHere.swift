// "People met here" on a space page (web counterpart: SpacesPage.tsx, People met here tab).
// Everyone the owner met at this space, read from the encrypted contacts and meeting records
// on this device. The filter runs here; nothing about it is sent to a server.
import Foundation

public enum PeopleMetHere {
    public struct Entry: Equatable, Identifiable, Sendable {
        /// The profile id to open: a person id, or `contact:<id>` for a saved contact.
        public var id: String
        public var name: String
        /// The stored meeting date (`yyyy`, `yyyy-MM`, `yyyy-MM-dd` or ISO), when known.
        public var date: String?
        /// The date as shown ("May 2026", "Mar 3, 2026"); empty when unknown.
        public var when: String
        /// The photo path of a person; nil for saved contacts.
        public var avatar: String?
    }

    /// `eventSpaces` maps an event id to the space it happens at, so a meeting recorded at an
    /// event there counts too.
    public static func entries(space: String, eventSpaces: [String: String] = [:],
                               people: [Person], contacts: [SavedContact]) -> [Entry] {
        func here(_ place: MeetingPlace?) -> Bool {
            guard let place else { return false }
            if place.spaceId == space { return true }
            if let event = place.eventId, eventSpaces[event] == space { return true }
            return false
        }
        var found: [Entry] = []
        for person in people where person.connected && person.dummy != true && person.id != "me" && here(person.meetingPlace) {
            let date = person.meetingPlace?.date
            found.append(Entry(id: person.id, name: person.name, date: date, when: MeetingDate.detail(date) ?? "", avatar: person.avatar))
        }
        for contact in contacts where contact.notMet != true && here(contact.meetingPlace) {
            let date = contact.meetingPlace?.date
            found.append(Entry(id: ContactBook.cardPrefix + contact.id, name: ContactBook.displayName(contact), date: date,
                               when: MeetingDate.detail(date) ?? "", avatar: nil))
        }
        // Newest first, undated last, then by name.
        return found.sorted { a, b in
            let da = MeetingDate.parse(a.date), db = MeetingDate.parse(b.date)
            switch (da, db) {
            case let (x?, y?) where x != y: return x > y
            case (.some, .none): return true
            case (.none, .some): return false
            default: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }
}
