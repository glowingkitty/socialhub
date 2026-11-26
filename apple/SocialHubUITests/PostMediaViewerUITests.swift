// Tests for the fullscreen media viewer. Run via apple/scripts/mac-check.sh on Marco's Mac.
// Web counterpart: frontend/src/lib/components/PostMediaViewer.tsx.
import XCTest

final class PostMediaViewerUITests: SocialHubUITestCase {
    private let photo = "demo-post-folded-light"
    private let video = "demo-post-ink-in-motion"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func openMedia(_ id: String, in app: XCUIApplication) {
        let media = app.buttons["post-media-\(id)"]
        for _ in 0..<16 where !media.isHittable {
            point(app, y: 0.7).press(forDuration: 0.05, thenDragTo: point(app, y: 0.34))
        }
        waitFor(media)
        media.tap()
        waitFor(app.buttons["close-media"])
    }

    private func point(_ element: XCUIElement, x: CGFloat = 0.5, y: CGFloat = 0.45) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    func testPinchOpensMediaFromFeedAndGrid() {
        let app = launch(section: "posts")
        let preview = app.buttons["post-media-craft-night"]
        for _ in 0..<16 where !preview.isHittable { point(app, y: 0.7).press(forDuration: 0.05, thenDragTo: point(app, y: 0.34)) }
        XCTAssertTrue(preview.isHittable)
        guard preview.isHittable else { return }
        preview.pinch(withScale: 1.8, velocity: 1)
        let close = app.buttons["close-media"]
        waitFor(close)
        close.tap()

        revealControlsIfNeeded(app)
        app.buttons["toggle-grid"].tap()
        let tile = app.buttons["post-tile-studio-motion"]
        for _ in 0..<16 where !tile.isHittable { app.swipeUp() }
        XCTAssertTrue(tile.isHittable)
        guard tile.isHittable else { return }
        tile.pinch(withScale: 1.8, velocity: 1)
        waitFor(close)
        waitFor(app.buttons["media-playback"])
        element(app, "media-stage").pinch(withScale: 0.55, velocity: -1)
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    func testPhotoFocusCaptionZoomAndSwipe() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let viewer = element(app, "media-viewer")
        let stage = element(app, "media-stage")
        let close = app.buttons["close-media"]
        let caption = app.buttons["media-caption-toggle"]
        waitFor(stage)

        point(stage).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.buttons["media-like"].exists)
        XCTAssertFalse(element(app, "media-caption").exists)
        point(stage).tap()
        waitFor(close)

        caption.tap()
        waitFor(element(app, "media-caption-expanded"))
        XCTAssertEqual(caption.label, "Collapse caption")
        caption.tap()
        XCTAssertTrue(element(app, "media-caption-expanded").waitForNonExistence(timeout: 4))

        stage.pinch(withScale: 1.8, velocity: 1)
        expectation(for: NSPredicate(format: "value == %@", "Zoomed in"), evaluatedWith: stage)
        waitForExpectations(timeout: 4)
        point(stage, y: 0.3).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.65))
        XCTAssertTrue(viewer.exists)

        point(stage).doubleTap()
        expectation(for: NSPredicate(format: "value == %@", "Actual size"), evaluatedWith: stage)
        waitForExpectations(timeout: 4)
        point(stage).doubleTap()
        expectation(for: NSPredicate(format: "value == %@", "Zoomed in"), evaluatedWith: stage)
        waitForExpectations(timeout: 4)
        point(stage).doubleTap()
        expectation(for: NSPredicate(format: "value == %@", "Actual size"), evaluatedWith: stage)
        waitForExpectations(timeout: 4)
        point(stage, x: 0.77).press(forDuration: 0.05, thenDragTo: point(stage, x: 0.23))
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "printing table")).firstMatch)
        point(stage, y: 0.25).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.65))
        waitFor(app.buttons["media-next"])
        XCTAssertTrue(viewer.exists)
        stage.pinch(withScale: 0.55, velocity: -1)
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
    }

    func testVideoAutoplaysAndScrubs() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] == "none")
        let app = launch(section: "posts", media: "full")
        openMedia(video, in: app)
        let playback = app.buttons["media-playback"]
        let scrubber = element(app, "media-scrub")
        waitFor(playback)
        XCTAssertEqual(playback.label, "Pause video")
        let progress = element(app, "media-current-time")
        waitFor(progress)
        expectation(for: NSPredicate(format: "label != %@", "0:00"), evaluatedWith: progress)
        waitForExpectations(timeout: 6)
        playback.tap()
        XCTAssertEqual(playback.label, "Play video")

        point(scrubber, x: 0.22, y: 0.5).tap()
        let nearStart = scrubber.value as? String
        point(scrubber, x: 0.22, y: 0.5).press(forDuration: 0.05,
                                                thenDragTo: point(scrubber, x: 0.78, y: 0.5))
        XCTAssertNotEqual(scrubber.value as? String, nearStart)

        let mute = app.buttons["media-mute"]
        let oldMuteLabel = mute.label
        mute.tap()
        XCTAssertNotEqual(mute.label, oldMuteLabel)
        mute.tap()
        XCTAssertEqual(mute.label, oldMuteLabel)

        let stage = element(app, "media-stage")
        point(stage).doubleTap()
        waitFor(playback)
        playback.tap()
        XCTAssertEqual(playback.label, "Pause video")
        point(stage).tap()
        XCTAssertTrue(playback.waitForNonExistence(timeout: 5))
        XCTAssertFalse(scrubber.exists)
        point(stage).tap()
        waitFor(playback)
    }

    func testMediaViewerScreenshots() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] == "none")
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", media: "full")
            openMedia(photo, in: app)
            let stage = element(app, "media-stage")
            snapshot(app, "\(device)-\(appearance)-post-image-viewer")
            point(stage).tap()
            XCTAssertTrue(app.buttons["close-media"].waitForNonExistence(timeout: 4))
            snapshot(app, "\(device)-\(appearance)-post-image-viewer-focus")
            point(stage).tap()
            waitFor(app.buttons["close-media"])
            app.buttons["media-caption-toggle"].tap()
            waitFor(element(app, "media-caption-expanded"))
            snapshot(app, "\(device)-\(appearance)-post-image-caption")
            app.buttons["close-media"].tap()
            XCTAssertTrue(element(app, "media-viewer").waitForNonExistence(timeout: 5))

            openMedia(video, in: app)
            waitFor(element(app, "post-video"))
            let playback = app.buttons["media-playback"]
            if playback.label == "Pause video" { playback.tap() }
            point(element(app, "media-scrub"), x: 0.35, y: 0.5).tap()
            snapshot(app, "\(device)-\(appearance)-post-video-viewer")
            app.buttons["close-media"].tap()
            XCTAssertTrue(element(app, "media-viewer").waitForNonExistence(timeout: 5))

            revealControlsIfNeeded(app)
            app.buttons["toggle-grid"].tap()
            let tile = app.buttons["post-tile-\(photo)"]
            for _ in 0..<12 where !tile.isHittable { app.swipeDown() }
            waitFor(tile)
            tile.tap()
            waitFor(app.buttons["media-view-post"])
            snapshot(app, "\(device)-\(appearance)-post-grid-viewer")
            app.terminate()
        }
    }
}
