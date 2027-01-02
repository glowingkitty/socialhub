import XCTest
@testable import SocialHubKit

/// Web: frontend/tests/unit/chat-enrolment.spec.ts.
final class ChatEnrolmentTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func look(_ seconds: TimeInterval?, early: Int = 0, activity: TimeInterval? = nil) -> ChatEnrolment.Look? {
        ChatEnrolment.lookDue(now: now, last: seconds.map { now.addingTimeInterval(-$0) }, early: early,
                              activityAt: activity.map { now.addingTimeInterval(-$0) })
    }

    func testEveryChatAtFirstAndThenEveryTenMinutes() {
        XCTAssertEqual(look(nil), .usual)
        XCTAssertEqual(look(600), .usual)
        XCTAssertNil(look(599))
        XCTAssertNil(look(599, activity: 200))
    }

    func testAChatWithNewActivityGetsThreeEarlyLooks() {
        XCTAssertEqual(look(15, activity: 20), .early)
        XCTAssertEqual(look(15, early: 2, activity: 20), .early)
        XCTAssertNil(look(14, activity: 20))
        XCTAssertNil(look(15, early: 3, activity: 20))
    }
}
