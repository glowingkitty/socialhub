// Disappearing messages (docs/specs/disappearing-messages.md): options, wording, demo stamping
// and expiry. Web counterparts: frontend/src/lib/disappearing.ts,
// frontend/tests/flows/disappearing.spec.ts
import XCTest
@testable import SocialHubKit

final class DisappearingTests: XCTestCase {
    func testOptionsAndLabelsMatchTheWeb() {
        XCTAssertEqual(DisappearingTimer.options.map(\.seconds), [0, 30, 300, 3600, 28800, 86400, 604800, 2419200])
        XCTAssertEqual(DisappearingTimer.options.map(\.label),
                       ["Off", "30 seconds", "5 minutes", "1 hour", "8 hours", "1 day", "1 week", "4 weeks"])
        XCTAssertEqual(DisappearingTimer.label(nil), "Off")
        XCTAssertEqual(DisappearingTimer.label(3600), "1 hour")
        XCTAssertEqual(DisappearingTimer.label(42), "42 seconds")
        XCTAssertTrue(DisappearingTimer.isOption(604800))
        XCTAssertFalse(DisappearingTimer.isOption(60))
    }

    func testTopLineSystemTextAndNote() {
        XCTAssertEqual(DisappearingTimer.topLine(nil), "Disappearing messages are off.")
        XCTAssertEqual(DisappearingTimer.topLine(3600), "Messages disappear 1 hour after they’re sent.")
        XCTAssertEqual(DisappearingTimer.systemText(who: "You", seconds: 3600), "You set disappearing messages to 1 hour")
        XCTAssertEqual(DisappearingTimer.systemText(who: "Marco", seconds: 0), "Marco turned off disappearing messages")
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .timer, seconds: 30), authorId: "me") { _ in "?" },
                       "You set disappearing messages to 30 seconds")
        XCTAssertEqual(DisappearingTimer.adminsOnly, "Only admins can change this.")
        XCTAssertEqual(DisappearingTimer.note,
                       "New messages in this chat disappear for everyone this long after they’re sent. Messages sent before a change keep their timer.")
    }

    func testDisappearsIn() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now.addingTimeInterval(29.2), now: now), "Disappears in 30 s")
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now, now: now), "Disappears in 1 s")
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now.addingTimeInterval(3540), now: now), "Disappears in 59 min")
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now.addingTimeInterval(8 * 3600), now: now), "Disappears in 8 h")
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now.addingTimeInterval(86400), now: now), "Disappears in 1 day")
        XCTAssertEqual(DisappearingTimer.disappearsIn(expiresAt: now.addingTimeInterval(6 * 86400 + 5), now: now), "Disappears in 7 days")
    }

    func testWhoMayChange() {
        var direct = Conversation(id: "c", personIds: ["lena"], title: "Lena", unread: 0, messages: [])
        XCTAssertTrue(DisappearingTimer.canChange(direct))
        direct.disappearingCanChange = false
        XCTAssertFalse(DisappearingTimer.canChange(direct))
        var group = Conversation(id: "g", personIds: ["lena"], title: "G", unread: 0, messages: [])
        group.group = GroupMeta(name: "G", admins: ["lena"], creatorId: "lena")
        XCTAssertFalse(DisappearingTimer.canChange(group))
        group.group?.admins.append("me")
        XCTAssertTrue(DisappearingTimer.canChange(group))
    }

    private func state(_ messages: [Message]) throws -> DemoState {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = [Conversation(id: "c", personIds: ["lena"], title: "Lena", unread: 0, messages: messages)]
        return state
    }

    func testDemoChangeStampsNewMessagesAndPrunesExpired() throws {
        let start = Date(timeIntervalSince1970: 2_000_000)
        let before = Message(id: "old", authorId: "me", text: "Before the timer", time: "", sentAt: start)
        var demo = try state([before])
        try demo.setDemoDisappearing("c", seconds: 30, at: start.addingTimeInterval(1))
        XCTAssertEqual(demo.conversations[0].disappearing, 30)
        let line = try XCTUnwrap(demo.conversations[0].messages.last)
        XCTAssertEqual(line.system, GroupEvent(type: .timer, seconds: 30))
        // The same value again adds nothing; an unknown one is refused.
        try demo.setDemoDisappearing("c", seconds: 30)
        XCTAssertEqual(demo.conversations[0].messages.count, 2)
        XCTAssertThrowsError(try demo.setDemoDisappearing("c", seconds: 60))

        demo.conversations[0].messages.append(Message(id: "new", authorId: "me", text: "Gone soon", time: "", sentAt: start.addingTimeInterval(2)))
        XCTAssertTrue(demo.tickDisappearing(stamp: true, now: start.addingTimeInterval(3)))
        let stamped = demo.conversations[0].messages
        XCTAssertNil(stamped[0].expiresAt, "sent before the change: keeps no timer")
        XCTAssertNil(stamped[1].expiresAt, "system lines are not timed")
        XCTAssertEqual(stamped[2].expiresAt, start.addingTimeInterval(32))
        XCTAssertFalse(demo.tickDisappearing(stamp: true, now: start.addingTimeInterval(10)))

        XCTAssertTrue(demo.tickDisappearing(stamp: true, now: start.addingTimeInterval(33)))
        XCTAssertEqual(demo.conversations[0].messages.map(\.id), ["old", line.id])
        XCTAssertNil(DisappearingTimer.nextExpiry(demo.conversations))

        try demo.setDemoDisappearing("c", seconds: 0)
        XCTAssertNil(demo.conversations[0].disappearing)
        XCTAssertEqual(GroupChats.preview(demo.conversations[0].messages.last!) { _ in "?" }, "You turned off disappearing messages")
    }

    func testGroupMembersWhoAreNotAdminsCannotChangeIt() throws {
        var demo = try state([])
        demo.conversations[0].group = GroupMeta(name: "G", admins: ["lena"], creatorId: "lena")
        XCTAssertThrowsError(try demo.setDemoDisappearing("c", seconds: 3600))
    }

    func testLiveHistoryFields() {
        XCTAssertEqual(DisappearingTimer.parseExpiry("2026-12-06T17:00:00Z"), Date(timeIntervalSince1970: 1_796_576_400))
        XCTAssertNotNil(DisappearingTimer.parseExpiry("2026-12-06T17:00:00.250Z"))
        XCTAssertNil(DisappearingTimer.parseExpiry(nil))
        let live = LiveMessage(id: "m", authorId: "me", sender: "me", text: "Hi", createdAt: "2026-12-06T16:00:00Z",
                               expiresAt: "2026-12-06T17:00:00Z")
        XCTAssertEqual(live.asMessage().expiresAt, Date(timeIntervalSince1970: 1_796_576_400))
    }
}
