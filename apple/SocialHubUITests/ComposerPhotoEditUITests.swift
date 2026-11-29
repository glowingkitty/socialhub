// Composer media preview and editing (owner request, 29 Nov 2026): tapping an attachment opens
// the post viewer in draft mode (no likes, comments or author); a photo's Edit opens the photo
// editor (crop presets, Rotate 90°, Straighten, the four adjustments, six filters with a
// strength, Cancel, Reset, Done). The edited copy replaces the attachment before upload and the
// AI check; Reset restores the original. Named screenshots match the web reference states in
// frontend/scripts/apple-reference.mjs (photo-editor-default, photo-editor-edited).
//
// Web counterparts: frontend/tests/flows/posts-photo-edit.spec.ts,
// frontend/tests/components/composer-photo-edit.spec.ts, PhotoEditor.preview.ts.
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ComposerPhotoEditUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A synthetic photo attached in the composer, opened in the viewer.
    private func openAttachment(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["post-add-media"].tap()
        let open = app.buttons["post-media-open"]
        waitFor(open)
        XCTAssertEqual(open.label, "Open photo preview")
        open.tap()
        let viewer = element(app, "media-viewer")
        waitFor(viewer)
        return viewer
    }

    func testAPhotoPreviewedCroppedSquareAndMadeBlackAndWhiteIsPostedAsEdited() {
        let app = launch(section: "posts", extra: ["-SHTestPostPhoto"])
        waitFor(element(app, "post-composer"))
        let viewer = openAttachment(app)
        XCTAssertEqual(viewer.label, "Attachment preview")
        // Draft mode: no likes, comments, author or AI label.
        XCTAssertFalse(app.buttons["media-like"].exists)
        XCTAssertFalse(app.buttons["media-comments"].exists)
        XCTAssertFalse(app.buttons["media-view-post"].exists)

        app.buttons["media-edit"].tap()
        let editor = element(app, "photo-editor")
        waitFor(editor)
        waitFor(element(app, "photo-editor-preview"))
        XCTAssertFalse(app.buttons["photo-editor-reset"].isEnabled, "nothing to reset yet")
        let crop = element(app, "photo-editor-crop")
        waitFor(crop)
        XCTAssertEqual(crop.value as? String, "480 by 300 pixels")
        app.buttons["photo-editor-aspect-Square"].tap()
        XCTAssertTrue(app.buttons["photo-editor-aspect-Square"].isSelected)
        XCTAssertEqual(crop.value as? String, "300 by 300 pixels")
        XCTAssertTrue(app.buttons["photo-editor-reset"].isEnabled)
        app.buttons["photo-editor-tab-filters"].tap()
        app.buttons["photo-editor-filter-mono"].tap()
        XCTAssertTrue(app.buttons["photo-editor-filter-mono"].isSelected)
        waitFor(element(app, "photo-editor-slider-strength"))
        XCTAssertEqual(element(app, "photo-editor-slider-strength").value as? String, "100%")
        app.buttons["photo-editor-done"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 3))
        // The edit is applied on this device; the viewer then shows the square photo.
        XCTAssertTrue(element(app, "media-draft-status").waitForNonExistence(timeout: 10))
        let image = element(app, "post-image")
        waitFor(image)
        XCTAssertEqual(image.frame.width, image.frame.height, accuracy: 2)
        app.buttons["close-media"].tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 3))

        let field = element(app, "post-text-input")
        typeText(into: field, "Edited on this device")
        app.buttons["share-post"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Edited on this device'"))
            .firstMatch.waitForExistence(timeout: 10))
    }

    func testEditingAgainStartsFromTheOriginalWithTheSavedSettingsAndResetRestoresIt() {
        let app = launch(section: "posts", extra: ["-SHTestPostPhoto"])
        waitFor(element(app, "post-composer"))
        _ = openAttachment(app)
        app.buttons["media-edit"].tap()
        waitFor(element(app, "photo-editor"))
        app.buttons["photo-editor-rotate"].tap()
        XCTAssertEqual(element(app, "photo-editor-crop").value as? String, "300 by 480 pixels")
        app.buttons["photo-editor-tab-adjust"].tap()
        let brightness = element(app, "photo-editor-slider-brightness")
        waitFor(brightness)
        // Drag the track's thumb (custom slider) from the middle to the right.
        brightness.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.1, thenDragTo: brightness.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.8)))
        XCTAssertNotEqual(brightness.value as? String, "0")
        app.buttons["photo-editor-done"].tap()
        XCTAssertTrue(element(app, "photo-editor").waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(app, "media-draft-status").waitForNonExistence(timeout: 10))

        // Reopened: the saved settings on the original, so Reset is available.
        waitFor(app.buttons["media-edit"])
        app.buttons["media-edit"].tap()
        waitFor(element(app, "photo-editor"))
        XCTAssertEqual(element(app, "photo-editor-crop").value as? String, "300 by 480 pixels")
        XCTAssertTrue(app.buttons["photo-editor-reset"].isEnabled)
        app.buttons["photo-editor-reset"].tap()
        XCTAssertFalse(app.buttons["photo-editor-reset"].isEnabled)
        XCTAssertEqual(element(app, "photo-editor-crop").value as? String, "480 by 300 pixels")
        app.buttons["photo-editor-done"].tap()
        XCTAssertTrue(element(app, "media-draft-status").waitForNonExistence(timeout: 10))
        let image = element(app, "post-image")
        waitFor(image)
        XCTAssertGreaterThan(image.frame.width, image.frame.height, "the original landscape photo again")

        // Cancel keeps the attachment as it is.
        app.buttons["media-edit"].tap()
        waitFor(element(app, "photo-editor"))
        app.buttons["photo-editor-aspect-16:9"].tap()
        app.buttons["photo-editor-cancel"].tap()
        XCTAssertTrue(element(app, "photo-editor").waitForNonExistence(timeout: 3))
        XCTAssertFalse(element(app, "media-draft-status").exists)
    }

    /// Web PhotoEditor.preview.ts default and edited (re-editing with saved settings).
    func testPhotoEditorStatesMatchTheWebPreviews() {
        for (variant, name) in [("photoEditor", "photo-editor-default"), ("photoEditorEdited", "photo-editor-edited")] {
            for appearance in ["light", "dark"] {
                let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
                let editor = element(app, "photo-editor")
                waitFor(editor)
                waitFor(element(app, "photo-editor-preview"))
                if appearance == "light" {
                    XCTAssertTrue(app.buttons["photo-editor-tab-crop"].isSelected)
                    if variant == "photoEditorEdited" {
                        XCTAssertTrue(app.buttons["photo-editor-aspect-Square"].isSelected)
                        XCTAssertEqual(element(app, "photo-editor-slider-straighten").value as? String, "4°")
                        XCTAssertTrue(app.buttons["photo-editor-reset"].isEnabled)
                    } else {
                        XCTAssertTrue(app.buttons["photo-editor-aspect-Free"].isSelected)
                        XCTAssertFalse(app.buttons["photo-editor-reset"].isEnabled)
                    }
                }
                snapshot(app, "\(device)-\(appearance)-\(name)")
                app.terminate()
            }
        }
    }
}
