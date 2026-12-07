// Profile picture likes and replies in the demo (docs/specs/profile-picture-history.md): a
// person's picture opens the full-screen viewer with the heart and count (liking fills it and
// counts 1) and the reply button; reply opens the one-to-one chat with "Replying to Lena’s
// profile picture" above the composer (✕ drops it), and the sent bubble keeps the quote.
// Screenshots "<device>-light-profile-picture-viewer" and "<device>-light-picture-reply-composer"
// match the web reference states of the same names (frontend/scripts/apple-reference.mjs).
// Past pictures, visibility, Delete and "Liked by" need an account (live mode) and are covered by
// the kit tests (ProfilePicturesTests) and the web real-backend spec.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never
// in the cloud or on the dev server. Written, not run (owner rule, 28 Nov 2026).
import XCTest

final class ProfilePictureHistoryUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testLikeAndReplyToSomeonesPicture() {
        let app = launch(appearance: "light", section: "people")
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        let picture = app.buttons["profile-change-pictures"].firstMatch
        waitFor(picture)
        picture.tap()
        waitFor(any(app, "profile-media-viewer"))

        // The heart and its count; liking fills it.
        let like = app.buttons["picture-like"]
        waitFor(like)
        XCTAssertEqual(like.label, "Like picture")
        XCTAssertEqual(like.value as? String, "0 likes")
        like.tap()
        XCTAssertEqual(like.label, "Unlike picture")
        XCTAssertEqual(like.value as? String, "1 like")
        snapshot(app, "\(device)-light-profile-picture-viewer")

        // Reply: the chat with the picture quoted above the composer.
        let reply = app.buttons["picture-reply"]
        waitFor(reply)
        XCTAssertEqual(reply.label, "Reply to picture")
        reply.tap()
        let quote = any(app, "picture-reply-preview")
        waitFor(quote)
        XCTAssertTrue(quote.label.contains("Replying to Lena’s profile picture"), quote.label)
        snapshot(app, "\(device)-light-picture-reply-composer")

        let field = any(app, "message-field")
        waitFor(field)
        field.tap()
        typeText(into: field, "Love this one")
        app.buttons["send-message"].tap()
        XCTAssertTrue(quote.waitForNonExistence(timeout: 3), "sent: the composer quote is gone")
        let bubbleQuote = any(app, "picture-reply-quote")
        waitFor(bubbleQuote)
        XCTAssertTrue(bubbleQuote.label.contains("Replied to Lena’s profile picture"), bubbleQuote.label)
    }

    func testDroppingTheQuoteSendsAPlainMessage() {
        let app = launch(appearance: "light", section: "people")
        app.buttons["person-lena"].tap()
        let picture = app.buttons["profile-change-pictures"].firstMatch
        waitFor(picture)
        picture.tap()
        let reply = app.buttons["picture-reply"]
        waitFor(reply)
        reply.tap()
        waitFor(any(app, "picture-reply-preview"))
        app.buttons["picture-reply-drop"].tap()
        XCTAssertTrue(any(app, "picture-reply-preview").waitForNonExistence(timeout: 3))
    }
}
