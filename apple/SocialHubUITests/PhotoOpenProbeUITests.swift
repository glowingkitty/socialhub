import XCTest

/// Throwaway: how long an own photo takes to open, from a fresh start each time.
final class PhotoOpenProbeUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func measure(_ look: [String], _ appearance: String) {
        for round in 1...3 {
            let app = launch(appearance: appearance, section: "posts",
                             extra: look + ["-SHPostPersistence", UUID().uuidString, "-SHTestPostPhoto"])
            app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
            waitFor(element(app, "post-media-preview"))
            typeText(into: element(app, "post-text-input"), "A colour study.")
            app.buttons["share-post"].firstMatch.tap()
            let row = app.buttons["latest-own-row"].firstMatch
            waitFor(row)
            let start = Date()
            row.tap()
            let tapped = Date().timeIntervalSince(start)
            let opened = element(app, "media-viewer").waitForExistence(timeout: 60)
            let total = Date().timeIntervalSince(start)
            XCTContext.runActivity(named: "PROBE round \(round) \(appearance) \(look.last ?? "old") tap \(tapped) total \(total) opened \(opened)") { _ in }
            XCTAssertTrue(opened)
            app.terminate()
        }
    }

    func testOldLightA() { measure([], "light") }
    func testOldLightB() { measure([], "light") }
    func testOldDark() { measure([], "dark") }
}
