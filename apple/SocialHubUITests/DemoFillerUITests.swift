// Demo filler in the guest preview (-SHGuestPreview; live mode labels it the same way for
// signed-in accounts): sample posts, events, spaces and profiles carry "Dummy", their actions are
// off with a small hint, and nothing is sent. Named screenshots match
// frontend/scripts/apple-reference.mjs: dummy-event-detail, dummy-space-detail, dummy-profile.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never
// in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/real/demo-filler.spec.ts, frontend/tests/real/guest-preview.spec.ts
import XCTest

final class DemoFillerUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func guest(section: String) -> XCUIApplication {
        launch(section: section, extra: ["-SHGuestPreview"])
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testSampleEventAnswersAreOffWithAHint() {
        let app = guest(section: "events")
        app.buttons["event-crafting"].tap()
        let going = app.buttons["event-going"]
        waitFor(going)
        XCTAssertFalse(going.isEnabled)
        app.buttons["event-rsvp-open"].tap()
        XCTAssertFalse(app.buttons["event-interested"].isEnabled)
        XCTAssertEqual(any(app, "dummy-hint").label, "Dummy event: answers are off.")
        XCTAssertFalse(app.buttons["event-calendar"].exists)
        XCTAssertFalse(app.buttons["event-report"].exists)
        snapshot(app, "\(device)-light-dummy-event-detail")
    }

    func testSampleSpaceSavingIsOffWithAHint() {
        let app = guest(section: "spaces")
        app.buttons["space-xhain"].tap()
        let save = app.buttons["space-save"]
        waitFor(save)
        XCTAssertFalse(save.isEnabled)
        XCTAssertEqual(any(app, "dummy-hint").label, "Dummy space: saving is off.")
        snapshot(app, "\(device)-light-dummy-space-detail")
    }

    func testSampleProfileHasNoActionsOnlyAHint() {
        let app = guest(section: "people")
        let card = app.buttons["person-lena"]
        waitFor(card)
        XCTAssertTrue(card.label.hasSuffix(", dummy profile"))
        card.tap()
        waitFor(any(app, "dummy-hint"))
        XCTAssertEqual(any(app, "dummy-hint").label, "Dummy profile: connecting and messages are off.")
        XCTAssertFalse(app.buttons["profile-follow"].exists)
        XCTAssertFalse(app.buttons["Message Lena"].exists)
        snapshot(app, "\(device)-light-dummy-profile")
    }

    func testSamplePostCannotBeShared() {
        let app = guest(section: "posts")
        let comments = app.buttons["comments-repair-cafe-update"]
        let feed = app.scrollViews.firstMatch
        for _ in 0..<12 where !comments.exists { feed.swipeUp() }
        waitFor(comments)
        // No Share action on a sample post (web PostCard `shareable`).
        XCTAssertFalse(app.buttons["share-repair-cafe-update"].exists)
    }
}
