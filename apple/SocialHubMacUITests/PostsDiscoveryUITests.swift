// Web counterparts: posts-discovery.spec.ts, posts-local-media.spec.ts and Apple reference states.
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

    private func launch(_ appearance: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", "posts", "-SHAppearance", appearance,
                               "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch()
        return app
    }

    func testWidePublishAndCommentLinks() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let pin = element(app, "latest-own-post")
            let field = element(app, "post-text-input")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["Your posts"].exists)
            XCTAssertFalse(element(app, "post-demo-post-balcony-morning").exists)
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
            snapshot(window, "mac-\(appearance)-posts-composer")

            app.buttons["toggle-grid"].click()
            XCTAssertTrue(element(app, "posts-grid").waitForExistence(timeout: 5))
            XCTAssertTrue(pin.exists)
            XCTAssertLessThanOrEqual(pin.frame.width, 720)
            snapshot(window, "mac-\(appearance)-posts-pinned-grid")
            app.buttons["toggle-grid"].click()

            let fromPosts = "I’ll bring a spare lamp to the repair meetup."
            app.buttons["add-fab"].click()
            field.typeText(fromPosts)
            app.buttons["share-post"].click()
            let pane = element(app, "context-pane")
            XCTAssertTrue(pin.staticTexts[fromPosts].waitForExistence(timeout: 5))
            XCTAssertFalse(pane.exists)
            snapshot(window, "mac-\(appearance)-own-post-published")

            app.buttons["my-profile"].click()
            XCTAssertTrue(pane.waitForExistence(timeout: 5))
            let ownPlus = app.buttons["profile-post-add"]
            XCTAssertTrue(ownPlus.waitForExistence(timeout: 5))
            ownPlus.click()
            let ownField = element(pane, "post-text-input")
            XCTAssertTrue(ownField.isHittable)
            snapshot(window, "mac-\(appearance)-own-posts-composer")
            let fromProfile = "Posted from my profile."
            ownField.typeText(fromProfile)
            pane.buttons["share-post"].click()
            XCTAssertTrue(pane.staticTexts[fromProfile].waitForExistence(timeout: 5))
            XCTAssertTrue(pane.staticTexts[fromPosts].waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-own-profile-post-published")
            pane.buttons["profile-back"].click()
            XCTAssertTrue(pin.staticTexts[fromProfile].waitForExistence(timeout: 5))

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

    func testWideLocalPhotoPreviewGridAndViewer() {
        continueAfterFailure = false
        let caption = "A colour study from my sketchbook."
        for appearance in ["light", "dark"] {
            let app = launch(appearance, extra: ["-SHTestPostPhoto"])
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            app.buttons["post-add-media"].click()
            XCTAssertTrue(element(app, "post-media-preview").waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-posts-composer-attachment")
            let field = element(app, "post-text-input")
            field.click()
            field.typeText(caption)
            app.buttons["share-post"].click()
            XCTAssertTrue(element(app, "latest-own-post").staticTexts[caption].waitForExistence(timeout: 5))

            app.buttons["my-profile"].click()
            let profile = element(app, "context-pane")
            XCTAssertTrue(profile.waitForExistence(timeout: 5))
            profile.buttons["toggle-grid"].click()
            let tile = profile.buttons["Open photo post: " + caption]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-own-post-media-grid")
            tile.click()
            let viewer = element(app, "media-viewer")
            XCTAssertTrue(viewer.waitForExistence(timeout: 5))
            XCTAssertTrue(element(viewer, "post-image").waitForExistence(timeout: 5))
            XCTAssertTrue(viewer.staticTexts[caption].firstMatch.waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-own-post-media-viewer")
            app.terminate()
        }
    }
}
