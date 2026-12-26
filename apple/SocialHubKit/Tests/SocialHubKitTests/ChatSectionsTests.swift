import XCTest
@testable import SocialHubKit

final class ChatSectionsTests: XCTestCase {
    override func setUp() { L10n.pinDeviceLocale(Locale(identifier: "en_GB")) }
    override func tearDown() { L10n.pinDeviceLocale(nil) }

    private func chat(_ id: String, from author: String, daysAgo: Double, now: Date) -> Conversation {
        let message = Message(id: "m-" + id, authorId: author, text: "Hi", time: "10:00", sentAt: now.addingTimeInterval(-daysAgo * 86_400))
        return Conversation(id: id, personIds: [id], title: id, unread: 0, messages: [message])
    }

    func testPinnedThenYourTurnThenThisWeekThenEarlier() {
        let now = Date()
        var pinned = chat("pinned", from: "pinned", daysAgo: 1, now: now)
        pinned.pinned = true
        var group = chat("group", from: "lena", daysAgo: 1, now: now)
        group.personIds = ["lena", "sofia"]
        let rows = ChatList.rows([pinned, chat("waiting", from: "waiting", daysAgo: 1, now: now), chat("answered", from: "me", daysAgo: 1, now: now),
                                  group, chat("old", from: "old", daysAgo: 20, now: now)])
        let sections = ChatSections(rows, now: now)
        XCTAssertEqual(sections.pinned.map(\.id), ["pinned"])
        XCTAssertEqual(sections.yourTurn.map(\.id), ["waiting"])
        XCTAssertEqual(sections.recent.map(\.id), ["answered", "group"])
        XCTAssertEqual(sections.earlier.map(\.id), ["old"])

        let archive = ChatSections(rows, archived: true, now: now)
        XCTAssertTrue(archive.pinned.isEmpty && archive.yourTurn.isEmpty)
        XCTAssertEqual(archive.recent.count, 4)
    }

    func testDaysAndRowTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        // A Friday evening.
        let now = at(25, 20)
        XCTAssertEqual(ChatDays.day(at(23, 9), now: now, calendar: calendar), "Wednesday")
        XCTAssertEqual(ChatDays.day(at(4, 9), now: now, calendar: calendar), "4 December 2026")
        XCTAssertEqual(ChatDays.rowTime(at(25, 9), now: now, calendar: calendar), "09:00")
        XCTAssertEqual(ChatDays.rowTime(at(23, 9), now: now, calendar: calendar), "Wednesday")
        XCTAssertEqual(ChatDays.rowTime(at(4, 9), now: now, calendar: calendar), "04/12/2026")
        // Late last night is yesterday, however few hours ago.
        // Linux has no words for it.
        #if canImport(Darwin)
        XCTAssertEqual(ChatDays.rowTime(at(24, 23), now: at(25, 1), calendar: calendar), "Yesterday")
        #endif
    }

    func testADayStandsOnceAboveItsMessages() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        func entry(_ id: String, _ sent: Date?, time: String = "10:00") -> ChatEntry {
            .message(Message(id: id, authorId: "me", text: "Hi", time: time, sentAt: sent))
        }
        let now = at(25, 20)
        let entries = [entry("a", at(4, 9)), entry("b", at(4, 23)), entry("c", at(23, 0)), entry("d", at(23, 9))]
        XCTAssertEqual(ChatDays.headings(entries, now: now, calendar: calendar), ["a": "4 December 2026", "c": "Wednesday"])
        // Demo messages: words are a day, a clock time is not.
        let demo = [entry("a", nil, time: "Yesterday"), entry("b", nil, time: "Yesterday"), entry("c", nil, time: "10:24")]
        XCTAssertEqual(ChatDays.headings(demo, now: now, calendar: calendar), ["a": "Yesterday"])
    }

    func testABubbleShowsOnlyTheClock() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let sent = Date(timeIntervalSince1970: 1_750_000_000) // 15 June 2025, 17:06 in Berlin
        XCTAssertEqual(ChatDays.clock(Message(id: "a", authorId: "me", text: "Hi", time: "", sentAt: sent), timeZone: berlin), "17:06")
        XCTAssertEqual(ChatDays.clock(Message(id: "a", authorId: "me", text: "Hi", time: "10:24")), "10:24")
        XCTAssertEqual(ChatDays.clock(Message(id: "a", authorId: "me", text: "Hi", time: "Yesterday")), "")
    }

    func testAProjectOnTopIsNotNamedAgainAtTheEnds() {
        let project = ChatMention(kind: .project, id: "p", name: "Bike")
        let space = ChatMention(kind: .space, id: "s", name: "Garden")
        func shown(_ text: String) -> (String, Int) {
            let cut = ChatMentions.withoutProjectsAtEnds(ChatMentions.parts(text, [project, space]))
            return (cut.runs.map(\.text).joined(), cut.skipped)
        }
        XCTAssertEqual(shown("@Bike looks good").0, "looks good")
        XCTAssertEqual(shown("@Bike looks good").1, 6)
        XCTAssertEqual(shown("Look at @Bike").0, "Look at ")
        XCTAssertEqual(shown("Is @Bike done?").0, "Is @Bike done?")
        XCTAssertEqual(shown("@Garden with @Bike today").0, "@Garden with @Bike today")
        XCTAssertEqual(shown("@Bike").0, "")
    }
}
