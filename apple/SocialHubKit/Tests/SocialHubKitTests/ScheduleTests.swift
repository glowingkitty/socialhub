import XCTest
@testable import SocialHubKit

final class ScheduleTests: XCTestCase {
    func testDeliveryStatusAndDueDateComeFromTheCore() throws {
        let item = try XCTUnwrap(ScheduledItem([
            "id": .string("schedule"),
            "chat_id": .string("chat"),
            "revision": .number(2),
            "due_at": .string("2027-01-03T10:00:00Z"),
            "status": .string("waiting_for_sender"),
            "body": ["text": .string("Coffee at ten?"), "reply_to": .string("message")],
        ]))
        XCTAssertEqual(item.status, .waitingForSender)
        XCTAssertEqual(item.text, "Coffee at ten?")
        XCTAssertEqual(item.replyTo, "message")
        XCTAssertEqual(item.revision, 2)
        XCTAssertEqual(item.due, ChatActions.date("2027-01-03T10:00:00Z"))
    }

    func testSchedulingDateMustBeInTheNextThirtyDays() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(ScheduledItem.accepts(now, now: now))
        XCTAssertTrue(ScheduledItem.accepts(now.addingTimeInterval(ScheduledItem.maxAdvance), now: now))
        XCTAssertFalse(ScheduledItem.accepts(now.addingTimeInterval(ScheduledItem.maxAdvance + 1), now: now))
    }

    func testPostScheduledOutcomeIsDistinctFromHeld() {
        let outcome = PublishOutcome(id: "post", status: "scheduled")
        XCTAssertTrue(outcome.scheduled)
        XCTAssertFalse(outcome.held)
    }
}
