import XCTest
@testable import SocialHubKit

/// Same strings as frontend/tests/unit/encryption-label.spec.ts.
final class EncryptionLabelTests: XCTestCase {
    func testHybridChatsAndCallsSayPostQuantum() {
        XCTAssertEqual(EncryptionLabel.label(postQuantum: true), "Post-quantum end-to-end encrypted")
        XCTAssertEqual(EncryptionLabel.sentence(.chat, postQuantum: true), "This chat is post-quantum end-to-end encrypted.")
        XCTAssertEqual(EncryptionLabel.sentence(.call, postQuantum: true), "This call is post-quantum end-to-end encrypted.")
    }

    func testClassicalChatsKeepEndToEndEncryptedAndNeverOverclaim() {
        XCTAssertEqual(EncryptionLabel.label(postQuantum: false), "End-to-end encrypted")
        XCTAssertEqual(EncryptionLabel.sentence(.chat, postQuantum: false), "This chat is end-to-end encrypted.")
        XCTAssertEqual(EncryptionLabel.sentence(.call, postQuantum: false), "This call is end-to-end encrypted.")
        for text in [EncryptionLabel.label(postQuantum: true), EncryptionLabel.upgradeHint] {
            XCTAssertNil(text.range(of: "quantum-proof", options: .caseInsensitive))
            XCTAssertFalse(text.hasSuffix("encryption"))
        }
    }

    func testTheChatListFlagComesFromTheCore() {
        let chat = LiveChat(id: "c", personIds: [], title: "T", messages: [])
        XCTAssertFalse(chat.postQuantum, "unknown means classical: never overclaim")
        XCTAssertTrue(LiveChat.postQuantum(from: ["post_quantum": .bool(true)]))
        XCTAssertFalse(LiveChat.postQuantum(from: ["post_quantum": .bool(false)]))
        XCTAssertFalse(LiveChat.postQuantum(from: [:]))
    }
}
