// Web counterparts: drawing.spec.ts and the drawing states in apple-reference.mjs.
import XCTest

final class DrawingUITests: SocialHubUITestCase {
    private func canvas(_ app: XCUIApplication) -> XCUIElement {
        // The sketch sheet can propagate its identifier to the hosted UIKit view.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "drawing-canvas", "Drawing canvas"
        )).firstMatch
    }

    private func paperCoordinate(_ board: XCUIElement, x: CGFloat, y: CGFloat) -> XCUICoordinate {
        let frame = board.frame
        let width = min(frame.width, frame.height * 4 / 3)
        let height = width * 3 / 4
        return board.coordinate(withNormalizedOffset: CGVector(
            dx: 0.5 + (x - 0.5) * width / frame.width,
            dy: 0.5 + (y - 0.5) * height / frame.height
        ))
    }

    func testMultipleSketchesOnOnePost() {
        let app = launch(section: "posts")
        let sketch = app.buttons["post-add-sketch"]
        let more = app.buttons["post-more"]
        waitFor(more)
        for index in 0..<2 {
            more.tap()
            waitFor(sketch)
            sketch.tap()
            waitFor(canvas(app))
            XCTAssertTrue(app.buttons["Shape correction"].isSelected)
            let start = paperCoordinate(canvas(app), x: 0.2, y: 0.3)
            let end = paperCoordinate(canvas(app), x: 0.75, y: 0.65)
            start.press(forDuration: 0.05, thenDragTo: end)
            waitFor(app.buttons["Add sketch"])
            XCTAssertTrue(app.buttons["Add sketch"].isEnabled)
            if app.buttons.matching(identifier: "post-media-open").count == 0 {
                snapshot(app, "\(device)-light-post-sketch-editor")
            }
            app.buttons["Add sketch"].tap()
            waitFor(app.buttons.matching(identifier: "post-media-open").element(boundBy: index))
        }
        XCTAssertEqual(app.buttons.matching(identifier: "post-media-open").count, 2)
    }

    func testSeveralStrokesFitOnTheSameSketch() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        let notificationPrompt = app.buttons["notification-ask-not-now"]
        if notificationPrompt.exists { notificationPrompt.tap() }
        app.buttons["chat-add"].tap()
        let sketch = app.buttons["chat-add-sketch"]
        waitFor(sketch)
        XCTAssertTrue(sketch.isEnabled, "The fixture chat should allow a sketch")
        sketch.tap()
        waitFor(app.buttons["Add sketch"])
        let board = canvas(app)
        waitFor(board)
        for (height, end) in [(0.23, 0.22), (0.45, 0.46), (0.73, 0.72)] {
            let start = paperCoordinate(board, x: 0.15, y: height)
            let finish = paperCoordinate(board, x: 0.82, y: end)
            start.press(forDuration: 0.05, thenDragTo: finish)
        }
        let add = app.buttons["Add sketch"]
        let undo = app.buttons["Undo drawing"]
        let redo = app.buttons["Redo drawing"]
        XCTAssertTrue(add.isEnabled)
        for _ in 0..<3 {
            XCTAssertTrue(undo.isEnabled, "Each stroke should be an independent edit")
            undo.tap()
        }
        XCTAssertFalse(add.isEnabled, "Three undos should leave a blank sketch")
        for _ in 0..<3 { redo.tap() }
        XCTAssertTrue(add.isEnabled)
        snapshot(app, "\(device)-light-sketch-multiple-strokes")
    }

    #if os(iOS)
    func testSketchPinchFitAndPenWidthPersistence() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        let notificationPrompt = app.buttons["notification-ask-not-now"]
        if notificationPrompt.exists { notificationPrompt.tap() }
        app.buttons["chat-add"].tap()
        let sketch = app.buttons["chat-add-sketch"]
        waitFor(sketch)
        sketch.tap()
        let board = canvas(app)
        waitFor(board)
        app.buttons["Thick pen"].tap()
        XCTAssertTrue(app.buttons["Thick pen"].isSelected)
        let start = paperCoordinate(board, x: 0.25, y: 0.35)
        let end = paperCoordinate(board, x: 0.75, y: 0.6)
        start.press(forDuration: 0.05, thenDragTo: end)
        let add = app.buttons["Add sketch"]
        XCTAssertTrue(add.isEnabled)

        let fit = app.buttons["drawing-fit"]
        let zoom = app.buttons["drawing-zoom-level"]
        board.pinch(withScale: 3, velocity: 3)
        waitFor(zoom)
        XCTAssertTrue(zoom.label.hasSuffix("%"))
        XCTAssertNotEqual(zoom.label, "100%")
        snapshot(app, "\(device)-light-sketch-zoom-pen-width")
        XCTAssertTrue(zoom.waitForNonExistence(timeout: 4))
        XCTAssertTrue(fit.exists)

        let top = board.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.1))
        let topEnd = board.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.15))
        top.press(forDuration: 0.05, thenDragTo: topEnd)
        app.buttons["Undo drawing"].tap()
        XCTAssertTrue(add.isEnabled, "The zoomed viewport accepted a stroke above the fitted paper")
        fit.tap()
        XCTAssertFalse(fit.exists)
        board.pinch(withScale: 1.5, velocity: 2)
        waitFor(zoom)
        zoom.tap()
        XCTAssertEqual(zoom.label, "100%")
        XCTAssertFalse(fit.exists)
        snapshot(app, "\(device)-light-sketch-zoom-reset")
        app.buttons["Undo drawing"].tap()
        XCTAssertFalse(add.isEnabled, "Pinching should leave only the original stroke in history")

        app.buttons["Cancel"].tap()
        app.buttons["chat-add"].tap()
        waitFor(sketch)
        sketch.tap()
        waitFor(app.buttons["Thick pen"])
        XCTAssertTrue(app.buttons["Thick pen"].isSelected)
        app.buttons["Medium pen"].tap()
    }
    #endif

    func testChatOffersSketch() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        let notificationPrompt = app.buttons["notification-ask-not-now"]
        if notificationPrompt.exists { notificationPrompt.tap() }
        app.buttons["chat-add"].tap()
        app.buttons["chat-add-sketch"].tap()
        waitFor(canvas(app))
        snapshot(app, "\(device)-light-chat-sketch-editor")
    }

    func testNewEventCoverUsesTheDrawingEditor() {
        let app = launch(section: "events", extra: ["-SHTestPostPhoto"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        // The cover is on the second page of the new event.
        let title = app.textFields["event-title"]
        waitFor(title)
        typeText(into: title, "Sketch evening")
        title.typeText("\n")
        let composer = app.scrollViews["item-composer-scroll"]
        let next = app.buttons["event-save"]
        for _ in 0..<8 where !next.isHittable { composer.swipeUp(velocity: .slow) }
        next.tap()
        let addMedia = app.buttons["item-media-add"]
        for _ in 0..<8 where !(addMedia.exists && addMedia.isHittable) { composer.swipeDown(velocity: .slow) }
        waitFor(addMedia)
        addMedia.tap()
        waitFor(app.buttons["item-media-edit"])
        app.buttons["item-media-edit"].tap()
        waitFor(canvas(app))
        snapshot(app, "\(device)-light-event-cover-drawing")
    }

    func testContactPhotoCanBeAnnotatedInTheCropEditor() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHTestContactCrop"])
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()
        waitFor(app.buttons["profile-draw"])
        app.buttons["profile-draw"].tap()
        waitFor(canvas(app))
        snapshot(app, "\(device)-light-contact-crop-drawing")
    }

    func testPrivateProfileCropStaysClean() {
        let privatePhoto = launch(extra: ["-SHProfileImagePreview", "cropping"])
        waitFor(privatePhoto.descendants(matching: .any)["profile-crop-editor-picture"])
        XCTAssertFalse(privatePhoto.buttons["profile-draw"].exists)
        privatePhoto.terminate()
        let publicPhoto = launch(extra: ["-SHProfileImagePreview", "publicCropping"])
        waitFor(publicPhoto.buttons["profile-draw"])
        publicPhoto.buttons["profile-draw"].tap()
        waitFor(canvas(publicPhoto))
        snapshot(publicPhoto, "\(device)-light-public-profile-drawing")
        publicPhoto.terminate()
        let background = launch(extra: ["-SHProfileBackgroundPreview", "cropping"])
        waitFor(background.buttons["profile-draw"])
        background.buttons["profile-draw"].tap()
        waitFor(canvas(background))
        snapshot(background, "\(device)-light-profile-background-drawing")
    }
}
