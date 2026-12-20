// Web counterpart: frontend/tests/flows/iphone-composer-surfaces.spec.ts.
import XCTest
#if os(iOS)
import UIKit
#endif

final class ComposerSurfaceUITests: XCTestCase {
    func testSendRemainsTappableWithSchedulingTipVisible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", "chats", "-SHAppearance", "light", "-SHResetScheduleTip"]
        app.launch()
        defer { app.terminate() }
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        activate(chat)
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        activate(field)
        let message = "I can bring the spare lamp."
        field.typeText(message)
        let tip = app.staticTexts["schedule-hold-hint"]
        let send = app.buttons["send-message"]
        XCTAssertTrue(tip.waitForExistence(timeout: 5))
        XCTAssertEqual(tip.label, "Tip: press and hold Send to schedule.")
        XCTAssertTrue(send.isHittable)
        XCTAssertLessThanOrEqual(tip.frame.maxY, send.frame.minY)
        snapshot(app, "\(device)-light-schedule-hold-hint")
        activate(send)
        let sent = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", message)).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 10))
        XCTAssertTrue(tip.waitForNonExistence(timeout: 5))

        activate(field)
        field.typeText("And an extension cord.")
        let close = app.buttons["schedule-hold-hint-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        activate(close)
        XCTAssertFalse(tip.exists)
        XCTAssertTrue(send.isHittable)
    }

    #if os(iOS)
    func testChatAndPostOpenTheSystemAttachmentMenu() {
        continueAfterFailure = false
        for (section, toggle, attach) in [
            ("chats", "chat-add", "attach-file"),
            ("posts", "post-more", "post-add-media"),
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHSection", section, "-SHAppearance", "light"]
            app.launch()
            defer { app.terminate() }
            if section == "chats" {
                let conversation = app.buttons["chat-christopher"]
                XCTAssertTrue(conversation.waitForExistence(timeout: 10))
                activate(conversation)
            }
            let more = app.buttons[toggle].firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 10))
            activate(more)
            let attachment = app.buttons[attach].firstMatch
            XCTAssertTrue(attachment.waitForExistence(timeout: 10))
            XCTAssertEqual(attachment.label, "Add attachment")
            tapVisibleComposerControl(attachment, in: app)
            XCTAssertTrue(app.buttons["Photo Library"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Choose File"].firstMatch.exists)
            snapshot(app, "\(device)-light-\(section)-composer-attachment-menu")
        }
    }
    #endif

    func testPostDefaultsToTheLastSelectedAudience() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let key = UUID().uuidString
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", "posts", "-SHPostAudienceTestKey", key]
        app.launch()
        let audience = app.buttons["post-audience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 10))
        activate(audience)
        let closeFriends = app.buttons["audience-close"].firstMatch
        XCTAssertTrue(closeFriends.waitForExistence(timeout: 5))
        activate(closeFriends)
        XCTAssertTrue(audience.label.contains("Close friends"))
        app.terminate()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(audience.waitForExistence(timeout: 10))
        XCTAssertTrue(audience.label.contains("Close friends"))
    }

    func testChatLocationOpensAndSharesFromTheBottomSheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", "chats", "-SHAppearance", "light", "-SHTestPlaces", "-SHTestSpot", "52.5132,13.4537"]
        app.launch()
        defer { app.terminate() }
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        activate(chat)
        let prompt = app.buttons["notification-ask-not-now"]
        if prompt.exists { activate(prompt) }
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        activate(field)
        field.typeText("Keep this draft")
        activate(app.buttons["chat-add"])
        activate(app.buttons["chat-share-place"])
        let sheet = app.descendants(matching: .any)["chat-location-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.buttons["place-add"].exists)
        XCTAssertTrue(app.buttons["bottom-sheet-close"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["bottom-sheet-handle"].firstMatch.exists)
        snapshot(app, "\(device)-light-chat-location-sheet")
        let share = app.buttons["chat-place-share"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        activate(share)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Keep this draft")
        let card = app.descendants(matching: .any)["chat-place-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.staticTexts["xHain Hack & Makespace"].exists)
        XCTAssertTrue(card.staticTexts["Hackerspace"].exists)
        XCTAssertTrue(card.staticTexts["Grünberger Straße 16"].exists)
        XCTAssertTrue(card.staticTexts["10243 Berlin"].exists)
        let google = card.descendants(matching: .any)["chat-place-google-maps"].firstMatch
        let apple = card.descendants(matching: .any)["chat-place-apple-maps"].firstMatch
        XCTAssertTrue(google.exists)
        XCTAssertTrue(apple.exists)
        XCTAssertTrue(google.frame.minY < apple.frame.minY ||
                      (google.frame.minY == apple.frame.minY && google.frame.minX < apple.frame.minX))
        snapshot(app, "\(device)-light-chat-place-card")
        XCTAssertEqual(app.state, .runningForeground)
    }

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
        #if os(macOS)
        app.activate()
        if !app.windows.firstMatch.exists {
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        #endif

        if section == "chats" {
            let chat = app.buttons["chat-christopher"]
            XCTAssertTrue(chat.waitForExistence(timeout: 10))
            activate(chat)
            let notificationPrompt = app.buttons["notification-ask-not-now"]
            if notificationPrompt.exists { activate(notificationPrompt) }
        }

        let taggedField = app.descendants(matching: .any)[fieldID].firstMatch
        XCTAssertTrue(taggedField.waitForExistence(timeout: 10))
        let field: XCUIElement
        #if os(iOS)
        if section == "posts", taggedField.frame.isEmpty {
            // SwiftUI can give the identifier to a zero-sized accessibility wrapper on iOS.
            // Use the editable control inside the post composer for the tap and typing checks.
            let surface = app.descendants(matching: .any)["post-composer"].firstMatch
            let editable = surface.textViews.firstMatch
            field = editable.exists ? editable : surface.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10))
        } else {
            field = taggedField
        }
        #else
        field = taggedField
        #endif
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
        #if os(macOS)
        XCTAssertTrue(field.isHittable)
        activate(field)
        #else
        tapVisibleComposerControl(field, in: app)
        #endif
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        snapshot(app, "\(device)-\(appearance)-\(section)-composer-surface-focus")
        field.typeText("A brighter place to type.")
        XCTAssertTrue((field.value as? String)?.contains("A brighter place to type.") == true)
    }

    #if os(iOS)
    private func tapVisibleComposerControl(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.isEnabled)
        let frame = element.frame
        XCTAssertFalse(frame.isEmpty)
        XCTAssertTrue(app.frame.contains(CGPoint(x: frame.midX, y: frame.midY)))
        // SwiftUI can expose these controls without an XCTest-generated hit point.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    #endif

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

extension XCUIApplication {
    func selectComposerAttachment(_ choice: String, in toggleID: String, button buttonID: String) {
        let control = descendants(matching: .any)[buttonID].firstMatch
        if !control.exists {
            let toggle = buttons[toggleID].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 10))
            #if os(macOS)
            toggle.click()
            #else
            toggle.tap()
            #endif
        }
        XCTAssertTrue(control.waitForExistence(timeout: 10))
        #if os(macOS)
        control.click()
        let item = descendants(matching: .menuItem).matching(NSPredicate(format: "label == %@", choice)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
        #else
        control.tap()
        let item = buttons[choice].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        #endif
    }
}
