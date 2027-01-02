// Home on Apple: what goes into the shared logic and what comes back as words. The choosing itself is
// tested in crates/socialhub-home.
import XCTest
@testable import SocialHubKit

final class HomeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_444_800) // 2026-12-28 08:00 UTC
    override func setUpWithError() throws {
        // Decoding the fixtures installs the exported interest catalogue.
        _ = try SocialHubKitTests.fixtures()
    }

    private let utc = TimeZone(identifier: "UTC")!

    private func person(_ id: String, city: String, home: String, connected: Bool = true) throws -> Person {
        let json: JSONValue = ["id": .string(id), "name": .string(id.capitalized + " Example"), "handle": .string(id), "location": .string(home),
                               "homeCity": .string(home), "currentCity": .string(city), "tagline": "", "about": "", "avatar": "", "cover": "",
                               "connected": .bool(connected), "following": false, "mutual": 0, "interests": ["crafts"]]
        return try json.decoded(as: Person.self)
    }

    private func input(_ people: [Person]) throws -> HomeInput {
        let cities = ["berlin": GeoPoint(latitude: 52.52, longitude: 13.405), "lisbon": GeoPoint(latitude: 38.72, longitude: -9.14)]
        var input = HomeInput(now: now, me: try person("me", city: "Berlin", home: "Berlin"), city: "Berlin", centre: cities["berlin"],
                              grouper: ListGrouper(knownCities: cities))
        input.timeZone = utc
        input.people = people
        return input
    }

    func testSwitch() {
        XCTAssertFalse(HomeSwitch.choose(arguments: [], stored: nil, refined: true))
        XCTAssertTrue(HomeSwitch.choose(arguments: [], stored: "on", refined: true))
        XCTAssertFalse(HomeSwitch.choose(arguments: ["-SHHome", "on"], stored: "on", refined: false))
        XCTAssertFalse(HomeSwitch.choose(arguments: ["-SHUITest"], stored: "on", refined: true))
        XCTAssertTrue(HomeSwitch.choose(arguments: ["-SHUITest", "-SHHome", "on"], stored: nil, refined: true))
    }

    func testPeopleAndPlaces() throws {
        var input = try input([person("amina", city: "Berlin", home: "Lisbon"), person("jonas", city: "Berlin", home: "Berlin"),
                               person("sofia", city: "Lisbon", home: "Lisbon"), person("sample", city: "Berlin", home: "Berlin")])
        input.samplePeople = ["sample"]
        input.blocked = ["jonas"]
        let first = HomeInput.note([:], people: input.people, now: now.addingTimeInterval(-3600))
        XCTAssertNil(first["amina"]?.since) // the first time says nothing
        var moved = first
        moved["amina"]?.city = "Lisbon"
        input.places = HomeInput.note(moved, people: input.people, now: now)
        let people = input.plan()["people"].array ?? []
        XCTAssertEqual(people.map { $0["id"].string }, ["amina", "jonas", "sofia"])
        XCTAssertEqual(people.map { $0["place"].string }, ["in_town", "local", "elsewhere"])
        XCTAssertEqual(people[0]["arrived_ms"].double, 1_798_444_800_000)
        XCTAssertEqual(people[0]["utc_offsets"].array, [0])
        XCTAssertEqual(people[1]["excluded"].bool, true)
        XCTAssertEqual(people[2]["utc_offsets"].array, [-120, -60, 0, 60])
    }

    func testPicks() {
        XCTAssertEqual(HomePicks.make([.music, .games]).map(\.category), ["games", "music"])
        let picks = HomePicks.make([.crafts, .games], topics: [.crafts: ["knitting", "sewing"]])
        XCTAssertEqual(HomePicks.count(picks), 3)
        XCTAssertEqual(picks.last?.interests, ["knitting", "sewing"])
        XCTAssertTrue(HomePicks.interests(of: .crafts).contains("knitting"))
        let prefs = PrivatePrefs(file: FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID()).plist"), migrateFrom: nil)
        HomePicks.save(picks, prefs)
        XCTAssertEqual(HomePicks.load(prefs), picks)
        HomePicks.save([], prefs)
        XCTAssertEqual(HomePicks.load(prefs), [])
    }

    func testPlanAndWords() throws {
        let plan = try JSONValue.parse("""
        {"greeting":{"kind":"met_yesterday","event":"e","count":2},"sections":[{"kind":"in_town","when":"today","cards":[{"key":"in_town:amina","id":"amina"}]},
        {"kind":"catch_up","cards":[{"key":"catch_up:jonas","id":"jonas","chat_button":"reply","chat_first":true}]}],
        "more":{"people":[],"events":[],"spaces":[],"posts":[]},"history":{"slot":"x"}}
        """).decoded(as: HomePlan.self)
        XCTAssertEqual(HomeTexts.greeting(plan.greeting, name: "Alex", city: "Berlin", event: "Crafting Night").title, "You met 2 people")
        XCTAssertEqual(HomeTexts.section(plan.sections[0], firstDay: false, start: nil, now: now).title, "In town since today")
        let amina = try person("amina", city: "Berlin", home: "Lisbon")
        XCTAssertEqual(HomeTexts.person(amina, kind: .inTown, card: plan.sections[0].cards[0], event: nil, chat: nil, city: "Berlin", now: now), "From Lisbon")
        XCTAssertEqual(HomeTexts.person(amina, kind: .catchUp, card: plan.sections[1].cards[0], event: nil, chat: nil, city: "Berlin", now: now), "Waiting for your reply")
        var later = plan
        later.history = [:]
        XCTAssertTrue(plan.looksLike(later)) // only the memory changed: the page stays
    }

    func testChatLineNeverShowsTheText() {
        let now = Date()
        let message = Message(id: "1", authorId: "jonas", text: "a secret", time: "", sentAt: Calendar.current.startOfDay(for: now).addingTimeInterval(-6 * 3600))
        let chat = Conversation(id: "jonas", personIds: ["jonas"], title: "Jonas", unread: 0, messages: [message])
        XCTAssertEqual(HomeTexts.chat(chat, me: "me", now: now), "Wrote yesterday")
    }
}
