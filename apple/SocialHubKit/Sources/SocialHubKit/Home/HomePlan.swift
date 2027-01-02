// What Home's shared logic answers (crates/socialhub-home, docs/specs/home.md): ids and reasons, never
// sentences. The history goes back in unchanged the next time.
//
// Web counterpart: frontend/src/lib/home/core.ts
import Foundation

public struct HomePlan: Codable, Equatable, Sendable {
    public struct Greeting: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case goodMorning = "good_morning", goodToSeeYou = "good_to_see_you", partOfDay = "part_of_day", day
            case atEvent = "at_event", metYesterday = "met_yesterday"
        }
        public var kind: Kind
        /// 0 is Monday.
        public var weekday: Int?
        public var slot: String?
        public var event: String?
        public var count: Int?
    }

    public enum Kind: String, Codable, Sendable {
        case going, onNow = "on_now", alsoGoing = "also_going", hereNow = "here_now", myCode = "my_code"
        case afterThis = "after_this", chats, inTown = "in_town", catchUp = "catch_up", week, tomorrow, friends
        case closeFriends = "close_friends", sayMore = "say_more", stayInTouch = "stay_in_touch", seeAgain = "see_again"
        case bringPeople = "bring_people"
    }
    public enum When: String, Codable, Sendable { case today, tonight, tomorrow, yesterday, later }
    public enum ChatButton: String, Codable, Sendable { case askFirst = "ask_first", sayHi = "say_hi", reply }

    public struct Card: Codable, Equatable, Identifiable, Sendable {
        /// What "Not now" and "Don't suggest again" act on.
        public var key: String
        public var id: String
        public var people: [String]?
        public var event: String?
        public var chatButton: ChatButton?
        /// The chat button is the highlighted one: it is early, late or unknown where they are.
        public var chatFirst: Bool?
        public var birthday: Bool?

        enum CodingKeys: String, CodingKey {
            case key, id, people, event, birthday
            case chatButton = "chat_button", chatFirst = "chat_first"
        }
    }

    public struct Section: Codable, Equatable, Identifiable, Sendable {
        public var kind: Kind
        public var when: When?
        public var cards: [Card]
        public var id: String { kind.rawValue }
    }

    public struct More: Codable, Equatable, Sendable {
        public var people: [String]
        public var events: [String]
        public var spaces: [String]
        public var posts: [String]
        public init(people: [String] = [], events: [String] = [], spaces: [String] = [], posts: [String] = []) {
            self.people = people; self.events = events; self.spaces = spaces; self.posts = posts
        }
    }

    public var greeting: Greeting
    public var sections: [Section]
    public var more: More
    public var history: JSONValue

    /// The same things in the same order: the page stays as it is.
    public func looksLike(_ other: HomePlan?) -> Bool {
        greeting == other?.greeting && sections == other?.sections && more == other?.more
    }
}

/// The first visit without an account.
public struct HomeVisitorPlan: Codable, Equatable, Sendable {
    public var interests: [String]
    public var week: [String]
    public var nextWeek: [String]
    public var people: [String]
    public var spaces: [String]
    /// Per picture, its finer topics near the chosen city, most first.
    public var topics: [String: [String]]

    enum CodingKeys: String, CodingKey {
        case interests, week, people, spaces, topics
        case nextWeek = "next_week"
    }

    public func near(_ tile: PictureType) -> [String] { topics[tile.rawValue] ?? [] }
}

extension JSONValue {
    /// Reads an answer of the core as `type`.
    public func decoded<T: Decodable>(as type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(self))
    }
}
