// Shared posts, events, spaces and projects in chats (docs/specs/chat-shared-items.md): a public
// post shared through Share → a recent chat shows as a post card in the bubble (author, text with
// "Show more", the first photo); tapping it opens the post in the full-screen post view. A link of
// this app to a post this account can't see (or that isn't there) shows the neutral card, which
// opens nothing. Named screenshot: chat-shared-post (web state in frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/chat-shared-items.spec.ts,
// frontend/scripts/proof-steps/chat-shared-items.mjs
// Run in the iOS/iPadOS Simulator on the build Mac only (owner rule, 5 Dec 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatSharedItemsUITests: SocialHubUITestCase {
    private let demoOrigin = "https://socialhub-ui-demo.vercel.app"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func field(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["message-field"].exists ? app.textFields["message-field"] : app.textViews["message-field"]
    }

    func testASharedPublicPostShowsItsCardAndOpensThePost() {
        // Christopher's public post (fixtures.ts `repair-cafe-update`: photo, place, long text).
        let id = "repair-cafe-update"
        let app = launch(extra: ["-SHOpenURL", "\(demoOrigin)/p/\(id)"])
        let share = app.buttons["share-\(id)"]
        waitFor(share)
        share.tap()
        let recipient = app.buttons["post-share-recipient-lena"]
        waitFor(recipient)
        recipient.tap()
        app.buttons["post-share-send"].tap()
        waitFor(app.staticTexts["Sent to Lena."])
        app.buttons["tab-chats"].firstMatch.tap()
        app.buttons["chat-lena"].tap()

        let card = element(app, "shared-post-card")
        waitFor(card)
        // The card, not the bare link card.
        XCTAssertFalse(app.buttons["chat-link-card"].exists)
        let open = app.buttons["shared-post-open"]
        waitFor(open)
        XCTAssertTrue(open.label.contains("Christopher"))
        let more = app.buttons["shared-post-show-more"]
        if more.exists {
            more.tap()
            waitFor(app.buttons["Show less"])
        }
        snapshot(app, "\(device)-light-chat-shared-post")
        open.tap()
        waitFor(element(app, "post-detail"))
        waitFor(element(app, "post-\(id)"))
    }

    func testALinkToAPostThisAccountCantSeeShowsTheNeutralCard() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let message = field(app)
        waitFor(message)
        message.tap()
        // A bare link of this app to a post that isn't on this device: no snapshot, so "not available".
        typeText(into: message, "\(demoOrigin)/p/demo-post-not-here")
        app.buttons["Send"].tap()
        let neutral = element(app, "shared-post-unavailable")
        waitFor(neutral)
        XCTAssertTrue(neutral.label.contains("isn’t available") || app.staticTexts["This post isn’t available to you"].exists)
        neutral.tap()
        XCTAssertFalse(element(app, "post-detail").waitForExistence(timeout: 2))
    }
}
