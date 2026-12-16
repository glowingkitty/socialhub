import XCTest
@testable import SocialHubKit

final class NotificationCleanupTests: XCTestCase {
    private func notice(_ id: String, _ kind: String, chat: String?, thread: String = "") -> DeliveredNotice {
        var info: [AnyHashable: Any] = ["kind": kind]
        if let chat { info["chat"] = chat }
        return DeliveredNotice(id: id, thread: thread, userInfo: info)
    }

    func testAChatOnlyTapHasADestination() {
        let chat = "10000000-0000-4000-8000-000000000001"
        XCTAssertEqual(NotificationChatDestination(chat: chat)?.chat, chat)
        XCTAssertNil(NotificationChatDestination(chat: chat)?.messageId)
        XCTAssertNil(NotificationChatDestination(chat: "not-a-chat"))
    }

    func testMatchesOnlyThatChatsPushes() {
        let delivered = [
            notice("a", "message", chat: "C1"),
            notice("b", "message", chat: "c2"),
            notice("c", "missed_call", chat: nil, thread: "c1"),
            notice("d", "group_join_request", chat: "c1"),
            notice("reminder", "", chat: nil, thread: "c1"),
            notice("failed", MessageNotificationActions.deliveryNotice, chat: nil),
        ]
        XCTAssertEqual(NotificationCleanup.identifiers(for: "c1", in: delivered), ["a", "c", "d"])
        XCTAssertEqual(NotificationCleanup.identifiers(for: "c3", in: delivered), [])
    }

    func testBadgeCountsUnreadMessagesAndDeliveredPushes() {
        let delivered = [notice("a", "message", chat: "c1"), notice("b", "message", chat: "c1"),
                         notice("c", "message", chat: "c2"), notice("d", "missed_call", chat: "c2")]
        XCTAssertEqual(NotificationCleanup.badge(unread: [:], delivered: delivered), 3)
        XCTAssertEqual(NotificationCleanup.badge(unread: ["C1": 5, "c3": 1], delivered: delivered), 7)
        XCTAssertEqual(NotificationCleanup.badge(unread: ["c1": 5, "c3": 1], delivered: delivered, read: ["C1"]), 2)
        XCTAssertEqual(NotificationCleanup.badge(unread: ["c1": 0], delivered: []), 0)
        XCTAssertEqual(NotificationCleanup.badge(arriving: "c", delivered: delivered), 3)
        XCTAssertEqual(NotificationCleanup.badge(arriving: "new", delivered: delivered), 4)
    }
}
