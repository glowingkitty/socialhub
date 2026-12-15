import XCTest

final class CommunityCreationUITests: SocialHubUITestCase {
    func testCommunityCreationStartsOpenAndPreselectsTheSpace() {
        for fromSpace in [false, true] {
            let app = launch(appearance: "light", section: "chats",
                             extra: ["-SHCommunityCreatePreview"] + (fromSpace ? ["-SHCommunityFromSpace"] : []))
            let name = app.textFields["community-name"]
            waitFor(name)
            XCTAssertTrue(app.buttons["community-open"].isSelected)
            XCTAssertEqual(app.buttons["community-link-workshop"].isSelected, fromSpace)
            XCTAssertFalse(app.buttons["community-create"].isEnabled)
            snapshot(app, "\(device)-light-community-create\(fromSpace ? "-from-space" : "")")
            name.tap()
            name.typeText("Repair Club")
            app.buttons["community-approval"].tap()
            XCTAssertTrue(app.buttons["community-approval"].isSelected)
            XCTAssertTrue(app.buttons["community-create"].isEnabled)
            app.terminate()
        }
    }

    func testCommunitySearchScrollAndDismissWithKeyboardOpen() {
        let app = launch(appearance: "light", section: "chats",
                         extra: ["-SHCommunityCreatePreview", "-SHCommunityFromSpace", "-SHCommunityLongList"])
        let name = app.textFields["community-name"]
        waitFor(name)
        name.tap()
        name.typeText("Neighbourhood repair")
        let search = app.textFields["community-space-search"]
        for _ in 0..<4 where !search.isHittable { app.swipeUp() }
        XCTAssertTrue(search.isHittable)
        search.tap()
        search.typeText("Repair Studio 30")
        let space = app.buttons["community-link-space-30"]
        for _ in 0..<3 where !space.isHittable { app.swipeUp() }
        waitFor(space)
        space.tap()
        XCTAssertTrue(space.isSelected)
        XCTAssertFalse(app.buttons["diagnostics-screenshot-hint"].exists)
        snapshot(app, "\(device)-light-community-create-search")
        app.buttons["community-create-close"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    }
}
