// Web counterparts: frontend/tests/components/crop-gestures.spec.ts and
// frontend/tests/components/composer-photo-edit.spec.ts.
import XCTest
#if os(iOS)
import UIKit
#endif

final class ImageCropGestureUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light",
                               "-ApplePersistenceIgnoreState", "YES"] + arguments
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let result = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), id)
        return result
    }

    func testDoubleTapAndDragMoveTheImageInsideTheFixedFrame() {
        #if os(macOS)
        let app = launch(["-SHSection", "posts", "-SHTestPostPhoto"])
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        element(app, "post-media-open").click()
        element(app, "media-edit").click()
        let originalSize = "480 by 300 pixels"
        let zoomedSize = "240 by 150 pixels"
        let screenshotName = "mac-light-photo-editor-attachment-zoomed"
        #else
        let app = launch(["-SHSection", "posts", "-SHComposerPreview", "photoEditor"])
        let originalSize = "1200 by 900 pixels"
        let zoomedSize = "600 by 450 pixels"
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let screenshotName = "\(device)-light-photo-editor-zoomed"
        #endif
        let crop = element(app, "photo-editor-crop")
        let frame = crop.frame
        XCTAssertEqual(crop.value as? String, originalSize)
        let center = crop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #if os(macOS)
        center.doubleClick()
        #else
        center.doubleTap()
        #endif
        XCTAssertEqual(crop.value as? String, zoomedSize)
        XCTAssertEqual(crop.frame, frame)

        let zoomed = app.screenshot()
        let attachment = XCTAttachment(screenshot: zoomed)
        attachment.name = screenshotName
        attachment.lifetime = .keepAlways
        add(attachment)

        let right = crop.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        #if os(macOS)
        center.click(forDuration: 0.1, thenDragTo: right)
        #else
        center.press(forDuration: 0.1, thenDragTo: right)
        #endif
        XCTAssertEqual(crop.frame, frame)
        XCTAssertEqual(crop.value as? String, zoomedSize)
        XCTAssertNotEqual(app.screenshot().pngRepresentation, zoomed.pngRepresentation)

        #if os(macOS)
        center.doubleClick()
        #else
        center.doubleTap()
        #endif
        XCTAssertEqual(crop.value as? String, originalSize)
        XCTAssertEqual(crop.frame, frame)
    }

    #if os(iOS)
    func testPinchInsideProfileSheetChangesZoomWithoutMovingTheStage() {
        let app = launch(["-SHSection", "posts", "-SHProfileImagePreview", "cropping"])
        let stage = element(app, "profile-crop-picture")
        let frame = stage.frame
        XCTAssertEqual(stage.value as? String, "100 %")
        stage.pinch(withScale: 1.65, velocity: 1)
        XCTAssertNotEqual(stage.value as? String, "100 %")
        XCTAssertEqual(stage.frame, frame)
        stage.pinch(withScale: 0.45, velocity: -1)
        XCTAssertEqual(stage.value as? String, "100 %")
        XCTAssertEqual(stage.frame, frame)
    }
    #endif
}
