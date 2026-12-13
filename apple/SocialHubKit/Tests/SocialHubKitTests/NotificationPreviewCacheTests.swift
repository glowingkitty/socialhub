#if canImport(CryptoKit)
import XCTest
@testable import SocialHubKit

final class NotificationPreviewCacheTests: XCTestCase {
    func testPreviewIsEncryptedAndBoundToTheTappedMessage() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let chat = UUID().uuidString
        let destination = try XCTUnwrap(NotificationChatDestination(payload:
            NotificationPayload(kind: "message", chat: chat, messageId: UUID().uuidString)))
        let other = try XCTUnwrap(NotificationChatDestination(payload:
            NotificationPayload(kind: "message", chat: chat, messageId: UUID().uuidString)))
        let key = Data(repeating: 1, count: 32)
        let cache = NotificationPreviewCache(directory: directory, notificationKey: key)
        let plain = Data(#"{"v":1,"from":"Synthetic sender","text":"Synthetic message"}"#.utf8)
        XCTAssertNil(cache.read(destination))
        try cache.write(plain, for: destination)
        XCTAssertEqual(cache.read(destination)?.text, "Synthetic message")
        try cache.write(plain, for: other)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        for file in files { XCTAssertNil(try Data(contentsOf: file).range(of: Data("Synthetic".utf8))) }
        let wrongKey = NotificationPreviewCache(directory: directory, notificationKey: Data(repeating: 2, count: 32))
        XCTAssertNil(wrongKey.read(destination))
        XCTAssertNil(cache.read(destination, now: Date().addingTimeInterval(31 * 60)))
        cache.remove(destination)
        XCTAssertNil(cache.read(destination))
        XCTAssertEqual(cache.read(other)?.from, "Synthetic sender")
    }
}
#endif
