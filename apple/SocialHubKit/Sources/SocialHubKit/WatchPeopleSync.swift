// The iPhone's People list on the paired watch (Marco, 12 Dec 2026: the watch first showed sample
// people, then real ones without pictures). The phone sends its real people (live accounts only,
// never sample or dummy profiles) with small, already decrypted thumbnails and its People filter
// over WatchConnectivity (paired devices only; the server never sees any of it). The watch keeps
// the latest snapshot sealed on the device and shows it before its own core has synced; its own
// core's data wins as soon as it is there, and a snapshot picture fills only a missing one.
import Foundation

public struct WatchPeopleSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    /// Longest edge of a thumbnail, in pixels (the watch draws avatars at most ~60 pt).
    public static let thumbSize = 120
    /// At most this many people go to the watch (thumbnails are a few KB each).
    public static let maxPeople = 300

    public struct Entry: Codable, Equatable, Sendable {
        public var person: Person
        public var thumb: Data?
        public init(person: Person, thumb: Data?) {
            self.person = person
            self.thumb = thumb
        }
    }

    public var version: Int
    /// The account the people belong to; the watch ignores a snapshot of another account.
    public var account: String
    /// In the iPhone People order.
    public var people: [Entry]
    /// The iPhone People filter (relation, interests, sort, filters).
    public var filters: PeopleFilterPreferences?
    public var sentAt: Date

    public init(account: String, people: [Entry], filters: PeopleFilterPreferences?, sentAt: Date = Date()) {
        version = Self.currentVersion
        self.account = account
        self.people = people
        self.filters = filters
        self.sentAt = sentAt
    }

    /// The phone side: only real accounts (`LiveMirror.personPrefix`), never sample, dummy or
    /// public-directory profiles; device-local picture paths are dropped (the thumbnail travels).
    public static func make(account: String, people: [Person], filters: PeopleFilterPreferences?,
                            thumb: (Person) -> Data?) -> WatchPeopleSnapshot {
        let real = people.filter { isReal($0) }.prefix(maxPeople)
        let entries = real.map { person -> Entry in
            var copy = person
            let picture = thumb(person)
            copy.avatar = ""
            copy.cover = ""
            return Entry(person: copy, thumb: picture)
        }
        return WatchPeopleSnapshot(account: account, people: Array(entries), filters: filters)
    }

    public static func isReal(_ person: Person) -> Bool {
        person.id.hasPrefix(LiveMirror.personPrefix) && person.dummy != true && person.publicDirectory != true
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public static func decoded(_ data: Data) -> WatchPeopleSnapshot? {
        guard let value = try? JSONDecoder().decode(WatchPeopleSnapshot.self, from: data),
              value.version == currentVersion else { return nil }
        return value
    }

    /// The watch side. `people` is what the watch's own core has (may be empty before it synced);
    /// `pictures` maps a person id to the path its snapshot thumbnail is stored under; `hasPicture`
    /// says whether a path can be drawn on this watch.
    /// - Before the core has people: the snapshot's people, in the phone's order.
    /// - After: the core's people; one without a drawable picture gets the snapshot thumbnail.
    public func merged(into people: [Person], pictures: [String: String],
                       hasPicture: (String) -> Bool) -> [Person] {
        let live = people.filter { $0.id.hasPrefix(LiveMirror.personPrefix) }
        let others = people.filter { !$0.id.hasPrefix(LiveMirror.personPrefix) }
        if live.isEmpty {
            let fromPhone = self.people.map { entry -> Person in
                var person = entry.person
                person.avatar = pictures[person.id] ?? ""
                return person
            }
            return others + fromPhone
        }
        return others + live.map { person in
            guard !hasPicture(person.avatar), let path = pictures[person.id] else { return person }
            var copy = person
            copy.avatar = path
            return copy
        }
    }
}
