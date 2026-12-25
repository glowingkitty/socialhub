// Landscape on iPhone and iPad (owner request, 5 Dec 2026): every main screen rotated to
// landscape, with named screenshots `<device>-light-landscape-<state>` for the build Mac's simulator
// screenshot pass (apple/README.md "Landscape screenshots"), and checks that the shell's controls
// stay on screen and clear of the notch / Dynamic Island, that a ≥ 900pt-wide screen opens details
// side by side (SocialHubKit LandscapeLayout), and that the full-screen viewers fill the screen.
//
// Web counterparts: frontend/tests/flows/landscape.spec.ts, frontend/src/lib/landscape.css,
// landscape states in frontend/scripts/apple-reference.mjs (`*-landscape`).
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class LandscapeUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Launches, then turns the device on its side and waits for the rotation to settle.
    private func landscape(section: String? = nil, extra: [String] = [],
                           orientation: UIDeviceOrientation = .landscapeLeft) -> XCUIApplication {
        let app = launch(section: section, extra: extra)
        XCUIDevice.shared.orientation = orientation
        let window = app.windows.firstMatch
        let wideWindow = NSPredicate { _, _ in window.frame.width > window.frame.height }
        expectation(for: wideWindow, evaluatedWith: window)
        waitForExpectations(timeout: 5)
        return app
    }

    /// Same names as the web reference (apple-reference.mjs DEVICES `iphone-landscape`,
    /// `iphone-promax-landscape`, `ipad-landscape`; states `landscape-<state>`).
    private func shot(_ app: XCUIApplication, _ state: String) {
        let width = app.windows.firstMatch.frame.width
        let prefix = device == "ipad" ? "ipad-landscape" : width >= 900 ? "iphone-promax-landscape" : "iphone-landscape"
        snapshot(app, "\(prefix)-light-landscape-\(state)")
    }

    private var phoneWithNotch: Bool { device == "iphone" }

    /// On screen, and on a notched iPhone clear of the side insets (≥ 44pt from both edges).
    private func onScreen(_ app: XCUIApplication, _ element: XCUIElement, clearOfNotch: Bool = true,
                          file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element, file: file, line: line)
        let window = app.windows.firstMatch.frame
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1, "left edge on screen", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1, "right edge on screen", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 1, "bottom edge on screen", file: file, line: line)
        if clearOfNotch && phoneWithNotch {
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX + 44, "clear of the left inset", file: file, line: line)
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX - 44, "clear of the right inset", file: file, line: line)
        }
    }

    private func wideScreen(_ app: XCUIApplication) -> Bool { app.windows.firstMatch.frame.width >= 900 }

    func testWideTabSwitchKeepsOpenChat() throws {
        let app = landscape()
        try XCTSkipUnless(wideScreen(app))
        let profile = app.buttons["person-marco"]
        waitFor(profile)
        profile.tap()
        let message = app.buttons["profile-message"].firstMatch
        waitFor(message)
        message.tap()
        let chat = any(app, "chat-messages")
        waitFor(chat)
        app.buttons["tab-posts"].tap()
        waitFor(any(app, "post-composer"))
        waitFor(chat)
        shot(app, "chat-pane-across-tabs")
    }

    // MARK: Sections

    func testMainSectionsInLandscape() {
        let app = landscape()
        for tab in ["people", "posts", "events", "spaces", "chats"] {
            app.buttons["tab-\(tab)"].tap()
            waitFor(app.buttons["tab-\(tab)"])
            onScreen(app, app.buttons["tab-\(tab)"])
            onScreen(app, app.buttons["add-fab"])
            onScreen(app, app.buttons["open-menu"])
            onScreen(app, app.buttons["my-profile"])
            if app.buttons["open-filter"].exists { onScreen(app, app.buttons["open-filter"]) }
            shot(app, tab)
        }
        // The other side up: the insets swap sides, the controls follow.
        XCUIDevice.shared.orientation = .landscapeRight
        app.buttons["tab-people"].tap()
        onScreen(app, app.buttons["open-menu"])
        onScreen(app, app.buttons["add-fab"])
        shot(app, "people-right")
    }

    func testMapsAndSettingsInLandscape() {
        let app = landscape()
        app.buttons["toggle-map"].tap()
        waitFor(any(app, "people-map"))
        shot(app, "people-map")
        app.buttons["toggle-map"].tap()
        app.buttons["open-menu"].tap()
        waitFor(any(app, "demo-menu"))
        shot(app, "menu")
        openSettingsGroup(app, "account")
        shot(app, "settings-account")
    }

    // MARK: Details

    func testProfileOpensBesideTheListOnWideScreensAndShowsItsTabs() {
        let app = landscape()
        personCard(app, "lena").tap()
        waitFor(app.buttons["breadcrumb"])
        let name = any(app, "profile-name")
        waitFor(name)
        // The compact header leaves the name on screen without scrolling.
        XCTAssertLessThanOrEqual(name.frame.maxY, app.windows.firstMatch.frame.maxY)
        if wideScreen(app) {
            // Side by side: the list stays next to the profile.
            XCTAssertTrue(app.scrollViews["people-list"].firstMatch.isHittable)
            XCTAssertTrue(app.buttons["person-lena"].firstMatch.isHittable)
        }
        shot(app, "profile")
        for tab in ["About me", "Events", "Projects"] where app.buttons["profile-tab-\(tab)"].exists {
            let button = app.buttons["profile-tab-\(tab)"]
            for _ in 0..<4 where !button.isHittable { app.swipeUp(velocity: .slow) }
            button.tap()
            shot(app, "profile-\(tab.lowercased().replacingOccurrences(of: " ", with: "-"))")
        }
    }

    func testOwnProfileAndShareInLandscape() {
        let app = landscape()
        app.buttons["my-profile"].tap()
        let name = any(app, "profile-name")
        waitFor(name)
        XCTAssertLessThanOrEqual(name.frame.maxY, app.windows.firstMatch.frame.maxY)
        shot(app, "own-profile")
        app.buttons["share-profile"].firstMatch.tap()
        let page = any(app, "share-profile-page")
        waitFor(page)
        let shareName = any(app, "share-name")
        waitFor(shareName)
        XCTAssertLessThanOrEqual(shareName.frame.maxY, app.windows.firstMatch.frame.maxY, "name visible without scrolling")
        onScreen(app, app.buttons["share-back"])
        shot(app, "share")
    }

    func testEventSpaceAndChatInLandscape() {
        let app = landscape(section: "events")
        let event = app.buttons["event-crafting"]
        waitFor(event)
        event.tap()
        waitFor(app.buttons["breadcrumb"])
        onScreen(app, app.buttons["breadcrumb"])
        shot(app, "event")
        app.buttons["tab-spaces"].tap()
        let space = app.buttons["space-xhain"]
        waitFor(space)
        space.tap()
        waitFor(app.buttons["breadcrumb"])
        shot(app, "space")
        app.buttons["tab-chats"].tap()
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        waitFor(app.buttons["chat-call"])
        onScreen(app, app.buttons["chat-call"])
        onScreen(app, app.buttons["send-message"].exists ? app.buttons["send-message"] : app.buttons["chat-add"])
        shot(app, "chat")
        app.buttons["chat-call"].tap()
        waitFor(any(app, "call-screen"))
        waitFor(app.buttons["call-end"])
        onScreen(app, app.buttons["call-end"])
        shot(app, "call")
        app.buttons["call-end"].tap()
    }

    // MARK: Composers and add contact

    func testComposersAndAddContactInLandscape() {
        let app = landscape(section: "posts")
        let input = any(app, "post-text-input")
        waitFor(input)
        input.tap()
        shot(app, "post-composer")
        app.terminate()

        let events = landscape(section: "events")
        events.buttons["add-fab"].tap()
        events.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Make a plan")).firstMatch
            .waitForExistence(timeout: 5)
        shot(events, "event-composer")
        events.terminate()

        let add = landscape(section: "add_contact", extra: ["-SHNoLocation"])
        waitFor(add.buttons["manual-entry"])
        shot(add, "add-contact")
    }

    // MARK: Full-screen viewers

    /// The viewer covers the whole window; its image is fitted (aspect-fit) inside it.
    private func fillsWindow(_ app: XCUIApplication, _ viewer: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(viewer, file: file, line: line)
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(viewer.frame.width, window.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(viewer.frame.height, window.height, accuracy: 1, file: file, line: line)
    }

    func testViewersRotateAndFitTheImage() {
        let app = landscape()
        personCard(app, "lena").tap()
        let picture = app.buttons["profile-change-pictures"].firstMatch
        waitFor(picture)
        picture.tap()
        fillsWindow(app, any(app, "profile-media-viewer"))
        shot(app, "profile-picture")
        // Back to portrait and on its side again: the picture follows.
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeRight
        fillsWindow(app, any(app, "profile-media-viewer"))
        app.buttons["Close"].firstMatch.tap()
        let background = app.buttons["profile-change-background"].firstMatch
        if background.waitForExistence(timeout: 5) {
            background.tap()
            fillsWindow(app, any(app, "profile-media-viewer"))
            shot(app, "profile-background")
            app.buttons["Close"].firstMatch.tap()
        }
        app.terminate()

        let posts = landscape(section: "posts")
        let media = posts.buttons["post-media-craft-night"]
        for _ in 0..<6 where !media.exists { posts.swipeUp(velocity: .slow) }
        waitFor(media)
        media.tap()
        waitFor(posts.buttons["close-media"])
        onScreen(posts, posts.buttons["close-media"])
        shot(posts, "post-media")
        posts.buttons["close-media"].tap()
        posts.terminate()

        let chats = landscape(section: "chats", extra: ["-SHTestChatMedia"])
        chats.buttons["chat-christopher"].tap()
        chats.buttons["chat-add"].tap()
        waitFor(chats.buttons["attach-file"])
        chats.selectComposerAttachment("Photo Library", in: "chat-add", button: "attach-file")
        waitFor(any(chats, "chat-media-composer"))
        shot(chats, "chat-media-composer")
        waitFor(chats.buttons["Send"])
        chats.buttons["Send"].tap()
        waitFor(chats.buttons["chat-media-tile-0"], timeout: 60)
        chats.buttons["chat-media-tile-0"].tap()
        fillsWindow(chats, any(chats, "chat-media-viewer"))
        shot(chats, "chat-media")
    }

    // MARK: Guests and signup

    func testGuestSignupInLandscape() {
        let app = landscape(extra: ["-SHGuestPreview", "-SHLocalProfile", "Lena"])
        let signup = app.buttons["guest-signup"]
        waitFor(signup)
        signup.tap()
        let field = app.textFields["signup-username"]
        waitFor(field)
        onScreen(app, field)
        shot(app, "signup")
    }
}
