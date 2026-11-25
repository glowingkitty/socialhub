// Web counterparts: frontend/tests/flows/posts-discovery.spec.ts and the composer reference states.
import XCTest

final class PostsDiscoveryUITests: XCTestCase {
    private func element(_ root: XCUIElement, _ id: String) -> XCUIElement {
        root.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func snapshot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testWidePublishAndCommentLinks() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHSection", "posts", "-SHAppearance", appearance,
                                   "-ApplePersistenceIgnoreState", "YES"]
            app.launch()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let field = element(app, "post-text-input")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["Your posts"].exists)
            XCTAssertFalse(element(app, "post-demo-post-balcony-morning").exists)
            snapshot(window, "mac-\(appearance)-posts-composer")

            app.buttons["add-fab"].click()
            field.typeText("I’ll bring a spare lamp to the repair meetup.")
            app.buttons["share-post"].click()
            let pane = element(app, "context-pane")
            XCTAssertTrue(pane.waitForExistence(timeout: 5))
            let published = pane.staticTexts["I’ll bring a spare lamp to the repair meetup."]
            XCTAssertTrue(published.waitForExistence(timeout: 5))
            XCTAssertTrue(published.isHittable)
            snapshot(window, "mac-\(appearance)-own-post-published")
            pane.buttons["profile-back"].click()
            XCTAssertTrue(pane.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["I’ll bring a spare lamp to the repair meetup."].exists)

            app.buttons["my-profile"].click()
            XCTAssertTrue(pane.waitForExistence(timeout: 5))
            let ownPlus = app.buttons["profile-post-add"]
            XCTAssertTrue(ownPlus.waitForExistence(timeout: 5))
            ownPlus.click()
            let ownField = element(pane, "post-text-input")
            XCTAssertTrue(ownField.isHittable)
            snapshot(window, "mac-\(appearance)-own-posts-composer")
            ownField.typeText("A draft from my profile.")
            pane.buttons["share-post"].click()
            XCTAssertTrue(pane.staticTexts["A draft from my profile."].waitForExistence(timeout: 5))
            pane.buttons["profile-back"].click()
            XCTAssertTrue(ownPlus.waitForExistence(timeout: 5))
            pane.buttons["profile-back"].click()

            let notice = element(app, "post-comment-notice")
            XCTAssertTrue(notice.waitForExistence(timeout: 5))
            notice.click()
            let comment = pane.staticTexts.containing(NSPredicate(format: "label CONTAINS 'bring my lamp'")).firstMatch
            XCTAssertTrue(comment.waitForExistence(timeout: 5))
            XCTAssertTrue(comment.isHittable)
            snapshot(window, "mac-\(appearance)-own-post-comments")
            app.terminate()
        }
    }
}
