// Web counterpart: frontend/tests/flows/iphone-composer-surfaces.spec.ts.
import XCTest
#if os(iOS)
import UIKit
#endif

final class ComposerSurfaceUITests: XCTestCase {
    func testSendRemainsTappableWithSchedulingTipVisible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHSeed", "apple-reference",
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
    /// The system picker in front of the app: PHPicker or the document browser (both out of process,
    /// reached through their Cancel button and their own controls).
    /// The document browser's first start on a fresh simulator can take longer than 10 s (iOS Tier 1,
    /// 2 Jan 2027: it was on screen right after the old wait had given up).
    private func systemPickerShown(_ app: XCUIApplication, timeout: TimeInterval = 30) -> Bool {
        let signs = [app.buttons["Cancel"], app.navigationBars["Photos"], app.buttons["Browse"], app.buttons["Recents"]]
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if signs.contains(where: { $0.firstMatch.exists }) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return signs.contains { $0.firstMatch.exists }
    }

    /// + shows Photo and File as separate direct actions (no "Add attachment" chooser, owner
    /// 22 Dec 2026); each opens the system picker at once, in the chat and the post composer.
    func testChatAndPostPhotoAndFileOpenTheSystemPickersDirectly() {
        continueAfterFailure = false
        for (section, toggle, photo, file) in [
            ("chats", "chat-add", "chat-add-photo", "attach-file"),
            ("posts", "post-more", "post-add-photo", "post-add-media"),
        ] {
            for (identifier, label) in [(photo, "Photo"), (file, "File")] {
                let app = XCUIApplication()
                app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHLook", "refined", "-SHSeed", "apple-reference",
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
                let action = app.buttons[identifier].firstMatch
                XCTAssertTrue(action.waitForExistence(timeout: 5))
                XCTAssertEqual(action.label, label)
                XCTAssertFalse(app.buttons["Add attachment"].exists, "no intermediate chooser")
                if label == "Photo" { snapshot(app, "\(device)-light-\(section)-composer-attachment-actions") }
                XCTAssertTrue(action.waitForExistence(timeout: 5), "\(identifier) is shown once the + is open")
                #if os(macOS)
                activate(action)
                #else
                action.tapWhereShown(in: app)
                #endif
                XCTAssertTrue(systemPickerShown(app), "\(section) \(label) opens the system picker: \(app.debugDescription)")
                XCTAssertFalse(app.otherElements["composer-menu-sheet"].exists)
            }
        }
    }

    /// Opening the + changes neither the composer's size nor the + position (owner, 22 Dec 2026).
    func testPostPlusKeepsTheComposerStill() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHSeed", "apple-reference",
                               "-SHSection", "posts", "-SHAppearance", "light"]
        app.launch()
        defer { app.terminate() }
        let composer = app.descendants(matching: .any)["post-composer"].firstMatch
        let more = app.buttons["post-more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        let before = (composer.frame, more.frame)
        activate(more)
        XCTAssertTrue(app.buttons["post-add-photo"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(composer.frame.height, before.0.height, accuracy: 0.5, "the composer keeps its height")
        XCTAssertEqual(more.frame.minY, before.1.minY, accuracy: 0.5, "the + stays where it was")
        activate(more)
        XCTAssertTrue(app.buttons["post-camera"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(composer.frame.height, before.0.height, accuracy: 0.5)
    }
    #endif

    func testPostDefaultsToTheLastSelectedAudience() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let key = UUID().uuidString
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHSeed", "apple-reference",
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
        // -SHTestPlaces stays last: before -SHTestSpot, macOS opens the position as a file and shows no window.
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHLook", "refined", "-SHSeed", "apple-reference",
                               "-SHSection", "chats", "-SHAppearance", "light", "-SHTestSpot", "52.5132,13.4537", "-SHTestPlaces"]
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
        let sharePlace = app.buttons["chat-share-place"].firstMatch
        XCTAssertTrue(sharePlace.waitForExistence(timeout: 10))
        #if os(macOS)
        activate(sharePlace)
        #else
        // The + actions are never "hittable" in a chat (see tapWhereShown); the sheet proves the tap.
        sharePlace.tapWhereShown(in: app)
        #endif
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

    /// The new look: the field takes the click, the text and the send, on the Mac as on the phone.
    func testAMessageIsTypedAndSentInTheNewLook() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHLook", "refined",
                               "-SHSeed", "apple-reference", "-SHSection", "chats", "-SHAppearance", "light",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        defer { app.terminate() }
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 30))
        activate(chat)
        let notificationPrompt = app.buttons["notification-ask-not-now"]
        if notificationPrompt.exists { activate(notificationPrompt) }
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        #if os(macOS)
        XCTAssertTrue(field.waitForHittable(timeout: 10))
        activate(field)
        #else
        // Like the + actions, the field is drawn and takes taps but isn't reported hittable; the focus proves the tap.
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tapWhereShown(in: app)
        #endif
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        field.typeText("See you at the garden")
        let send = app.buttons["send-message"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        activate(send)
        // The Mac reports the bubble as one element, "message-own".
        let sent = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'message-text', 'message-own'}"))
            .matching(NSPredicate(format: "label CONTAINS %@", "See you at the garden")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        snapshot(app, "\(device)-light-refined-message-sent")
    }

    private func checkSurface(section: String, fieldID: String, appearance: String) {
        let app = XCUIApplication()
        // "YES": macOS reads "-name value" pairs. After three bare switches a value is left over, counts
        // as a file to open, and the Mac app starts without its window.
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHSeed", "apple-reference",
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
        // The field exists while the chat still fades in over the list; it can be used once that is done.
        XCTAssertTrue(field.waitForHittable(timeout: 5))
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

extension XCUIElement {
    /// Exists and can take a tap (the open + row fades in; a tap during the fade can miss).
    func waitForHittable(timeout: TimeInterval = 5) -> Bool {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: self)
        return XCTWaiter.wait(for: [ready], timeout: timeout) == .completed
    }
}

extension XCUIElement {
    /// Taps the element where it is drawn, like a finger. In a chat, the + actions are on screen
    /// but XCTest's accessibility hit test never calls them hittable (iOS Tier 1, 22 Dec 2026),
    /// so a plain `tap()` refuses. The caller then checks what the tap did (the picker opened).
    func tapWhereShown(in app: XCUIApplication) {
        if waitForHittable(timeout: 2) { return tap() }
        XCTContext.runActivity(named: "\(identifier) not hittable; tapping its on-screen position") { activity in
            activity.add(XCTAttachment(string: app.debugDescription))
        }
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}

extension XCUIApplication {
    /// Photo and File are separate direct actions behind the + (no chooser, owner 22 Dec 2026):
    /// "Photo Library" taps the composer's Photo action, anything else its File action (`buttonID`).
    func selectComposerAttachment(_ choice: String, in toggleID: String, button buttonID: String) {
        let identifier = choice == "Photo Library" ? (toggleID == "chat-add" ? "chat-add-photo" : "post-add-photo") : buttonID
        let control = descendants(matching: .any)[identifier].firstMatch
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
        #else
        // While the row opens, its buttons have no place yet; asking whether one can be tapped then fails the test.
        control.waitUntilStill(timeout: 15)
        // iOS sometimes keeps reporting no place for a row that is drawn and complete. Close and open it again, as a
        // person would; if the button still has no place, the tap below fails the test.
        if !control.frame.minX.isFinite {
            let toggle = buttons[toggleID].firstMatch
            XCTContext.runActivity(named: "\(identifier) has no place; opening the row again") { activity in
                activity.add(XCTAttachment(string: debugDescription))
                toggle.tap()
                XCTAssertTrue(control.waitForNonExistence(timeout: 5))
                toggle.tap()
                XCTAssertTrue(control.waitForExistence(timeout: 10))
            }
            control.waitUntilStill(timeout: 15)
        }
        // Actions past the screen edge need a swipe; the first ones are on screen.
        if control.frame.maxX > frame.maxX {
            scrollViews["composer-action-options"].firstMatch.swipeLeft()
        }
        // Asking "can it be tapped?" fails the test when the button has lost its place again (1 Jan 2027), so a button
        // that stands on screen is tapped where it stands. What the tap opens is checked by the caller.
        let place = control.frame
        if place.minX.isFinite, !place.isEmpty, frame.contains(place) {
            coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX - frame.minX, dy: place.midY - frame.minY)).tap()
        } else {
            control.tapWhereShown(in: self)
        }
        #endif
    }
}

extension XCUIApplication {
    /// Scrolls the page until the element is built and its middle stands clear of the top and bottom bars.
    /// The lists build a card only when it comes near the screen; joining or saving moves it to the top,
    /// so a search can start upwards.
    @discardableResult
    func reveal(_ element: XCUIElement, startingUp: Bool = false) -> Bool {
        _ = element.waitForExistence(timeout: 3)
        for step in 0..<28 {
            if element.exists {
                let middle = element.frame.midY / max(frame.height, 1)
                if middle > 0.16, middle < 0.8 { return element.isHittable }
                scrollPage(down: middle >= 0.8)
            } else {
                scrollPage(down: (step < 9) != startingUp)
            }
        }
        return false
    }

    /// A slow half page, without the tap a fling would leave behind.
    private func scrollPage(down: Bool) {
        #if os(macOS)
        scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: down ? -300 : 300)
        #else
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.65 : 0.35))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.35 : 0.65))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.15)
        #endif
    }

    /// The first card of the list: something of the section is on screen.
    func firstCard(of section: String) -> XCUIElement {
        let start = section == "events" ? "event-card-join-" : "space-card-save-"
        return buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", start)).firstMatch
    }
}
