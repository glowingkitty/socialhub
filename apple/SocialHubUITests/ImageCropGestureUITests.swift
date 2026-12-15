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
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light"] + arguments
        app.launch()
        #if os(macOS)
        app.activate()
        if !app.windows.firstMatch.exists {
            app.typeKey("n", modifierFlags: .command)
        }
        let window = app.windows.firstMatch
        guard window.waitForExistence(timeout: 10) else {
            print(app.debugDescription)
            XCTFail("Photo editor window did not open")
            return app
        }
        #endif
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let result = app.descendants(matching: .any)[id].firstMatch
        guard result.waitForExistence(timeout: 10) else {
            print(app.debugDescription)
            XCTFail("Missing crop test element: \(id)")
            return result
        }
        return result
    }

    func testDoubleTapAndDragMoveTheImageInsideTheFixedFrame() {
        let app = launch(["-SHPhotoEditorPreview"])
        let originalSize = "1200 by 900 pixels"
        let zoomedSize = "600 by 450 pixels"
        #if os(macOS)
        let device = "mac"
        #else
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
        let screenshotName = "\(device)-light-photo-editor-zoomed"
        _ = element(app, "photo-editor")
        _ = element(app, "photo-editor-preview")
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
    func testPinchInsideProfileSheetChangesZoomWithoutMovingTheStage() throws {
        let app = launch(["-SHSection", "posts", "-SHProfileImagePreview", "cropping"])
        let stage = element(app, "profile-crop-picture")
        let frame = stage.frame
        XCTAssertEqual(stage.value as? String, "100 %")
        stage.pinch(withScale: 1.65, velocity: 1)
        let zoomed = try XCTUnwrap(zoomPercent(stage))
        XCTAssertGreaterThan(zoomed, 100)
        XCTAssertEqual(stage.frame, frame)
        // Keep both starting touch points within the photo stage on the smallest simulator.
        stage.pinch(withScale: 0.8, velocity: -0.5)
        let reduced = try XCTUnwrap(zoomPercent(stage))
        XCTAssertLessThan(reduced, zoomed)
        XCTAssertGreaterThanOrEqual(reduced, 100)
        XCTAssertEqual(stage.frame, frame)
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertEqual(stage.value as? String, "100 %")
        XCTAssertEqual(stage.frame, frame)
    }

    private func zoomPercent(_ stage: XCUIElement) -> Int? {
        guard let value = stage.value as? String else { return nil }
        return Int(value.prefix(while: \.isNumber))
    }
    #endif
}
