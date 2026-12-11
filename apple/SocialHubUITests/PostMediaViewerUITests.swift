// Tests for the fullscreen media viewer. Run via apple/scripts/mac-check.sh on Marco's Mac.
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx, viewer-gestures.ts;
// frontend/tests/flows/viewer-one-axis.spec.ts (one swipe axis, persistent hidden controls, chevrons).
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

        // The expand button exists only when two lines cut the caption (a phone; a wide iPad may fit it).
        if caption.waitForExistence(timeout: 2) {
            caption.tap()
            waitFor(element(app, "media-caption-expanded"))
            XCTAssertEqual(caption.label, "Collapse caption")
            caption.tap()
            XCTAssertTrue(element(app, "media-caption-expanded").waitForNonExistence(timeout: 4))
        }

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
        point(stage, y: 0.7).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.3))
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "printing table")).firstMatch)
        point(stage, y: 0.25).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.65))
        waitFor(app.buttons["media-next"])
        XCTAssertTrue(viewer.exists)
        stage.pinch(withScale: 0.55, velocity: -1)
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
    }

    func testVideoOffersOnDeviceSubtitles() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] == "none")
        let app = launch(section: "posts", media: "full")
        openMedia(video, in: app)
        let subtitles = app.buttons["post-subtitle-toggle"]
        waitFor(subtitles)
        XCTAssertEqual(subtitles.label, "Show subtitles")
        snapshot(app, "\(device)-light-post-spoken-subtitles")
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

    /// Marco, 5 Dec 2026: opening a video plays it at once with sound (web PostMediaViewer), and
    /// moving to another video plays that one. The play state is "playing" (button "Pause video")
    /// right after opening, before the item is ready (optimistic), and time then advances.
    func testViewerAutoplaysOnOpenAndAfterSwipe() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] == "none")
        let app = launch(section: "posts", media: "full")
        openMedia(video, in: app)
        let playback = app.buttons["media-playback"]
        let stage = element(app, "media-stage")
        waitFor(playback)
        XCTAssertEqual(playback.label, "Pause video", "The viewer did not start playing on open")
        XCTAssertEqual(app.buttons["media-mute"].label, "Mute video", "The viewer opened muted")
        let progress = element(app, "media-current-time")
        expectation(for: NSPredicate(format: "label != %@", "0:00"), evaluatedWith: progress)
        waitForExpectations(timeout: 6)

        // Away from the video and back: it plays again without a tap.
        let opened = currentItem(app)
        swipeNext(stage)
        expectItem(app, "!=", opened)
        swipePrevious(stage)
        expectItem(app, "==", opened)
        waitFor(playback)
        XCTAssertEqual(playback.label, "Pause video", "The video did not play after swiping back to it")

        // On to the next video post in the feed: it plays too.
        var foundNext = false
        for _ in 0..<8 {
            let before = currentItem(app)
            swipeNext(stage)
            expectItem(app, "!=", before)
            guard currentItem(app) != opened else { continue }
            if playback.waitForExistence(timeout: 1.5) {
                foundNext = true
                break
            }
        }
        XCTAssertTrue(foundNext, "No second video post found within eight items")
        guard foundNext else { return }
        XCTAssertEqual(playback.label, "Pause video", "The next video did not start playing after the swipe")
        expectation(for: NSPredicate(format: "label != %@", "0:00"), evaluatedWith: progress)
        waitForExpectations(timeout: 6)
    }

    // MARK: One swipe axis, persistent hidden controls, chevrons (web b0f50f1)

    /// The current item, read from the stage's media (its alt text), which stays readable while the controls are hidden.
    private func currentItem(_ app: XCUIApplication) -> String {
        let ids = ["post-image", "post-video", "demo-video-placeholder"]
        let media = element(app, "media-stage").descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ids)).firstMatch
        return media.exists ? media.label : ""
    }

    private func expectItem(_ app: XCUIApplication, _ condition: String, _ value: String, timeout: TimeInterval = 5,
                            file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let current = currentItem(app)
            if condition == "==" ? current == value : (current != value && !current.isEmpty) { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("Item \(currentItem(app)) \(condition == "==" ? "is not" : "is still") \(value)", file: file, line: line)
    }

    private func swipeNext(_ stage: XCUIElement) {
        point(stage, y: 0.7).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.32))
    }

    private func swipePrevious(_ stage: XCUIElement) {
        point(stage, y: 0.32).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.7))
    }

    /// Real motion (no -SHReduceMotion): left stays on the item, up and down browse, right closes.
    func testOnlyVerticalSwipesMoveBetweenItems() {
        let app = launch(section: "posts", reduceMotion: false)
        openMedia("craft-night", in: app)
        let stage = element(app, "media-stage")
        waitFor(stage)
        let first = currentItem(app)
        XCTAssertFalse(first.isEmpty)
        point(stage, x: 0.85).press(forDuration: 0.05, thenDragTo: point(stage, x: 0.15))
        expectItem(app, "==", first, timeout: 1.5)
        XCTAssertTrue(element(app, "media-viewer").exists)

        swipeNext(stage)
        expectItem(app, "!=", first)
        XCTAssertTrue(element(app, "media-viewer").exists)
        snapshot(app, "\(device)-light-post-viewer-next")
        let next = currentItem(app)
        swipeNext(stage)
        expectItem(app, "!=", next)
        XCTAssertTrue(element(app, "media-viewer").exists)
        swipePrevious(stage)
        expectItem(app, "==", next)
        swipePrevious(stage)
        expectItem(app, "==", first)
        XCTAssertTrue(element(app, "media-viewer").exists, "Swipe down with a previous item moves back, it does not close")
        point(stage, x: 0.15).press(forDuration: 0.05, thenDragTo: point(stage, x: 0.85))
        XCTAssertTrue(element(app, "media-viewer").waitForNonExistence(timeout: 5))
    }

    func testFullscreenLikeAndUnlike() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", reduceMotion: false)
            openMedia(photo, in: app)
            let heart = app.buttons["media-like"]
            waitFor(heart)
            if heart.label == "Unlike post" { heart.tap() }
            let count = heart.value as? String
            heart.tap()
            XCTAssertEqual(heart.label, "Unlike post")
            XCTAssertNotEqual(heart.value as? String, count)
            snapshot(app, "\(device)-\(appearance)-viewer-liked")
            heart.tap()
            XCTAssertEqual(heart.label, "Like post")
            XCTAssertEqual(heart.value as? String, count)
            app.terminate()
        }
    }

    /// Hiding the controls by tap lasts across items until the next tap; the chevrons hide with them.
    func testHiddenControlsStayHiddenAcrossItemsUntilTap() {
        let app = launch(section: "posts", reduceMotion: false)
        openMedia(photo, in: app)
        let stage = element(app, "media-stage")
        let close = app.buttons["close-media"]
        let next = app.buttons["media-next"]
        waitFor(next)
        point(stage, y: 0.4).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        XCTAssertFalse(next.exists)
        XCTAssertFalse(app.buttons["media-previous"].exists)

        let first = currentItem(app)
        swipeNext(stage)
        expectItem(app, "!=", first)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(close.exists, "Controls came back after moving to the next item")
        XCTAssertFalse(app.buttons["media-like"].exists)
        XCTAssertFalse(app.buttons["media-previous"].exists)
        let second = currentItem(app)
        swipeNext(stage)
        expectItem(app, "!=", second)
        swipePrevious(stage)
        expectItem(app, "==", second)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(close.exists)

        point(stage, y: 0.4).tap()
        waitFor(close)
        waitFor(app.buttons["media-previous"])
        waitFor(app.buttons["media-next"])
    }

    /// Up and down are chevrons with their labels, 44pt targets, and move one item.
    func testChevronsHaveLabelsTargetsAndMoveOneItem() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let next = app.buttons["media-next"]
        let previous = app.buttons["media-previous"]
        waitFor(next)
        XCTAssertEqual(next.label, "Next media")
        XCTAssertGreaterThanOrEqual(next.frame.width, 44)
        XCTAssertGreaterThanOrEqual(next.frame.height, 44)
        let first = currentItem(app)
        next.tap()
        expectItem(app, "!=", first)
        waitFor(previous)
        XCTAssertEqual(previous.label, "Previous media")
        XCTAssertGreaterThanOrEqual(previous.frame.width, 44)
        previous.tap()
        expectItem(app, "==", first)
    }

    /// Reduce Motion (-SHReduceMotion, the default launch): moving is instant, no slide, and the
    /// hidden state still persists across items.
    func testReduceMotionMovesInstantlyAndKeepsControlsHidden() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let stage = element(app, "media-stage")
        let close = app.buttons["close-media"]
        waitFor(stage)
        point(stage, y: 0.4).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        let first = currentItem(app)
        point(stage, x: 0.85).press(forDuration: 0.05, thenDragTo: point(stage, x: 0.15))
        expectItem(app, "==", first, timeout: 1)
        swipeNext(stage)
        expectItem(app, "!=", first, timeout: 1)
        XCTAssertFalse(close.exists)
        point(stage, y: 0.4).tap()
        waitFor(close)
    }

    func testMediaViewerScreenshots() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] == "none")
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", media: "full")
            openMedia(photo, in: app)
            let stage = element(app, "media-stage")
            snapshot(app, "\(device)-\(appearance)-post-image-viewer")
            app.buttons["media-next"].tap()
            waitFor(app.buttons["media-previous"])
            if app.buttons["media-playback"].waitForExistence(timeout: 3), app.buttons["media-playback"].label == "Pause video" {
                app.buttons["media-playback"].tap()
            }
            snapshot(app, "\(device)-\(appearance)-post-viewer-chevrons")
            app.buttons["media-previous"].tap()
            waitFor(app.buttons["media-next"])
            point(stage).tap()
            XCTAssertTrue(app.buttons["close-media"].waitForNonExistence(timeout: 4))
            snapshot(app, "\(device)-\(appearance)-post-image-viewer-focus")
            point(stage).tap()
            waitFor(app.buttons["close-media"])
            if app.buttons["media-caption-toggle"].waitForExistence(timeout: 2) {
                app.buttons["media-caption-toggle"].tap()
                waitFor(element(app, "media-caption-expanded"))
                snapshot(app, "\(device)-\(appearance)-post-image-caption")
            }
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
