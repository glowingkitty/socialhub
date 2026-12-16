import Foundation
import XCTest
@testable import SocialHubKit

final class NotificationActionOutboxTests: XCTestCase {
    private let chat = "10000000-0000-4000-8000-000000000001"
    private let message = "10000000-0000-4000-8000-000000000002"

    func testReplyAndReactionTargetTheMessageWithoutChangingDefaultTap() throws {
        for group in [false, true] {
            let payload = NotificationPayload(kind: "message", chat: chat, group: group, messageId: message)
            XCTAssertNil(NotificationQuickAction(payload: payload, action: "default", input: nil))
            XCTAssertNil(NotificationQuickAction(payload: payload, action: MessageNotificationActions.reply, input: " "))
            let reply = try XCTUnwrap(NotificationQuickAction(payload: payload, action: MessageNotificationActions.reply, input: " On my way "))
            XCTAssertEqual(reply.sendRequest.operation, "chat_send")
            XCTAssertEqual(reply.sendRequest.arguments["reply_to"].string, message)
            XCTAssertEqual(reply.sendRequest.arguments["id"].string, chat)
            XCTAssertEqual(reply.sendRequest.arguments["text"].string, "On my way")
            let reaction = try XCTUnwrap(NotificationQuickAction(payload: payload, action: MessageNotificationActions.thumbsUp, input: nil))
            XCTAssertEqual(reaction.sendRequest.operation, "chat_message_action")
            XCTAssertEqual(reaction.sendRequest.arguments["action"], ["kind": "react", "message": .string(message), "emoji": "👍", "active": true])
            XCTAssertEqual(reaction.sendRequest.arguments["message_id"].string, reaction.id.uuidString.lowercased())
        }
        let older = NotificationPayload(kind: "message", chat: chat)
        XCTAssertNil(NotificationQuickAction(payload: older, action: MessageNotificationActions.thumbsUp, input: nil))
    }

    #if canImport(CryptoKit)
    @MainActor
    func testOfflineReplyPersistsAcrossRestartsAndOnlyRetriesReadAfterSend() async throws {
        enum TransportFailure: Error { case offline }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = Data(repeating: 3, count: 32)
        let outbox = NotificationActionOutbox(directory: directory, notificationKey: key)
        let payload = NotificationPayload(kind: "message", chat: chat, group: true, messageId: message)
        let reply = try XCTUnwrap(NotificationQuickAction(payload: payload, action: MessageNotificationActions.reply, input: "Synthetic private text"))
        try outbox.write(reply)
        let sealed = try Data(contentsOf: directory.appendingPathComponent(reply.id.uuidString))
        XCTAssertNil(sealed.range(of: Data("Synthetic private text".utf8)))
        XCTAssertNil(sealed.range(of: Data(message.utf8)))
        XCTAssertTrue(NotificationActionOutbox(directory: directory, notificationKey: Data(repeating: 5, count: 32)).pending().isEmpty)

        do {
            try await outbox.deliver(reply, send: { _ in throw TransportFailure.offline }, markRead: { _, _ in
                XCTFail("An unsent reply must not mark the chat read")
            }, checkAccess: {})
            XCTFail("Transport failure should be reported")
        } catch TransportFailure.offline {}
        let reopened = NotificationActionOutbox(directory: directory, notificationKey: key)
        XCTAssertEqual(reopened.pending(), [reply])
        do {
            try await reopened.deliver(try XCTUnwrap(reopened.pending().first), send: { queued in
                XCTAssertEqual(queued.sendRequest.arguments["message_id"], reply.sendRequest.arguments["message_id"])
                return 42
            }, markRead: { _, _ in throw TransportFailure.offline }, checkAccess: {})
            XCTFail("Read failure should be reported")
        } catch TransportFailure.offline {}
        let readOnly = try XCTUnwrap(reopened.pending().first)
        XCTAssertEqual(readOnly.readThrough, 42)
        try await reopened.deliver(readOnly, send: { _ in
            XCTFail("A delivered reply must not be sent again")
            return nil
        }, markRead: { chat, sequence in
            XCTAssertEqual(chat, self.chat)
            XCTAssertEqual(sequence, 42)
        }, checkAccess: {})
        XCTAssertTrue(reopened.pending().isEmpty)
    }

    @MainActor
    func testReactionMarksTheChatRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = NotificationActionOutbox(directory: directory, notificationKey: Data(repeating: 3, count: 32))
        let payload = NotificationPayload(kind: "message", chat: chat, messageId: message)
        let reaction = try XCTUnwrap(NotificationQuickAction(payload: payload, action: MessageNotificationActions.thumbsUp, input: nil))
        try outbox.write(reaction)
        try await outbox.deliver(reaction, send: { queued in
            XCTAssertEqual(queued, reaction)
            return 42
        }, markRead: { chat, sequence in
            XCTAssertEqual(chat, self.chat)
            XCTAssertEqual(sequence, 42)
        }, checkAccess: {})
        XCTAssertTrue(outbox.pending().isEmpty)
    }
    #endif
}
