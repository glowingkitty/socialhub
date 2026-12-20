// Mirrors frontend/tests/unit/chat-actions.spec.ts.
import XCTest
@testable import SocialHubKit

final class ChatActionsTests: XCTestCase {
    // The labels follow the device region (en-GB day-month order, like the web fixtures): pin it.
    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "ChatActionsTests-\(UUID().uuidString)")!)
        L10n.pinDeviceLocale(Locale(identifier: "en_GB"))
    }
    override func tearDown() { L10n.pinDeviceLocale(nil) }

    private func chat(_ id: String, unread: Int = 0, pinned: Bool? = nil, archived: Bool? = nil,
                      mutedUntil: String? = nil, reminder: String? = nil) -> Conversation {
        Conversation(id: id, personIds: ["lena"], title: id, unread: unread, messages: [],
                     pinned: pinned, archived: archived, mutedUntil: mutedUntil, reminder: reminder)
    }

    private let calendar = Calendar.current
    private func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testRevealOrderAndFullSwipeActionPerSide() {
        XCTAssertEqual(ChatSwipe.actions(.start), [.unread, .pin, .remind])
        XCTAssertEqual(ChatSwipe.actions(.end), [.archive, .delete, .mute])
        let width = ChatSwipe.actionWidth
        XCTAssertEqual([10, width, width * 1.5, width * 2.5, 400].map(ChatSwipe.revealedCount), [0, 1, 2, 3, 3])
        XCTAssertEqual(ChatSwipe.revealedCount(0), 0)
    }

    func testReleaseClosedOpenOrFull() {
        let width = 360.0
        XCTAssertEqual(ChatSwipe.releaseTarget(20, rowWidth: width), .closed)
        XCTAssertEqual(ChatSwipe.releaseTarget(-60, rowWidth: width), .open)
        XCTAssertEqual(ChatSwipe.releaseTarget(ChatSwipe.openWidth, rowWidth: width), .open)
        XCTAssertEqual(ChatSwipe.releaseTarget(ChatSwipe.lockInPoint(width), rowWidth: width), .full)
        XCTAssertEqual(ChatSwipe.releaseTarget(-ChatSwipe.lockInPoint(width) - 1, rowWidth: width), .full)
        XCTAssertEqual(ChatSwipe.lockInPoint(1000), 600)
    }

    func testReleaseWithVelocity() {
        let width = 402.0
        // A short flick opens; a flick back closes; only a locked-in row runs the action.
        XCTAssertEqual(ChatSwipe.releaseTarget(20, velocity: 900, rowWidth: width), .open)
        XCTAssertEqual(ChatSwipe.releaseTarget(120, velocity: -1500, rowWidth: width), .closed)
        XCTAssertEqual(ChatSwipe.releaseTarget(200, velocity: 4000, rowWidth: width), .open)
        XCTAssertEqual(ChatSwipe.releaseTarget(-300, velocity: 0, rowWidth: width), .full)
        XCTAssertEqual(ChatSwipe.releaseTarget(-300, velocity: 1200, rowWidth: width), .open)
        XCTAssertEqual(ChatSwipe.releaseTarget(30, velocity: 0, rowWidth: width), .closed)
    }

    func testRubberBand() {
        XCTAssertEqual(ChatSwipe.rubberBand(100, limit: 300), 100)
        XCTAssertEqual(ChatSwipe.rubberBand(-300, limit: 300), -300)
        XCTAssertEqual(ChatSwipe.rubberBand(400, limit: 300), 335, accuracy: 0.001)
        XCTAssertEqual(ChatSwipe.rubberBand(-400, limit: 300), -335, accuracy: 0.001)
    }

    func testSlotProgress() {
        XCTAssertEqual(ChatSwipe.slotProgress(38, slot: 0), 0.5, accuracy: 0.001)
        XCTAssertEqual(ChatSwipe.slotProgress(-114, slot: 1), 0.5, accuracy: 0.001)
        XCTAssertEqual(ChatSwipe.slotProgress(50, slot: 2), 0)
        XCTAssertEqual(ChatSwipe.slotProgress(500, slot: 2), 1)
    }

    /// docs/specs/chat-list.md "Order" (web chat-actions.spec.ts, same cases): pinned first, then
    /// the newest message sent or received, by the server's time (also a message not loaded yet);
    /// a chat just started here stays on top; older than a week goes under "Earlier".
    func testListOrderIsNewestActivityFirstPinnedOnTop() {
        let now = SharedFormatters.parseISO("2026-12-12T12:00:00Z")!
        func at(_ id: String, _ iso: String, author: String = "me", pinned: Bool? = nil, server: String? = nil) -> Conversation {
            var c = chat(id, pinned: pinned)
            c.messages = [Message(id: "\(id)-m", authorId: author, text: "x", time: "10:00", sentAt: SharedFormatters.parseISO(iso))]
            c.lastActivityAt = server
            return c
        }
        let list = [
            at("sent-monday", "2026-12-07T09:00:00Z"),
            at("received-today", "2026-12-12T08:00:00Z", author: "lena"),
            at("pinned-old", "2026-11-01T09:00:00Z", pinned: true),
            // Late evening in UTC: still compared as one instant, never by the local day label.
            at("sent-yesterday", "2026-12-11T23:30:00Z"),
            // The server knows a newer message than the one loaded here.
            at("server-newer", "2026-11-20T09:00:00Z", server: "2026-12-12T09:30:00Z"),
            chat("just-started"),
            at("old", "2026-11-02T09:00:00Z"),
        ]
        XCTAssertEqual(ChatActions.listOrder(list).map(\.id),
                       ["pinned-old", "just-started", "server-newer", "received-today", "sent-yesterday", "sent-monday", "old"])
        XCTAssertEqual(list.filter { ChatList.isEarlier($0, now: now) }.map(\.id), ["old"])
    }

    func testPinnedFirstArchivedOnlyInArchiveUnreadToggles() {
        let list = [chat("a"), chat("b", pinned: true), chat("c", archived: true), chat("d")]
        XCTAssertEqual(ChatActions.listOrder(list).map(\.id), ["b", "a", "d"])
        XCTAssertEqual(ChatActions.listOrder(list, archived: true).map(\.id), ["c"])
        var one = chat("x", unread: 3)
        ChatActions.toggleUnread(&one)
        XCTAssertEqual(one.unread, 0)
        ChatActions.toggleUnread(&one)
        XCTAssertEqual(one.unread, 1)
    }

    func testMuteDurationsAndReminderTimes() throws {
        let now = local(2026, 11, 23, 15) // Monday 15:00
        XCTAssertEqual(ChatActions.muteUntil(.always, now: now), "always")
        let eight = try XCTUnwrap(ChatActions.date(ChatActions.muteUntil(.eightHours, now: now)))
        XCTAssertEqual(eight.timeIntervalSince(now), 8 * 3600, accuracy: 0.001)
        XCTAssertTrue(ChatActions.isMuted(chat("m", mutedUntil: ChatActions.muteUntil(.oneHour, now: now)), now: now))
        XCTAssertFalse(ChatActions.isMuted(chat("m", mutedUntil: ChatActions.muteUntil(.oneHour, now: now)),
                                           now: now.addingTimeInterval(2 * 3600)))
        XCTAssertFalse(ChatActions.isMuted(chat("m"), now: now))
        XCTAssertEqual(ChatActions.remindAt(.oneHour, now: now).timeIntervalSince(now), 3600, accuracy: 0.001)
        XCTAssertEqual(ChatActions.remindAt(.evening, now: now), local(2026, 11, 23, 18))
        XCTAssertEqual(ChatActions.remindAt(.evening, now: local(2026, 11, 23, 19)), local(2026, 11, 24, 18))
        XCTAssertEqual(ChatActions.remindAt(.morning, now: now), local(2026, 11, 24, 9))
        XCTAssertEqual(ChatActions.remindAt(.week, now: now), local(2026, 11, 30, 9))
        let due = [chat("due", reminder: ChatActions.iso(now.addingTimeInterval(-1))),
                   chat("later", reminder: ChatActions.iso(now.addingTimeInterval(60)))]
        XCTAssertEqual(ChatActions.dueReminders(due, now: now).map(\.id), ["due"])
    }

    func testReminderLabelsAndIsoLikeTheWeb() {
        let now = local(2026, 11, 23, 15)
        XCTAssertEqual(ChatActions.reminderLabel(ChatActions.iso(local(2026, 11, 23, 16)), now: now), "Today 16:00")
        XCTAssertEqual(ChatActions.reminderLabel(ChatActions.iso(local(2026, 11, 24, 9)), now: now), "Tomorrow 09:00")
        XCTAssertEqual(ChatActions.reminderLabel(ChatActions.iso(local(2026, 11, 30, 9)), now: now), "Mon 30 Nov 09:00")
        XCTAssertNotNil(ChatActions.date("2026-11-23T15:00:00.000Z"))
        XCTAssertNotNil(ChatActions.date("2026-11-23T15:00:00Z"))
        XCTAssertTrue(ChatActions.iso(Date(timeIntervalSince1970: 0)).hasSuffix(".000Z"))
    }

    func testLabelsAndStateActions() throws {
        let now = Date()
        let plain = chat("p", unread: 2)
        XCTAssertEqual(ChatSwipe.actions(.start).map { ChatActions.accessibleName($0, plain, now: now) },
                       ["Mark as read", "Pin", "Set a reminder"])
        XCTAssertEqual(ChatActions.menuOrder.map { ChatActions.menuTitle($0, chat("q"), now: now) },
                       ["Mark as unread", "Pin", "Remind…", "Archive", "Delete", "Mute…"])
        XCTAssertEqual(ChatActions.label(.archive, chat("r", archived: true), now: now), "Unarchive")

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let id = try XCTUnwrap(state.conversations.first?.id)
        XCTAssertTrue(state.toggleChatPinned(id))
        XCTAssertEqual(state.conversations.first?.pinned, true)
        state.setChatArchived(id, true)
        XCTAssertFalse(ChatActions.listOrder(state.conversations).contains { $0.id == id })
        state.setChatArchived(id, false)
        XCTAssertTrue(ChatActions.listOrder(state.conversations).contains { $0.id == id })
        state.setChatReminder(id, at: now.addingTimeInterval(-5))
        XCTAssertEqual(state.takeDueReminders(now: now).map(\.id), [id])
        XCTAssertTrue(state.takeDueReminders(now: now).isEmpty)
        XCTAssertNotNil(state.deleteChat(id))
        XCTAssertNil(state.conversations.first { $0.id == id })
    }

    func testOlderSavedConversationsDecode() throws {
        let json = #"{"id":"x","personIds":["lena"],"title":"X","unread":0,"messages":[]}"#
        let decoded = try JSONDecoder().decode(Conversation.self, from: Data(json.utf8))
        XCTAssertNil(decoded.pinned)
        XCTAssertNil(decoded.reminder)
    }
}
