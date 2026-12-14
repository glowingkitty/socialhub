// Rough last seen (docs/specs/last-seen.md; LastSeen.swift): labels and who shows them, the demo
// switch, and the live session reading the core's `last_seen` answer (web last-seen.ts, real.ts).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class LastSeenTests: XCTestCase {
    private func person(_ id: String = "acct:p2", lastSeen: LastSeen? = .today, connected: Bool = true,
                        meetingKind: PeopleMeeting? = nil, dummy: Bool? = nil) -> Person {
        var person = Person.live(id: id, name: "Mika", handle: "mika_42", connected: connected)
        person.lastSeen = lastSeen
        person.meetingKind = meetingKind
        person.dummy = dummy
        return person
    }

    func testLabelsAreRoughAndOnlyForPeopleMetInPerson() {
        XCTAssertEqual(LastSeenLogic.label(person(lastSeen: .today), enabled: true), "Active today")
        XCTAssertEqual(LastSeenLogic.label(person(lastSeen: .week), enabled: true), "Active this week")
        XCTAssertEqual(LastSeenLogic.label(person(lastSeen: .older), enabled: true), "Active over a week ago")
        XCTAssertNil(LastSeenLogic.label(person(lastSeen: nil), enabled: true), "nothing known")
        XCTAssertNil(LastSeenLogic.label(person(), enabled: false), "the switch is mutual")
        XCTAssertNil(LastSeenLogic.label(person(connected: false), enabled: true), "not met")
        XCTAssertNil(LastSeenLogic.label(person(meetingKind: .online), enabled: true), "met online")
        XCTAssertNil(LastSeenLogic.label(person(dummy: true), enabled: true), "demo filler")
        XCTAssertNil(LastSeenLogic.label(person("me"), enabled: true), "never on your own profile")
        XCTAssertNil(LastSeenLogic.label(nil, enabled: true))
    }

    func testOnlyOneToOneChatsShowIt() {
        let partner = person()
        let chat = Conversation(id: "c1", personIds: ["acct:p2"], title: "Mika", unread: 0, messages: [])
        XCTAssertEqual(LastSeenLogic.chatLabel(chat, partner: partner, enabled: true), "Active today")
        XCTAssertNil(LastSeenLogic.chatLabel(chat, partner: partner, enabled: false))

        var group = chat
        group.group = GroupMeta(name: "Supper club", admins: [], creatorId: "me")
        XCTAssertNil(LastSeenLogic.chatLabel(group, partner: partner, enabled: true), "groups")
        let several = Conversation(id: "c2", personIds: ["acct:p2", "acct:p3"], title: "Mika, Noa", unread: 0, messages: [])
        XCTAssertNil(LastSeenLogic.chatLabel(several, partner: partner, enabled: true), "more than one person")
        let request = Conversation(id: RequestChats.prefix + "acct:p2", personIds: ["acct:p2"], title: "Mika", unread: 0, messages: [])
        XCTAssertNil(LastSeenLogic.chatLabel(request, partner: partner, enabled: true), "message requests")
    }

    func testTheDemoFixturesMatchTheWeb() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let seen = Dictionary(uniqueKeysWithValues: fixtures.people.map { ($0.id, $0.lastSeen) })
        XCTAssertEqual(seen["marco"], .today)
        XCTAssertEqual(seen["lena"], .week)
        XCTAssertEqual(seen["christopher"], .today)
        XCTAssertEqual(seen["noah"], .older)
        XCTAssertNil(fixtures.me.lastSeen)
        let christopher = try XCTUnwrap(fixtures.people.first { $0.id == "christopher" })
        let chat = try XCTUnwrap(fixtures.conversations.first { $0.id == "christopher" })
        XCTAssertEqual(LastSeenLogic.chatLabel(chat, partner: christopher, enabled: true), "Active today")
        let makers = try XCTUnwrap(fixtures.conversations.first { $0.id == "makers" })
        XCTAssertNil(LastSeenLogic.chatLabel(makers, partner: christopher, enabled: true))
    }

    func testTheDemoSwitchIsOnByDefaultAndKeptOnThisDevice() {
        let defaults = UserDefaults(suiteName: "LastSeenTests-\(UUID().uuidString)")!
        XCTAssertTrue(LastSeenLogic.demoEnabled(defaults: defaults))
        LastSeenLogic.setDemoEnabled(false, defaults: defaults)
        XCTAssertFalse(LastSeenLogic.demoEnabled(defaults: defaults))
        XCTAssertEqual(defaults.string(forKey: LastSeenLogic.storageKey), "off")
        LastSeenLogic.setDemoEnabled(true, defaults: defaults)
        XCTAssertTrue(LastSeenLogic.demoEnabled(defaults: defaults))
        XCTAssertNil(defaults.string(forKey: LastSeenLogic.storageKey))
    }

    func testDecodingTheCoreAnswer() {
        let wire: JSONValue = ["enabled": true, "people": ["p2": "today", "p3": "week", "p4": "older", "p5": "yesterday"]]
        let (enabled, people) = LastSeenLogic.decode(wire)
        XCTAssertTrue(enabled)
        XCTAssertEqual(people, ["acct:p2": .today, "acct:p3": .week, "acct:p4": .older])
        XCTAssertEqual(LastSeenLogic.decode(["enabled": false, "people": [:]]).people, [:])
        XCTAssertEqual(LastSeenLogic.offsetMinutes(TimeZone(secondsFromGMT: 3600)!), 60)
        XCTAssertEqual(LastSeenLogic.offsetMinutes(TimeZone(secondsFromGMT: -5 * 3600 - 1800)!), -330)
    }

    func testTheSessionReadsLastSeenAfterAOneToOneChatAndTheSwitchHidesIt() async throws {
        let bridge = FakeBridge()
        let defaults = UserDefaults(suiteName: "LastSeenTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in }, clock: { now })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.connections = [["peer": ["id": "p2", "username": "mika_42"], "close": false]]
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Hi", "sequence": 1, "created_at": "2026-12-14T09:00:00Z"]]
        bridge.lastSeenPeople = ["p2": "today"]
        try await session.refreshConnections()
        try await session.refreshChats()

        // Reading the one-to-one chat opens their receipt record and reads their last seen.
        try await session.readChat("c1")
        XCTAssertEqual(session.person("acct:p2")?.lastSeen, .today)
        XCTAssertTrue(session.lastSeenEnabled)
        let offset = bridge.args(of: "last_seen")?["offset"].int
        XCTAssertEqual(offset, LastSeenLogic.offsetMinutes(at: now))

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        let mirrored = state.people.first { $0.id == "acct:p2" }
        XCTAssertEqual(mirrored?.lastSeen, .today)
        let chat = try XCTUnwrap(state.conversations.first { $0.id == "c1" })
        XCTAssertEqual(LastSeenLogic.chatLabel(chat, partner: mirrored, enabled: session.lastSeenEnabled), "Active today")

        // The switch: off hides everybody's (mutual) and is read back as the setting.
        try await session.setLastSeen(false)
        XCTAssertFalse(session.lastSeenEnabled)
        XCTAssertNil(session.person("acct:p2")?.lastSeen)
        let off = try await session.lastSeenSetting()
        XCTAssertFalse(off)
        try await session.setLastSeen(true)
        XCTAssertEqual(session.person("acct:p2")?.lastSeen, .today)

        // Use is reported at most every 5 minutes.
        await session.lastSeenActivity()
        await session.lastSeenActivity()
        XCTAssertEqual(bridge.lastSeenActivityCalls, 1)
        now += 4 * 60
        await session.lastSeenActivity()
        XCTAssertEqual(bridge.lastSeenActivityCalls, 1)
        now += 61
        await session.lastSeenActivity()
        XCTAssertEqual(bridge.lastSeenActivityCalls, 2)
    }
}
