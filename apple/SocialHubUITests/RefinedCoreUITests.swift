// The release-blocking core flows (tests/core-flows.json) in the refined design, which the app starts
// in since 26 Dec 2026. The other core tests start the earlier design (`-SHUITest` without `-SHLook`),
// so on their own they say nothing about what people open. Fixtures only, no server.
//
// Web counterparts: frontend/tests/real/login.spec.ts, chat-sending.spec.ts, posting.spec.ts, calls.spec.ts,
// account-contacts.spec.ts (the web runs them in the refined design already).
import XCTest

final class RefinedCoreUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func start(_ section: String, extra: [String] = []) -> XCUIApplication {
        launch(section: section, extra: ["-SHLook", "refined"] + extra)
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ app: XCUIApplication, _ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testEverySectionOpens() {
        let app = start("people")
        waitFor(app.scrollViews["people-list"], timeout: 30)
        snapshot(app, "\(device)-light-refined-core-people")
        for (section, landmark) in [("posts", "post-composer"), ("chats", "chat-christopher"), ("spaces", "spaces-list")] {
            app.terminate()
            app.launchArguments[app.launchArguments.count - 1] = section
            app.launch()
            waitFor(any(app, landmark), timeout: 30)
            if section == "spaces" { waitFor(app.firstCard(of: section)) }
            snapshot(app, "\(device)-light-refined-core-\(section)")
            if section == "spaces" { XCTAssertTrue(app.reveal(app.buttons["space-xhain"]), "Missing space-xhain") }
        }
    }

    /// Without example people, as a new install starts: Settings leads to the login form.
    func testLogInCanBeReached() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHLook", "refined", "-SHSection", "people"]
        app.launch()
        let settings = app.buttons["open-menu"].firstMatch
        waitFor(settings, timeout: 30)
        settings.tap()
        tapMenuItem(app, "menu-log-in")
        let passkey = app.buttons["login-passkey"]
        waitFor(passkey)
        XCTAssertTrue(passkey.isHittable)
        typeText(into: app.textFields["login-email"], "robin@example.org")
        typeText(into: app.secureTextFields["login-password"], "an example password")
        waitFor(app.buttons["login-submit"])
        XCTAssertTrue(app.buttons["login-submit"].isEnabled)
        snapshot(app, "\(device)-light-refined-core-login")
    }

    func testAMessageIsSentAndStaysInTheChat() {
        let app = start("chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row, timeout: 30)
        row.tap()
        let field = any(app, "message-field")
        waitFor(field)
        typeText(into: field, "See you at the garden")
        let send = app.buttons["send-message"]
        waitFor(send)
        send.tap()
        waitFor(text(app, "See you at the garden"))
        XCTAssertTrue(send.waitForNonExistence(timeout: 5), "the field is empty again")
        app.buttons["breadcrumb"].firstMatch.tap()
        waitFor(row)
        row.tap()
        waitFor(text(app, "See you at the garden"))
    }

    func testAPhotoWithTextIsPosted() {
        let app = start("posts", extra: ["-SHTestPostPhoto"])
        waitFor(any(app, "post-composer"), timeout: 30)
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(any(app, "post-media-preview"))
        typeText(into: any(app, "post-text-input"), "Our garden today")
        let post = app.buttons["share-post"]
        waitFor(post)
        XCTAssertTrue(post.isEnabled)
        post.tap()
        XCTAssertTrue(any(app, "post-media-preview").waitForNonExistence(timeout: 10), "the box is empty again")
        waitFor(text(app, "Our garden today"))
    }

    func testAnOwnPhotoOpensAndCloses() {
        let app = start("posts", extra: ["-SHPostPersistence", UUID().uuidString, "-SHTestPostPhoto"])
        waitFor(any(app, "post-composer"), timeout: 30)
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(any(app, "post-media-preview"))
        typeText(into: any(app, "post-text-input"), "Our garden today")
        app.buttons["share-post"].tap()
        let row = app.buttons["latest-own-row"].firstMatch
        waitFor(row)
        row.tap()
        let viewer = any(app, "media-viewer")
        waitFor(viewer)
        waitFor(app.buttons["media-like"])
        snapshot(app, "\(device)-light-refined-core-photo-open")
        app.buttons["close-media"].firstMatch.tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
        waitFor(row)
    }

    func testACallStartsAndEnds() {
        let app = start("chats")
        waitFor(app.buttons["chat-christopher"], timeout: 30)
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["chat-call"])
        app.buttons["chat-call"].tap()
        waitFor(any(app, "call-screen"))
        let end = app.buttons["call-end"]
        waitFor(end)
        snapshot(app, "\(device)-light-refined-core-call")
        end.tap()
        XCTAssertTrue(any(app, "call-screen").waitForNonExistence(timeout: 5))
        waitFor(any(app, "message-field"))
    }

    func testAContactAddedByHandIsSaved() {
        let app = start("people", extra: ["-SHNoLocation", "-SHTestPlaces"])
        waitFor(app.buttons["share-profile"], timeout: 30)
        app.buttons["share-profile"].tap()
        waitFor(app.buttons["share-add-someone"])
        app.buttons["share-add-someone"].tap()
        waitFor(app.buttons["add-by-hand"])
        app.buttons["add-by-hand"].tap()
        let name = app.textFields["contact-name"]
        waitFor(name)
        typeText(into: name, "Robin Example\n")
        // Return closes the keyboard and Save moves down with it; a tap on the way there misses it.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
        app.buttons["contact-save"].waitUntilStill()
        app.buttons["contact-save"].tap()
        let heading = any(app, "profile-name")
        waitFor(heading)
        XCTAssertTrue(heading.label.contains("Robin Example"), heading.label)
        snapshot(app, "\(device)-light-refined-core-contact")
    }
}
