// A live post whose photo could not be loaded says so with Try again (Marco, 12 Dec 2026: post
// photos stayed grey placeholders on iPhone build 202612120018). Web counterpart:
// frontend/tests/unit/post-media-unavailable.spec.ts and tests/real/post-image-unavailable.spec.ts.
import XCTest

final class PostMediaUnavailableUITests: SocialHubUITestCase {
    func testUnavailableMediaSaysSoWithTryAgain() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", extra: ["-SHPostsPreview", "mediaUnavailable"])
            let card = app.otherElements["post-media-unavailable-media-unavailable"]
            XCTAssertTrue(card.waitForExistence(timeout: 10))
            XCTAssertTrue(card.staticTexts["Photo or video not available"].exists)
            XCTAssertFalse(app.otherElements["post-media-pending-media-unavailable"].exists, "no silent placeholder")
            let retry = app.buttons["post-media-retry-media-unavailable"]
            XCTAssertTrue(retry.isHittable)
            snapshot(app, "\(device)-\(appearance)-post-media-unavailable")
            app.terminate()
        }
    }
}
