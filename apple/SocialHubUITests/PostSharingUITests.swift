// Web counterparts: frontend/tests/flows/posts-actions.spec.ts and apple-reference.mjs.
import XCTest
import UIKit

final class PostSharingUITests: SocialHubUITestCase {
    private let id = "my-workbench-update"
    private let link = "https://socialhub-ui-demo.vercel.app/p/my-workbench-update"

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testPostActionsShareAndMapTimeScreenshots() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let actions = element(app, "post-actions-\(id)")
            waitFor(actions)
            XCTAssertEqual(actions.buttons.count, 3)
            let comment = app.buttons["comments-\(id)"]
            let share = app.buttons["share-\(id)"]
            XCTAssertLessThan(app.buttons["like-\(id)"].frame.midX, comment.frame.midX)
            XCTAssertLessThan(comment.frame.midX, share.frame.midX)
            XCTAssertEqual(comment.label, "1 · Lena")
            snapshot(app, "\(device)-\(appearance)-posts-actions")
            comment.tap()
            let reply = element(app, "comment-input-\(id)")
            waitFor(reply)
            share.tap()
            XCTAssertTrue(reply.waitForNonExistence(timeout: 3))
            waitFor(app.images["post-share-qr"])
            let panel = element(app, "post-share-panel-\(id)")
            XCTAssertEqual(panel.frame.midY, app.frame.midY, accuracy: 35)
            let send = app.buttons["post-share-send"]
            XCTAssertFalse(send.isEnabled)
            app.buttons["post-share-recipient-christopher"].tap()
            app.buttons["post-share-recipient-makers"].tap()
            XCTAssertTrue(send.isEnabled)
            snapshot(app, "\(device)-\(appearance)-posts-share")
            app.buttons["post-share-copy"].tap()
            XCTAssertEqual(app.buttons["post-share-copy"].label, "Copied")
            send.tap()
            waitFor(app.staticTexts["Sent to Christopher and Friday Makers."])
            XCTAssertFalse(send.isEnabled)
            share.tap()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 3))

            app.buttons["open-filter"].tap()
            let search = app.textFields["search-posts"]
            waitFor(search)
            search.tap()
            typeText(into: search, "labelled the spare tools")
            app.buttons["show-results"].tap()
            app.buttons["toggle-map"].tap()
            let pin = app.buttons["map-pin-\(id)"]
            waitFor(pin)
            XCTAssertFalse((pin.value as? String ?? "").isEmpty)
            snapshot(app, "\(device)-\(appearance)-posts-map-times")
            if UIDevice.current.userInterfaceIdiom == .phone {
                let map = element(app, "posts-map")
                map.pinch(withScale: 0.25, velocity: -2)
                let hiddenTime = NSPredicate { _, _ in
                    pin.exists && (pin.value as? String ?? "").isEmpty
                }
                expectation(for: hiddenTime, evaluatedWith: pin)
                waitForExpectations(timeout: 5)
            }
            app.terminate()
        }
    }

    func testSharedPostLinkOpensPostDetail() {
        let app = launch(extra: ["-SHOpenURL", link])
        waitFor(element(app, "post-detail"))
        waitFor(element(app, "post-\(id)"))
    }
}
