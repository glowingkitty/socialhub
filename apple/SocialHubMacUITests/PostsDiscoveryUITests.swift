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
        app.launchWithWindow()
        return app
    }

    /// The compact "Your latest post" row above the feed (owner, 5 Dec 2026) whose label has `text`.
    private func latestRow(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'latest-own-row' AND label CONTAINS %@", text)).firstMatch
    }

    /// Click the latest own post's row: a text-only post opens in the post dialog with comments.
    @discardableResult
    private func openLatestOwnPost(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let row = app.buttons["latest-own-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing latest own row", file: file, line: line)
        row.click()
        let dialog = element(app, "post-dialog")
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "The latest own post did not open", file: file, line: line)
        return dialog
    }

    private func closeLatestOwnPost(_ app: XCUIApplication) {
        let dialog = element(app, "post-dialog")
        dialog.buttons["Close post"].firstMatch.click()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 5))
    }

    func testWidePublishAndLatestOwnPost() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let pin = element(app, "latest-own-post")
            let field = element(app, "post-text-input")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertTrue(latestRow(app, containing: "labelled the spare tools").exists)
            XCTAssertFalse(element(app, "post-my-workbench-update").exists)
            XCTAssertFalse(element(app, "post-comment-notice").exists)
            XCTAssertFalse(app.buttons["older-own-posts"].exists)
            XCTAssertFalse(app.staticTexts["Your posts"].exists)
            XCTAssertFalse(element(app, "post-demo-post-balcony-morning").exists)
            XCTAssertFalse(app.buttons["share-post"].exists)
            snapshot(window, "mac-\(appearance)-posts-composer")

            app.buttons["toggle-grid"].click()
            XCTAssertTrue(element(app, "posts-grid").waitForExistence(timeout: 5))
            XCTAssertFalse(pin.exists)
            // One row of own media above the grid; own posts never again among the others'.
            let ownGrid = element(app, "latest-own-grid")
            XCTAssertTrue(ownGrid.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["post-tile-my-workbench-update"].exists)
            let ownTiles = ownGrid.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'post-tile-'")).allElementsBoundByIndex
            XCTAssertTrue((1...3).contains(ownTiles.count), "\(ownTiles.count) own tiles")
            let next = app.buttons["post-tile-craft-night"]
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            for tile in ownTiles {
                XCTAssertEqual(tile.frame.minY, ownTiles[0].frame.minY, accuracy: 1)
                XCTAssertEqual(tile.frame.width, next.frame.width, accuracy: 1)
                XCTAssertEqual(app.buttons.matching(identifier: tile.identifier).count, 1, tile.identifier)
            }
            XCTAssertGreaterThan(next.frame.minY, ownTiles[0].frame.maxY)
            snapshot(window, "mac-\(appearance)-posts-pinned-grid")
            app.buttons["toggle-grid"].click()

            let fromPosts = "I’ll bring a spare lamp to the repair meetup."
            app.buttons["add-fab"].click()
            let sheet = element(app, "post-create-sheet")
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            let sheetField = element(sheet, "post-text-input")
            sheetField.click()
            sheetField.typeText(fromPosts)
            sheet.buttons["share-post"].click()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            let pane = element(app, "context-pane")
            XCTAssertTrue(latestRow(app, containing: fromPosts).waitForExistence(timeout: 5))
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
            let row = latestRow(app, containing: fromProfile)
            XCTAssertTrue(row.waitForExistence(timeout: 5))

            // The row opens the post in place, with its comments; closing keeps the feed where it was.
            let before = row.frame
            let dialog = openLatestOwnPost(app)
            XCTAssertTrue(dialog.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'comment-input-'")).firstMatch.waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-own-post-comments")
            closeLatestOwnPost(app)
            XCTAssertEqual(row.frame.minY, before.minY, accuracy: 1)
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
            app.buttons["post-more"].click()
            app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
            XCTAssertTrue(element(app, "post-media-preview").waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-posts-composer-attachment")
            let field = element(app, "post-text-input")
            field.click()
            field.typeText(caption)
            app.buttons["share-post"].click()
            let row = latestRow(app, containing: caption)
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(element(row, "latest-own-thumb").exists)
            // A media post opens in the viewer, with its like button.
            row.click()
            let latestViewer = element(app, "media-viewer")
            XCTAssertTrue(latestViewer.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["media-like"].waitForExistence(timeout: 5))
            app.buttons["close-media"].click()
            XCTAssertTrue(latestViewer.waitForNonExistence(timeout: 5))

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
            openLatestOwnPost(app)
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
            closeLatestOwnPost(app)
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
            openLatestOwnPost(app)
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

    /// Post places on the Mac (web posts-place.spec.ts): the place opens the Posts map close up
    /// with that post's pin highlighted; an own post's place (on the own profile) opens the
    /// profile's own map. "Show my older posts" is gone (owner, 5 Dec 2026).
    func testWidePostPlaceMapFocusAndOwnProfileMap() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["latest-own-row"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["older-own-posts"].exists)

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
            app.terminate()

            // An older own post on the own profile: its place opens the own profile's map (not the
            // Posts map), its pin highlighted with the excerpt; hiding the map brings the post back.
            let own = launch(appearance, extra: ["-SHOpenURL", "socialhub://profile/own/posts/demo-post-balcony-morning"])
            let ownWindow = own.windows.firstMatch
            XCTAssertTrue(element(own, "post-demo-post-balcony-morning").waitForExistence(timeout: 10))
            XCTAssertFalse(element(own, "comment-input-demo-post-balcony-morning").exists)
            own.buttons["post-location-demo-post-balcony-morning"].click()
            let profileMap = element(own, "profile-posts-map")
            XCTAssertTrue(profileMap.waitForExistence(timeout: 5))
            let ownPin = own.buttons["map-pin-demo-post-balcony-morning"]
            XCTAssertTrue(ownPin.waitForExistence(timeout: 5))
            XCTAssertTrue(ownPin.isSelected)
            XCTAssertTrue(element(own, "focused-post-tip").label.contains("balcony seedlings"))
            snapshot(ownWindow, "mac-\(appearance)-post-place-profile-map")
            own.buttons.matching(identifier: "toggle-map").firstMatch.click()
            XCTAssertTrue(profileMap.waitForNonExistence(timeout: 5))
            XCTAssertTrue(element(own, "post-demo-post-balcony-morning").waitForExistence(timeout: 5))
            own.terminate()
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
