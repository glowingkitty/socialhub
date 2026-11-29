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
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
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
            XCTAssertFalse(pin.exists)
            let ownTile = app.buttons["post-tile-my-workbench-update"]
            let next = app.buttons["post-tile-craft-night"]
            XCTAssertTrue(ownTile.waitForExistence(timeout: 5))
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertEqual(ownTile.frame.width, next.frame.width, accuracy: 1)
            XCTAssertLessThan(ownTile.frame.minX, next.frame.minX)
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

    func testWidePostActionsShareAndMapTimes() {
        continueAfterFailure = false
        let post = "my-workbench-update"
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let actions = element(app, "post-actions-\(post)")
            XCTAssertTrue(actions.waitForExistence(timeout: 5))
            XCTAssertEqual(actions.buttons.count, 3)
            snapshot(window, "mac-\(appearance)-posts-actions")
            app.buttons["share-\(post)"].click()
            // Your own met post: the link (with its key) and QR code at once, in one tap.
            XCTAssertTrue(element(app, "post-share-link").waitForExistence(timeout: 5))
            XCTAssertTrue(app.images["post-share-qr"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["post-share-new"].exists)
            app.buttons["post-share-recipient-christopher"].click()
            app.buttons["post-share-recipient-makers"].click()
            XCTAssertTrue(app.buttons["post-share-send"].isEnabled)
            snapshot(window, "mac-\(appearance)-posts-share")
            app.buttons["share-\(post)"].click()
            XCTAssertTrue(element(app, "post-share-link").waitForNonExistence(timeout: 5))
            app.buttons["open-filter"].click()
            let search = app.textFields["search-posts"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.click()
            search.typeText("labelled the spare tools")
            app.buttons["show-results"].click()
            app.buttons["toggle-map"].click()
            let pin = app.buttons["map-pin-\(post)"]
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertFalse((pin.value as? String ?? "").isEmpty)
            snapshot(window, "mac-\(appearance)-posts-map-times")
            app.terminate()
        }
    }

    /// Who can see a post and share links on the Mac (web posts-sharing.spec.ts): the audience
    /// dialog, the share link with its QR code and the link viewer (a sheet on macOS).
    func testWideAudienceShareLinkAndViewer() {
        continueAfterFailure = false
        let post = "my-workbench-update"
        for appearance in ["light", "dark"] {
            let persistence = UUID().uuidString
            let app = launch(appearance, extra: ["-SHPostPersistence", persistence])
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            app.buttons["post-options-\(post)"].click()
            XCTAssertTrue(app.buttons["post-menu-audience"].waitForExistence(timeout: 5))
            app.buttons["post-menu-audience"].click()
            XCTAssertTrue(element(app, "post-audience-dialog").waitForExistence(timeout: 5))
            app.buttons["post-audience-close"].click()
            XCTAssertTrue(element(app, "post-audience-note").waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-post-audience-dialog")
            app.buttons["post-audience-cancel"].click()
            XCTAssertTrue(element(app, "post-audience-dialog").waitForNonExistence(timeout: 5))

            // One tap: the link and QR code at once, the one-time warning beside them.
            app.buttons["share-\(post)"].click()
            let field = element(app, "post-share-link")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertTrue(app.images["post-share-qr"].waitForExistence(timeout: 5))
            XCTAssertTrue(element(app, "post-share-warning").waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["post-share-new"].exists)
            snapshot(window, "mac-\(appearance)-post-share-one-tap-warning")
            app.buttons["post-share-warning-ok"].click()
            XCTAssertTrue(element(app, "post-share-warning").waitForNonExistence(timeout: 5))
            XCTAssertTrue(element(app, "post-share-active").exists)
            snapshot(window, "mac-\(appearance)-post-share-link-active")
            let link = field.value as? String ?? ""
            XCTAssertTrue(link.contains("/s/demo_my-workbench-update") && link.contains("#k="), link)
            app.terminate()

            let viewer = launch(appearance, extra: ["-SHPostPersistence", persistence, "-SHOpenURL", link])
            // The author's profile opens with the shared post pinned at the top (web shared-visit.ts).
            let screen = element(viewer, "shared-visit")
            XCTAssertTrue(screen.waitForExistence(timeout: 10))
            XCTAssertTrue(viewer.staticTexts["Shared with you via link"].waitForExistence(timeout: 5))
            XCTAssertFalse(screen.buttons["like-\(post)"].exists)
            XCTAssertFalse(screen.buttons["post-options-\(post)"].exists)
            XCTAssertTrue(element(viewer, "own-profile").exists || element(viewer, "person-profile").exists)
            snapshot(viewer.windows.firstMatch, "mac-\(appearance)-shared-post-view")
            viewer.terminate()
        }
    }

    /// Post places and older own posts on the Mac (web posts-place.spec.ts): the place opens the
    /// Posts map close up with that post's pin highlighted; "Show my older posts" opens the own
    /// profile at the post after the latest one, whose place opens the profile's own map.
    func testWidePostPlaceMapFocusAndOlderOwnPosts() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let older = app.buttons["older-own-posts"]
            XCTAssertTrue(older.waitForExistence(timeout: 5))
            XCTAssertEqual(older.label, "Show my older posts")
            snapshot(window, "mac-\(appearance)-posts-older-own-link")

            let place = app.buttons["post-location-craft-night"]
            for _ in 0..<8 where !(place.exists && place.isHittable) { window.scroll(byDeltaX: 0, deltaY: -300) }
            XCTAssertEqual(place.label, "Show xHain Hack & Makespace on the map")
            place.click()
            let pin = app.buttons["map-pin-craft-night"]
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertTrue(pin.isSelected)
            let map = element(app, "posts-map")
            XCTAssertLessThan(abs(pin.frame.midX - map.frame.midX), map.frame.width * 0.25)
            XCTAssertLessThan(abs(pin.frame.midY - map.frame.midY), map.frame.height * 0.3)
            snapshot(window, "mac-\(appearance)-post-place-map-focus")
            app.buttons["toggle-map"].click()
            XCTAssertTrue(map.waitForNonExistence(timeout: 5))

            older.click()
            XCTAssertTrue(element(app, "post-demo-post-balcony-morning").waitForExistence(timeout: 5))
            XCTAssertFalse(element(app, "comment-input-demo-post-balcony-morning").exists)

            // The older post's place opens the own profile's map (not the Posts map), its pin
            // highlighted with the excerpt; hiding the map brings the post back.
            app.buttons["post-location-demo-post-balcony-morning"].click()
            let profileMap = element(app, "profile-posts-map")
            XCTAssertTrue(profileMap.waitForExistence(timeout: 5))
            let ownPin = app.buttons["map-pin-demo-post-balcony-morning"]
            XCTAssertTrue(ownPin.waitForExistence(timeout: 5))
            XCTAssertTrue(ownPin.isSelected)
            XCTAssertTrue(element(app, "focused-post-tip").label.contains("balcony seedlings"))
            snapshot(window, "mac-\(appearance)-post-place-profile-map")
            app.buttons.matching(identifier: "toggle-map").firstMatch.click()
            XCTAssertTrue(profileMap.waitForNonExistence(timeout: 5))
            XCTAssertTrue(element(app, "post-demo-post-balcony-morning").waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    /// "Hide AI-generated media" on the Mac (web posts-ai-filter.spec.ts): the switch in the Posts
    /// filter hides Lena's AI-labelled post with the count line; the pinned latest own post with AI
    /// media is collapsed; "Show them" brings the posts back.
    func testWideAiMediaFilter() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance, extra: ["-SHPostsPreview", "aiFilterPinned"])
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            XCTAssertTrue(element(app, "pinned-collapsed").waitForExistence(timeout: 5))
            XCTAssertEqual(element(app, "ai-hidden-note").label, "3 posts with AI media hidden")
            XCTAssertTrue(app.buttons.matching(identifier: "open-filter").firstMatch.isSelected)
            snapshot(window, "mac-\(appearance)-posts-ai-filter-pinned")
            app.buttons.matching(identifier: "open-filter").firstMatch.click()
            let toggle = element(app, "hide-ai-media")
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            XCTAssertTrue(toggle.isSelected)
            app.buttons["show-results"].click()
            element(app, "ai-hidden-show").click()
            XCTAssertTrue(element(app, "ai-hidden-note").waitForNonExistence(timeout: 5))
            XCTAssertFalse(element(app, "pinned-collapsed").exists)
            app.terminate()
        }
    }
}
