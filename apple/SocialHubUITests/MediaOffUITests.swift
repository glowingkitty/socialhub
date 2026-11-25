// Matches the media-off states in frontend/scripts/apple-reference.mjs.
// Run on Marco's Mac as part of apple/scripts/mac-check.sh.
import XCTest

final class MediaOffUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMediaOffScreensAndVideoViewer() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, media: "none")
            let person = app.buttons["person-marco"]
            waitFor(person)
            XCTAssertEqual(person.value as? String, "initials")
            snapshot(app, "\(device)-\(appearance)-media-off-people")

            for section in ["events", "spaces", "chats", "posts"] {
                let tab = app.buttons["tab-\(section)"]
                tab.tap()
                expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: tab)
                waitForExpectations(timeout: 5)
                snapshot(app, "\(device)-\(appearance)-media-off-\(section)")
            }

            let video = app.buttons["post-media-studio-motion"]
            for _ in 0..<12 where !video.isHittable { app.swipeUp() }
            waitFor(video)
            video.tap()
            waitFor(app.descendants(matching: .any)["demo-video-placeholder"])
            XCTAssertFalse(app.buttons["Unmute video"].exists)
            XCTAssertFalse(app.buttons["Mute video"].exists)
            snapshot(app, "\(device)-\(appearance)-media-off-video")
            app.buttons["close-media"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["media-viewer"].waitForNonExistence(timeout: 5))

            app.buttons["my-profile"].tap()
            waitFor(app.staticTexts["Alex"])
            snapshot(app, "\(device)-\(appearance)-media-off-profile")
            app.terminate()
        }
    }

    func testExpandedClipUsesPlaceholderInMediaOffMode() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", media: "none")
            let video = app.buttons["post-media-demo-post-ink-in-motion"]
            for _ in 0..<12 where !video.isHittable { app.swipeUp() }
            waitFor(video)
            video.tap()
            waitFor(app.descendants(matching: .any)["demo-video-placeholder"])
            XCTAssertFalse(app.buttons["Unmute video"].exists)
            XCTAssertFalse(app.buttons["Mute video"].exists)
            snapshot(app, "\(device)-\(appearance)-media-off-expanded-clip")
            app.terminate()
        }
    }
}
