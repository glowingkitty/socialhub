import XCTest

/// The Figma WATCH frames on the watch (docs/design/watch-wireframes/01–12), with the sample data
/// (`-SHWatchUITest`: fixtures, no network). Every test attaches named screenshots; run on a 41 mm
/// and a 49 mm simulator and compare them with the frames side by side.
final class WatchNavigationTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ extra: [String] = [], profile: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHWatchUITest", "-SHSeed", "watch"] + (profile ? ["-SHLocalProfile", "Alex"] : []) + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = name
        proof.lifetime = .keepAlways
        add(proof)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    // Frames 01, 07, 09, 11: the switcher of each section and its list.
    func testSwitchersAndLists() {
        for (tab, frame) in [("people", "01"), ("posts", "07"), ("events", "09"), ("chats", "11")] {
            let app = launch(["-SHTab", tab, "-SHSwitcher"])
            XCTAssertTrue(element(app, "watch-switcher").waitForExistence(timeout: 10), tab)
            XCTAssertTrue(element(app, "watch-switch-\(tab)").exists)
            shot(app, "\(frame)-\(tab)-switcher")
            element(app, "watch-switch-\(tab)").tap()
            XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5))
            shot(app, "\(frame)-\(tab)-list")
            app.swipeUp()
            shot(app, "\(frame)-\(tab)-list-scrolled")
            app.terminate()
        }
    }

    /// The Digital Crown moves through the sections; the highlighted one opens by itself.
    func testSwitcherCrownAndAutoOpen() {
        let app = launch(["-SHTab", "people", "-SHSwitcher"])
        XCTAssertTrue(element(app, "watch-switch-people").waitForExistence(timeout: 10))
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.6)
        shot(app, "switcher-crown-moved")
        XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5), "opens after about 1.4 s")
        XCTAssertFalse(element(app, "watch-people-title").exists, "the crown chose another section")
        shot(app, "switcher-auto-opened")
    }

    // Frames 02–06.
    func testPeopleScreens() {
        for (route, name) in [("add", "02-add-contact"), ("form", "03-contact-form"), ("contact:marco", "04-contact-profile"),
                              ("person:amina", "05-public-profile"), ("share", "06-share-qr")] {
            let app = launch(["-SHTab", "people", "-SHRoute", route])
            XCTAssertTrue(element(app, "watch-back").waitForExistence(timeout: 10), route)
            sleep(2)
            shot(app, name)
            app.swipeUp()
            shot(app, name + "-scrolled")
            app.terminate()
        }
    }

    /// The QR code fills the width; its module size goes into the report (about 50 cm reading).
    func testShareQRSize() {
        let app = launch(["-SHTab", "people", "-SHRoute", "share"])
        let qr = element(app, "watch-qr")
        XCTAssertTrue(qr.waitForExistence(timeout: 10))
        let size = XCTAttachment(string: "\(qr.value as? String ?? "") frame \(qr.frame.width)x\(qr.frame.height) of screen \(app.frame.width)x\(app.frame.height)")
        size.name = "06-qr-size"
        size.lifetime = .keepAlways
        add(size)
        XCTAssertGreaterThan(qr.frame.width, app.frame.width * 0.85)
        qr.tap()
        XCTAssertTrue(element(app, "watch-qr-full").waitForExistence(timeout: 5))
        shot(app, "06-share-qr-full")
    }

    // Frame 08: the picture alone, a tap shows the text, press and hold the like and comment buttons.
    func testFullScreenMediaAndVideo() {
        let app = launch(["-SHTab", "posts", "-SHViewer", "craft-night"])
        let viewer = element(app, "watch-viewer")
        XCTAssertTrue(viewer.waitForExistence(timeout: 10))
        sleep(1)
        shot(app, "08-viewer")
        app.tap()
        XCTAssertTrue(element(app, "watch-viewer-text").waitForExistence(timeout: 3))
        shot(app, "08-viewer-text")
        app.tap()
        app.press(forDuration: 0.8)
        XCTAssertTrue(element(app, "watch-viewer-actions").waitForExistence(timeout: 3))
        shot(app, "08-viewer-like-comment")
        app.terminate()

        let video = launch(["-SHTab", "posts", "-SHViewer", "studio-motion"])
        XCTAssertTrue(element(video, "watch-viewer-video").waitForExistence(timeout: 10), "the video plays in the viewer")
        sleep(2)
        shot(video, "08-viewer-video")
    }

    func testPostsLikeAndComment() {
        let app = launch(["-SHTab", "posts"])
        let like = element(app, "watch-like-craft-night")
        XCTAssertTrue(like.waitForExistence(timeout: 10))
        let before = like.value as? String
        like.tap()
        XCTAssertNotEqual(like.value as? String, before, "like counts")
        shot(app, "07-posts-liked")
        element(app, "watch-comment-craft-night").tap()
        XCTAssertTrue(element(app, "watch-add-comment").waitForExistence(timeout: 5))
        shot(app, "07-comments")
    }

    // Frame 10 and the Spaces detail.
    func testEventAndSpaceDetail() {
        let app = launch(["-SHTab", "events", "-SHRoute", "event:crafting"])
        let join = element(app, "watch-join")
        XCTAssertTrue(join.waitForExistence(timeout: 10))
        sleep(1)
        shot(app, "10-event-detail")
        app.swipeUp()
        shot(app, "10-event-detail-scrolled")
        app.terminate()
        let spaces = launch(["-SHTab", "spaces"])
        XCTAssertTrue(element(spaces, "watch-space-xhain").waitForExistence(timeout: 10))
        shot(spaces, "09-spaces-list")
        element(spaces, "watch-space-xhain").tap()
        XCTAssertTrue(element(spaces, "watch-save-space").waitForExistence(timeout: 5))
        shot(spaces, "10-space-detail")
    }

    // Frame 12, and a guest's first message: name and terms first (no account, no login).
    func testGuestChat() {
        let first = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher"], profile: false)
        XCTAssertTrue(element(first, "watch-mic").waitForExistence(timeout: 10))
        shot(first, "12-chat")
        element(first, "watch-sticker").tap()
        let pick = first.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'watch-sticker-'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        shot(first, "12-stickers")
        pick.tap()
        XCTAssertTrue(element(first, "watch-profile-name").waitForExistence(timeout: 5), "a guest gives a name and accepts the terms first")
        shot(first, "guest-name-and-terms")
        first.terminate()

        // The same guest after giving a name (local guest identity on the watch): the sticker sends.
        let app = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher"])
        XCTAssertTrue(element(app, "watch-mic").waitForExistence(timeout: 10))
        let before = app.images.count
        element(app, "watch-sticker").tap()
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'watch-sticker-'")).firstMatch
        XCTAssertTrue(sticker.waitForExistence(timeout: 5))
        sticker.tap()
        XCTAssertTrue(element(app, "watch-mic").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertGreaterThan(app.images.count, before, "the sticker shows in the chat")
        shot(app, "12-chat-sticker-sent")
        // A short tap on the microphone is the hint, as on iOS.
        element(app, "watch-mic").tap()
        XCTAssertTrue(element(app, "watch-notice").waitForExistence(timeout: 3))
        shot(app, "12-chat-hold-to-record")
    }

    func testGuestBrowsesWithoutLogin() {
        let app = launch(["-SHTab", "people", "-SHSwitcher"], profile: false)
        XCTAssertTrue(element(app, "watch-login").waitForExistence(timeout: 10), "Login shows when not signed in")
        for tab in ["people", "posts", "events", "spaces", "chats", "search"] {
            if !element(app, "watch-switcher").exists { element(app, "watch-section-pill").tap() }
            let item = element(app, "watch-switch-\(tab)")
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            var turns = 0
            while !item.isHittable, turns < 10 { XCUIDevice.shared.rotateDigitalCrown(delta: 0.3); turns += 1 }
            item.tap()
            XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5), tab)
            shot(app, "guest-\(tab)")
        }
    }
}
