// Post text is always shown in full (owner, 24 Dec 2026): a long text with a link and hashtags above
// a photo has no scroll view, no line limit and no "Show more", in the feed and on a profile.
//
// Web counterpart: frontend/tests/flows/post-text.spec.ts
import XCTest

final class PostTextUITests: SocialHubUITestCase {
    private let id = "repair-cafe-update"

    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func expectWholeText(_ app: XCUIApplication, _ name: String) {
        let card = element(app, "post-\(id)")
        for _ in 0..<24 where !card.exists { app.swipeUp() }
        waitFor(card)
        let text = element(app, "post-text-\(id)")
        waitFor(text)
        XCTAssertEqual(card.scrollViews.count, 0, "post text never scrolls inside the card")
        XCTAssertFalse(app.buttons["Show more"].exists)
        XCTAssertTrue(text.label.hasSuffix("#lastword"), "the text ends with its last hashtag")
        // About 120 words, a link and hashtags at body size need many lines on every device.
        let words = CGFloat(text.label.count) * 7.5
        XCTAssertGreaterThan(text.frame.height, words / text.frame.width * 14, "every line is laid out")
        XCTAssertGreaterThanOrEqual(card.frame.maxY + 1, text.frame.maxY, "the card is as tall as its text")
        XCTAssertGreaterThanOrEqual(text.frame.minY + 1, card.frame.minY)
        snapshot(app, "\(device)-light-post-long-text-\(name)")
    }

    func testLongTextWithLinkHashtagsAndPhotoIsWholeInTheFeed() {
        expectWholeText(launch(section: "posts", extra: ["-SHLongPostText"]), "feed")
    }

    func testLongTextIsWholeOnTheProfile() {
        let app = launch(section: "people", extra: ["-SHLongPostText"])
        let person = app.buttons["person-christopher"]
        for _ in 0..<8 where !person.isHittable { app.swipeUp() }
        waitFor(person)
        person.tap()
        let tab = app.buttons["profile-tab-posts"]
        waitFor(tab)
        tab.tap()
        let views = app.buttons["toggle-grid"]
        if views.waitForExistence(timeout: 3), views.label == "Show list" { views.tap() }
        expectWholeText(app, "profile")
    }
}
