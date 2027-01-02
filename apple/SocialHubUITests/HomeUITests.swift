import XCTest

/// Home (docs/specs/home.md; web tests/flows/home.spec.ts), behind its switch.
final class HomeUITests: SocialHubUITestCase {
    private func open(appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = launch(appearance: appearance, section: "home", extra: ["-SHLook", "refined", "-SHHome", "on"] + extra)
        waitFor(app.descendants(matching: .any)["home-page"].firstMatch)
        return app
    }

    private func reach(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    func testHomeEndsWithMoreAndPostsLeadBack() {
        for appearance in ["light", "dark"] {
            let app = open(appearance: appearance)
            waitFor(app.descendants(matching: .any)["home-greeting"].firstMatch)
            waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'home-part-'")).firstMatch)
            snapshot(app, "\(device)-\(appearance)-home")
            reach(app.buttons["home-more-posts"], in: app)
            snapshot(app, "\(device)-\(appearance)-home-more")
            app.buttons["home-more-posts"].tap()
            waitFor(app.buttons["back-home"])
            app.buttons["back-home"].tap()
            waitFor(app.descendants(matching: .any)["home-page"].firstMatch)
            app.terminate()
        }
    }

    func testPicturesSetTheFilter() {
        let app = open(extra: ["-SHGuestPreview"])
        let apply = app.buttons["home-apply"]
        reach(apply, in: app)
        XCTAssertFalse(apply.isEnabled)
        app.buttons["home-tile-games"].tap()
        XCTAssertTrue(app.buttons["home-tile-games"].isSelected)
        XCTAssertTrue(apply.isEnabled)
        snapshot(app, "\(device)-light-home-start")
        reach(apply, in: app)
        apply.tap()
        waitFor(app.descendants(matching: .any)["home-greeting"].firstMatch)
        XCTAssertFalse(app.buttons["home-tile-games"].exists)
        snapshot(app, "\(device)-light-home-start-filtered")
    }
}
