// Web counterpart: frontend/tests/flows/iphone-composer-surfaces.spec.ts.
import XCTest
#if os(iOS)
import UIKit
#endif

final class ComposerSurfaceUITests: XCTestCase {
    func testChatAndPostFieldSurfacesInLightAndDark() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            checkSurface(section: "chats", fieldID: "message-field", appearance: appearance)
            checkSurface(section: "posts", fieldID: "post-text-input", appearance: appearance)
        }
    }

    private func checkSurface(section: String, fieldID: String, appearance: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", section, "-SHAppearance", appearance, "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        defer { app.terminate() }

        if section == "chats" {
            let chat = app.buttons["chat-christopher"]
            XCTAssertTrue(chat.waitForExistence(timeout: 10))
            activate(chat)
            let notificationPrompt = app.buttons["notification-ask-not-now"]
            if notificationPrompt.exists { activate(notificationPrompt) }
        }

        let field = app.descendants(matching: .any)[fieldID].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(field.isHittable)
        if section == "chats" {
            let add = app.buttons["chat-add"]
            let mic = app.buttons["voice-record"]
            XCTAssertTrue(add.exists && mic.exists)
            let row = add.frame.union(mic.frame)
            XCTAssertLessThanOrEqual(row.width, 721)
            let pane = app.descendants(matching: .any)["chat-screen"].firstMatch
            XCTAssertEqual(row.midX, pane.frame.midX, accuracy: 3)
        } else {
            XCTAssertLessThanOrEqual(app.descendants(matching: .any)["post-composer"].firstMatch.frame.width, 721)
        }
        snapshot(app, "\(device)-\(appearance)-\(section)-composer-surface")
        activate(field)
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        snapshot(app, "\(device)-\(appearance)-\(section)-composer-surface-focus")
        field.typeText("A brighter place to type.")
        XCTAssertTrue((field.value as? String)?.contains("A brighter place to type.") == true)
    }

    private func activate(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private var device: String {
        #if os(macOS)
        "mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
