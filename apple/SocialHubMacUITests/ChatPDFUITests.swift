// Web counterpart: frontend/tests/real/chat-files.spec.ts.
import XCTest

final class ChatPDFUITests: XCTestCase {
    func testPDFPreviewOpensAndPages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion",
                               "-SHAppearance", "light", "-SHSection", "chats", "-SHTestPDF"]
        app.launchWithWindow()

        let conversation = app.buttons["chat-christopher"]
        XCTAssertTrue(conversation.waitForExistence(timeout: 10))
        conversation.click()
        app.buttons["chat-add"].click()
        app.selectComposerAttachment("Choose File", in: "chat-add", button: "attach-file")
        XCTAssertTrue(app.descendants(matching: .any)["composer-file-1"].waitForExistence(timeout: 10))
        app.buttons["send-message"].click()

        let preview = app.buttons["chat-pdf-preview-0"]
        XCTAssertTrue(preview.waitForExistence(timeout: 15))
        XCTAssertEqual(preview.label, "Preview of Workshop plan.pdf")
        snapshot(app, "mac-light-chat-document-card")

        preview.click()
        let position = app.descendants(matching: .any)["chat-pdf-page-position"].firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 10))
        XCTAssertEqual(position.label, "Page 1 of 2")
        snapshot(app, "mac-light-chat-document-pdf-page-one")
        app.buttons["Next page"].click()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Page 2 of 2"),
                                                object: position)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
        snapshot(app, "mac-light-chat-document-pdf-page-two")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
