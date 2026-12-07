// Profile picture likes, replies and history in the demo (docs/specs/profile-picture-history.md),
// the same fixture as the web (profile-pictures.ts `fixtureProfilePictures`): Christopher's
// picture opens the full-screen viewer with his two generated past pictures ("1 of 3", "From
// <month year>"), the heart and count (liking counts once more) and the reply button; reply opens
// the one-to-one chat with "Replying to Christopher’s profile picture" above the composer (×
// drops it), and the sent bubble keeps the quote. Your own picture shows your past picture
// `me:past-1` (Only me, "1 like. Show who liked it" → "Liked by" with one person, Everyone,
// Delete → "Deleted.").
// Screenshots "<device>-light-profile-picture-viewer", "<device>-light-picture-reply-composer"
// and "<device>-light-own-past-picture" match the web reference states of the same names
// (frontend/scripts/apple-reference.mjs).
//
// The web's own-past spec runs in the test-only profile media mode (the own Private · Public ·
// Past (n) sheet, `__socialhubProfileMedia`); the Apple demo has no such mode, so this case uses the
// demo's own read-only viewer, which shows the same past picture and owner controls (as the web
// demo does outside that mode). "No past pictures." and Past (n) are the live sheet's
// (OwnPastPicturesView).
//
// Web counterpart: frontend/tests/flows/profile-picture-history.spec.ts.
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

    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    private func openChristophersPicture(_ app: XCUIApplication) {
        let person = app.buttons["person-christopher"]
        waitFor(person)
        person.tap()
        let picture = app.buttons["profile-change-pictures"].firstMatch
        waitFor(picture)
        picture.tap()
        waitFor(any(app, "profile-media-viewer"))
    }

    func testBrowseLikeAndReplyToSomeonesPicture() {
        let app = launch(appearance: "light", section: "people")
        openChristophersPicture(app)

        // His current picture and two generated past ones.
        let position = any(app, "picture-position")
        waitFor(position)
        XCTAssertEqual(position.label, "1 of 3")
        XCTAssertFalse(app.buttons["picture-previous"].isEnabled)
        app.buttons["picture-next"].tap()
        XCTAssertEqual(position.label, "2 of 3")
        XCTAssertTrue(any(app, "picture-from").label.hasPrefix("From "))
        app.buttons["picture-previous"].tap()
        XCTAssertEqual(position.label, "1 of 3")
        app.buttons["picture-next"].tap()

        // The heart and its count (christopher:past-1 starts at 4, like the web); liking counts once.
        let like = app.buttons["picture-like"]
        waitFor(like)
        XCTAssertEqual(like.label, "Like picture")
        XCTAssertEqual(like.value as? String, "4 likes")
        like.tap()
        XCTAssertEqual(like.label, "Unlike picture")
        XCTAssertEqual(like.value as? String, "5 likes")
        // No owner controls on someone else's picture.
        XCTAssertFalse(any(app, "picture-visibility").exists)
        XCTAssertFalse(app.buttons["picture-delete"].exists)
        snapshot(app, "\(device)-light-profile-picture-viewer")

        // Reply: the chat with the picture quoted above the composer.
        let reply = app.buttons["picture-reply"]
        XCTAssertEqual(reply.label, "Reply to picture")
        reply.tap()
        let quote = any(app, "picture-reply-preview")
        waitFor(quote)
        XCTAssertTrue(quote.label.contains("Replying to Christopher’s profile picture"), quote.label)
        snapshot(app, "\(device)-light-picture-reply-composer")

        let field = any(app, "message-field")
        waitFor(field)
        field.tap()
        typeText(into: field, "Love this one!")
        app.buttons["send-message"].tap()
        XCTAssertTrue(quote.waitForNonExistence(timeout: 3), "sent: the composer quote is gone")
        let bubbleQuote = any(app, "picture-reply-quote")
        waitFor(bubbleQuote)
        XCTAssertTrue(bubbleQuote.label.contains("Replied to Christopher’s profile picture"), bubbleQuote.label)
    }

    func testDroppingTheQuoteSendsAPlainMessage() {
        let app = launch(appearance: "light", section: "people")
        openChristophersPicture(app)
        let reply = app.buttons["picture-reply"]
        waitFor(reply)
        reply.tap()
        waitFor(any(app, "picture-reply-preview"))
        app.buttons["picture-reply-drop"].tap()
        XCTAssertTrue(any(app, "picture-reply-preview").waitForNonExistence(timeout: 3))
    }

    func testYourOwnPastPictureWhoSeesItLikesAndDelete() {
        let app = launch(appearance: "light", section: "people")
        let mine = app.buttons["my-profile"]
        waitFor(mine)
        mine.tap()
        let picture = app.buttons["profile-change-pictures"].firstMatch
        waitFor(picture)
        picture.tap()
        waitFor(any(app, "profile-media-viewer"))

        // Your current picture, then me:past-1.
        let position = any(app, "picture-position")
        waitFor(position)
        XCTAssertEqual(position.label, "1 of 2")
        XCTAssertFalse(app.buttons["picture-like"].exists, "never a like button on your own picture")
        app.buttons["picture-next"].tap()
        XCTAssertEqual(position.label, "2 of 2")

        // A replaced picture starts as Only me.
        let onlyMe = app.buttons["picture-visibility-owner"]
        let everyone = app.buttons["picture-visibility-everyone"]
        waitFor(onlyMe)
        XCTAssertTrue(onlyMe.isSelected)
        everyone.tap()
        XCTAssertTrue(everyone.isSelected)
        XCTAssertFalse(onlyMe.isSelected)
        snapshot(app, "\(device)-light-own-past-picture")

        // You see who liked it.
        let likes = app.buttons["picture-likes"]
        XCTAssertEqual(likes.label, "1 like. Show who liked it")
        likes.tap()
        let likedBy = any(app, "picture-liked-by")
        waitFor(likedBy)
        XCTAssertTrue(label(app, "Liked by").exists)
        app.buttons["picture-liked-by-close"].tap()
        XCTAssertTrue(likedBy.waitForNonExistence(timeout: 3))

        // One tap, no confirm.
        app.buttons["picture-delete"].tap()
        waitFor(label(app, "Deleted."))
        XCTAssertFalse(app.buttons["picture-delete"].exists, "no past picture left")
        XCTAssertFalse(position.exists, "only the current picture")
    }
}
