// A long post text with a photo is cut after six lines with "Show more" (no scroll view in the
// card); the button grows the card to the full text, "Show less" folds it, the detail page shows all.
//
// Web counterpart: frontend/tests/flows/post-text.spec.ts
import XCTest

final class PostTextUITests: SocialHubUITestCase {
    private let id = "repair-cafe-update"

    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testLongTextWithPhotoShowsMoreAndExpands() {
        let app = launch(section: "posts", extra: ["-SHLongPostText"])
        let card = element(app, "post-\(id)")
        for _ in 0..<14 where !card.exists { app.swipeUp() }
        waitFor(card)
        XCTAssertEqual(card.scrollViews.count, 0, "post text never scrolls inside the card")
        let toggle = app.buttons["post-text-toggle-\(id)"]
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        waitFor(toggle)
        XCTAssertEqual(toggle.label, "Show more")
        let text = element(app, "post-text-\(id)")
        let collapsed = text.frame.height
        toggle.tap()
        XCTAssertEqual(toggle.label, "Show less")
        XCTAssertGreaterThan(text.frame.height, collapsed + 20)
        XCTAssertTrue(text.label.hasSuffix("w120"), "expanded card shows the whole text")
        toggle.tap()
        XCTAssertEqual(toggle.label, "Show more")
        XCTAssertEqual(card.scrollViews.count, 0)
    }
}
