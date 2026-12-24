// iPad (owner, 24 Dec 2026): the round buttons share the row of the centred tab bar and never cover
// each other; "Post details" is a bottom sheet only as tall as its content (also on iPhone); the
// profile picture reaches the top edge of the screen.
//
// Web counterpart: frontend/tests/flows/tablet-chrome.spec.ts
import XCTest

final class TabletChromeUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func pixel(_ image: UIImage, _ point: CGPoint) -> (red: Int, blue: Int) {
        guard let cg = image.cgImage,
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0) }
        let scale = CGFloat(cg.width) / image.size.width
        // Draws the image so that the wanted pixel lands on the one-pixel canvas (origin bottom left).
        context.draw(cg, in: CGRect(x: -(point.x * scale).rounded(), y: (point.y * scale).rounded() - CGFloat(cg.height - 1),
                                    width: CGFloat(cg.width), height: CGFloat(cg.height)))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0) }
        return (Int(bytes[0]), Int(bytes[2]))
    }

    func testButtonsShareTheTabBarRow() throws {
        guard device == "ipad" else { throw XCTSkip("Phones stack the buttons above the tab bar.") }
        for section in ["posts", "people", "events"] {
            let app = launch(section: section)
            let bar = app.buttons["tab-people"]
            waitFor(bar)
            let ids = section == "posts" ? ["toggle-grid", "toggle-map", "open-filter"] : ["toggle-map", "open-filter"]
            var last: CGFloat = 0
            for id in ids {
                let button = app.buttons[id]
                waitFor(button)
                XCTAssertEqual(button.frame.midY, bar.frame.midY, accuracy: 4, "\(id) level with the tab bar")
                XCTAssertGreaterThanOrEqual(button.frame.minX, last, "\(id) covers nothing")
                last = button.frame.maxX
            }
            XCTAssertLessThanOrEqual(last, bar.frame.minX)
            XCTAssertEqual(app.buttons["add-fab"].frame.midY, bar.frame.midY, accuracy: 4)
            snapshot(app, "ipad-light-\(section)-buttons-beside-tab-bar")
            app.terminate()
        }
    }

    func testPostDetailsIsASmallBottomSheet() {
        let app = launch(section: "posts")
        let latest = app.buttons["latest-own-row"].firstMatch
        waitFor(latest)
        latest.tap()
        let icon = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'post-audience-icon-'")).firstMatch
        for _ in 0..<8 where !icon.isHittable { app.swipeUp() }
        waitFor(icon)
        icon.tap()
        let sheet = element(app, "post-audience-details")
        waitFor(sheet)
        let close = app.buttons["post-details-close"]
        let change = app.buttons["post-details-change"]
        waitFor(close)
        waitFor(change)
        let window = app.windows.firstMatch.frame
        // The dialog's accessibility frame is the whole screen, so measure what is drawn: the first
        // control in the sheet and the last one.
        XCTAssertGreaterThan(close.frame.minY, window.maxY - 330, "only as tall as its content")
        XCTAssertGreaterThan(change.frame.maxY, window.maxY - 90, "at the bottom of the screen")
        XCTAssertLessThanOrEqual(change.frame.maxY, window.maxY)
        snapshot(app, "\(device)-light-post-details-sheet")
        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 3))
    }

    func testProfilePictureReachesTheTopEdge() {
        let app = launch(section: "people")
        let person = app.buttons["person-marco"]
        waitFor(person)
        person.tap()
        waitFor(element(app, "profile-name"))
        waitFor(app.buttons["profile-message"])
        // The picture is decorative and has no accessibility element, so look at the pixels: Marco's
        // cover is blue, the page behind it is cream. Beside the clock and the camera cut-out.
        if app.windows.firstMatch.frame.width < 900 {
            let screen = app.screenshot().image
            for y in [2, 30, 90] as [CGFloat] {
                let colour = pixel(screen, CGPoint(x: screen.size.width * 0.3, y: y))
                XCTAssertGreaterThan(colour.blue, colour.red + 30, "the picture reaches y = \(y)")
            }
        }
        snapshot(app, "\(device)-light-profile-picture-top-edge")
    }
}
