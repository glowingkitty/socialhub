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
}
