import XCTest

final class CommunityReviewUITests: SocialHubUITestCase {
    func testCommunityReviewDisclosureAndSave() {
        let app = launch(appearance: "light", section: "chats", extra: ["-SHCommunityReviewPreview"])
        let local = app.buttons["community-review-tier-on_device_only"]
        waitFor(local)
        XCTAssertTrue(local.isSelected)
        snapshot(app, "\(device)-light-community-review-local")
        app.buttons["community-review-tier-off"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Harmful media")).firstMatch.exists)
        snapshot(app, "\(device)-light-community-review-off")
        app.buttons["community-review-tier-cloud_review"].tap()
        let rules = app.descendants(matching: .any)["community-review-rules"].firstMatch
        waitFor(rules)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "no longer fully end-to-end private")).firstMatch.exists)
        app.buttons["community-review-scope-images_and_text"].tap()
        let save = app.buttons["community-review-save"]
        XCTAssertFalse(save.isEnabled)
        rules.tap()
        rules.typeText("Only post about repairing items.")
        app.buttons["community-review-confirm"].tap()
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.buttons["community-review-tier-cloud_review"].isSelected)
        snapshot(app, "\(device)-light-community-review-cloud")
    }
}
