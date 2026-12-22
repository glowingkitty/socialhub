// Web counterparts: posts-discovery.spec.ts, posts-local-media.spec.ts and Apple reference states.
import XCTest

final class PostsDiscoveryUITests: SocialHubUITestCase {
    private func element(_ root: XCUIElement, _ id: String) -> XCUIElement {
        root.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func submit(_ root: XCUIElement, _ text: String) {
        let field = element(root, "post-text-input")
        waitFor(field)
        typeText(into: field, text)
        root.buttons["share-post"].firstMatch.tap()
    }

    func testDiscoveryComposerAndOwnPostRoutes() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let pin = element(app, "latest-own-post")
            let field = element(app, "post-text-input")
            waitFor(pin)
            waitFor(field)
            // "Your latest post" (owner, 5 Dec 2026): the heading, then a compact row, no card and
            // no stray comment link (LatestOwnPostUITests covers the row in detail).
            XCTAssertTrue(element(app, "latest-own-heading").exists)
            XCTAssertTrue(latestRow(app, containing: "labelled the spare tools").exists)
            XCTAssertFalse(element(app, "post-my-workbench-update").exists)
            XCTAssertFalse(element(app, "post-comment-notice").exists)
            XCTAssertFalse(app.buttons["older-own-posts"].exists)
            XCTAssertFalse(app.staticTexts["Your posts"].exists)
            XCTAssertFalse(element(app, "post-my-community-note").exists)
            XCTAssertFalse(element(app, "post-demo-post-balcony-morning").exists)
            XCTAssertFalse(app.buttons["share-post"].exists)
            XCTAssertTrue(app.buttons["post-more"].exists)
            XCTAssertTrue(app.buttons["post-location"].exists)
            XCTAssertTrue(app.buttons["post-audience"].exists)
            XCTAssertFalse(app.buttons["post-options"].exists)
            snapshot(app, "\(device)-\(appearance)-posts-composer")

            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "posts-grid"))
            XCTAssertFalse(pin.exists)
            // One row of own media posts; the text-only latest post is not a tile.
            waitFor(element(app, "latest-own-grid"))
            XCTAssertFalse(app.buttons["post-tile-my-workbench-update"].exists)
            assertOwnGridRow(app)
            snapshot(app, "\(device)-\(appearance)-posts-pinned-grid")
            app.buttons["toggle-grid"].tap()

            app.buttons["add-fab"].tap()
            let sheet = element(app, "post-create-sheet")
            waitFor(sheet)
            let fromPosts = "I’ll bring a spare lamp to the repair meetup."
            submit(sheet, fromPosts)
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            waitFor(latestRow(app, containing: fromPosts))
            XCTAssertFalse(element(app, "own-profile").exists)
            XCTAssertFalse(latestRow(app, containing: "labelled the spare tools").exists)
            snapshot(app, "\(device)-\(appearance)-own-post-published")

            app.buttons["my-profile"].tap()
            let profile = element(app, "own-profile")
            waitFor(profile)
            app.buttons["profile-post-add"].tap()
            let ownField = element(profile, "post-text-input")
            waitFor(ownField)
            expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: ownField)
            waitForExpectations(timeout: 5)
            snapshot(app, "\(device)-\(appearance)-own-posts-composer")
            let fromProfile = "Posted from my profile."
            submit(profile, fromProfile)
            waitFor(profile.staticTexts[fromProfile])
            waitFor(profile.staticTexts[fromPosts])
            XCTAssertLessThan(profile.staticTexts[fromProfile].frame.minY, profile.staticTexts[fromPosts].frame.minY)
            XCTAssertTrue(element(profile, "profile-posts-list").exists)
            snapshot(app, "\(device)-\(appearance)-own-profile-post-published")
            app.buttons["profile-back"].tap()
            let row = latestRow(app, containing: fromProfile)
            waitFor(row)
            XCTAssertFalse(latestRow(app, containing: fromPosts).exists)

            // A text-only latest post opens on its own with its comments, over the feed.
            row.tap()
            let dialog = element(app, "post-dialog")
            waitFor(dialog)
            waitFor(dialog.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'comment-input-'")).firstMatch)
            snapshot(app, "\(device)-\(appearance)-own-post-comments")
            dialog.buttons["Close post"].firstMatch.tap()
            XCTAssertFalse(dialog.waitForExistence(timeout: 1))
            XCTAssertTrue(row.isHittable)
            app.terminate()
        }
    }

    func testColdOwnPostLinkAndOtherProfilesHaveNoComposer() {
        let app = launch(extra: ["-SHOpenURL", "socialhub://profile/own/posts/my-workbench-update"])
        waitFor(element(app, "post-my-workbench-update"))
        waitFor(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'bring my lamp'")).firstMatch)
        app.buttons["profile-back"].tap()
        waitFor(app.buttons["tab-people"])
        app.buttons["tab-people"].tap()
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        let profile = element(app, "person-profile")
        waitFor(profile)
        XCTAssertFalse(element(profile, "post-composer").exists)
        XCTAssertFalse(app.buttons["profile-post-add"].exists)
    }

    func testPostsWithNoOwnHistoryHaveNoPin() {
        let app = launch(section: "posts", extra: ["-SHNoOwnPosts"])
        waitFor(element(app, "posts-list"))
        XCTAssertFalse(element(app, "latest-own-post").exists)
        waitFor(app.buttons["like-craft-night"])
    }

    func testLocalPhotoPreviewGridViewerAndReset() {
        continueAfterFailure = false
        let caption = "A colour study from my sketchbook."
        for appearance in ["light", "dark"] {
            let storage = ["-SHPostPersistence", UUID().uuidString, "-SHTestPostPhoto"]
            let app = launch(appearance: appearance, section: "posts", extra: storage)
            app.buttons["post-more"].firstMatch.tap()
            let attachment = app.buttons["post-add-media"].firstMatch
            waitFor(attachment)
            app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
            waitFor(element(app, "post-media-preview"))
            XCTAssertTrue(app.buttons["share-post"].isEnabled)
            app.buttons["Remove photo"].tap()
            XCTAssertFalse(app.buttons["share-post"].exists)
            app.buttons["post-more"].firstMatch.tap()
            waitFor(attachment)
            app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
            waitFor(element(app, "post-media-preview"))
            snapshot(app, "\(device)-\(appearance)-posts-composer-attachment")
            submit(app, caption)
            waitFor(latestRow(app, containing: caption))
            app.terminate()

            let reopened = launch(appearance: appearance, section: "posts", extra: storage)
            waitFor(latestRow(reopened, containing: caption))
            reopened.buttons["my-profile"].tap()
            let profile = element(reopened, "own-profile")
            waitFor(profile)
            reopened.buttons["toggle-grid"].firstMatch.tap()
            let tile = profile.buttons["Open photo post: " + caption]
            waitFor(tile)
            if !tile.isHittable { profile.swipeUp() }
            snapshot(reopened, "\(device)-\(appearance)-own-post-media-grid")
            tile.tap()
            let viewer = element(reopened, "media-viewer")
            waitFor(viewer)
            waitFor(element(viewer, "post-image"))
            waitFor(viewer.staticTexts[caption].firstMatch)
            snapshot(reopened, "\(device)-\(appearance)-own-post-media-viewer")
            reopened.buttons["close-media"].tap()
            reopened.buttons["profile-back"].tap()
            reopened.buttons["open-menu"].tap()
            tapMenuItem(reopened, "Reset demo data")
            waitFor(latestRow(reopened, containing: "labelled the spare tools"))
            XCTAssertFalse(latestRow(reopened, containing: caption).exists)
            reopened.terminate()
        }
    }

    #if os(iOS)
    /// + → Photo opens the real system photo picker; the chosen library photo attaches and the
    /// post publishes with it (TestFlight build 13: the picker never opened, owner 22 Dec 2026).
    func testSystemPhotoPickerAttachesAndPublishesAPhoto() {
        continueAfterFailure = false
        let caption = "Straight from the photo library."
        let app = launch(section: "posts", extra: ["-SHPostPersistence", UUID().uuidString])
        app.buttons["post-more"].firstMatch.tap()
        let photo = app.buttons["post-add-photo"].firstMatch
        waitFor(photo)
        photo.tap()
        // PHPicker runs out of process; the simulator's library has the stock sample photos.
        let image = app.scrollViews.otherElements.images.firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 15), "the system photo picker opens: \(app.debugDescription)")
        image.tap()
        let add = app.buttons["Add"].firstMatch
        if add.waitForExistence(timeout: 3) { add.tap() }
        waitFor(element(app, "post-media-preview"))
        submit(app, caption)
        waitFor(latestRow(app, containing: caption))
        app.buttons["my-profile"].tap()
        let profile = element(app, "own-profile")
        waitFor(profile)
        app.buttons["toggle-grid"].firstMatch.tap()
        waitFor(profile.buttons["Open photo post: " + caption])
    }
    #endif

    func testLocalVideoPosterDurationAndPlayback() {
        let caption = "A video saved on this device."
        let app = launch(section: "posts", extra: ["-SHTestPostVideo"])
        app.buttons["post-more"].firstMatch.tap()
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(element(app, "post-media-preview"))
        submit(app, caption)
        waitFor(latestRow(app, containing: caption))
        app.buttons["my-profile"].tap()
        let profile = element(app, "own-profile")
        waitFor(profile)
        app.buttons["toggle-grid"].firstMatch.tap()
        let tile = profile.buttons["Open video post: " + caption]
        waitFor(tile)
        XCTAssertEqual(tile.value as? String, "0:01")
        tile.tap()
        let play = app.buttons["media-playback"]
        waitFor(play)
        XCTAssertEqual(play.label, "Play video")
        play.tap()
        waitFor(element(app, "post-video"))
        XCTAssertTrue(element(app, "media-viewer").staticTexts[caption].exists)
    }
}
