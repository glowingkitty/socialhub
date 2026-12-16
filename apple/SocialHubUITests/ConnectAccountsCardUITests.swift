// The "Post once, share everywhere" card at the top of Posts (`-SHConnectCardPreview`): its button
// opens Settings → Connected accounts and close hides it. Who sees it is tested in the kit
// (ConnectAccountsCardTests). Web counterpart: the PostsPage `connectCard` preview.
import XCTest

final class ConnectAccountsCardUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func card(_ appearance: String) -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHConnectCardPreview"])
        waitFor(app.buttons["connect-card-connect"])
        snapshot(app, "\(device)-\(appearance)-posts-connect-card")
        return app
    }

    func testCloseHidesTheCard() {
        let app = card("light")
        app.buttons["connect-card-close"].tap()
        XCTAssertFalse(app.buttons["connect-card-connect"].waitForExistence(timeout: 2))
    }

    func testConnectOpensConnectedAccounts() {
        let app = card("dark")
        app.buttons["connect-card-connect"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch)
    }
}
