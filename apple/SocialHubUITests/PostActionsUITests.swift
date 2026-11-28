// Post options UI tests (fixture demo): "Report post" on someone else's post opens the report
// dialog and hides the post, "Delete post" on your own asks first and removes it, an own post
// the public check blocked shows the moderation note, and the Community Guidelines open from
// the note and the menu. Named screenshots match the web reference states in
// frontend/scripts/apple-reference.mjs (post-options-menu, post-report-dialog,
// post-delete-dialog, post-blocked-note, legal-guidelines).
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx, ReportDialog.tsx,
// frontend/src/lib/legal/LegalDocument.tsx, frontend/tests/real/posting.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostActionsUITests: SocialHubUITestCase {
    /// First discovery card (someone else's post) and the latest own post (the pinned card).
    let otherPost = "craft-night"
    let ownPost = "my-workbench-update"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    func testReportPostSendsAndHidesThePost() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let options = app.buttons["post-options-\(otherPost)"]
            reveal(app, options)
            waitFor(options)
            XCTAssertEqual(options.label, "Post options")
            options.tap()
            let report = app.buttons["post-menu-report"]
            waitFor(report)
            XCTAssertEqual(report.label, "Report post")
            XCTAssertFalse(app.buttons["post-menu-delete"].exists)
            snapshot(app, "\(device)-\(appearance)-post-options-menu")
            report.tap()

            waitFor(element(app, "report-dialog"))
            waitFor(app.staticTexts["Report post"])
            waitFor(app.staticTexts["What’s wrong with it?"])
            for label in ["Harassment or bullying", "Endangers a child", "Something else"] {
                XCTAssertTrue(app.buttons[label].exists, "Missing reason \(label)")
            }
            let send = app.buttons["report-send"]
            XCTAssertFalse(send.isEnabled)
            app.buttons["report-reason-spam"].tap()
            XCTAssertTrue(app.buttons["report-reason-spam"].isSelected)
            XCTAssertTrue(send.isEnabled)
            XCTAssertTrue(element(app, "report-disclosure").label.contains("This post is end-to-end encrypted."))
            snapshot(app, "\(device)-\(appearance)-post-report-dialog")
            send.tap()
            waitFor(app.staticTexts["Thanks for reporting. The post is hidden for you."])
            XCTAssertTrue(element(app, "post-\(otherPost)").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testReportCancelKeepsThePost() {
        let app = launch(section: "posts")
        let options = app.buttons["post-options-\(otherPost)"]
        reveal(app, options)
        options.tap()
        app.buttons["post-menu-report"].tap()
        waitFor(element(app, "report-dialog"))
        app.buttons["report-cancel"].tap()
        XCTAssertTrue(element(app, "report-dialog").waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(app, "post-\(otherPost)").exists)
    }

    func testDeleteOwnPostAsksFirstThenRemovesIt() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let options = app.buttons["post-options-\(ownPost)"]
            reveal(app, options)
            waitFor(options)
            options.tap()
            let delete = app.buttons["post-menu-delete"]
            waitFor(delete)
            XCTAssertEqual(delete.label, "Delete post")
            XCTAssertFalse(app.buttons["post-menu-report"].exists)
            delete.tap()
            waitFor(element(app, "post-delete-dialog"))
            waitFor(app.staticTexts["Delete this post?"])
            waitFor(app.staticTexts["It’s removed for everyone, with its photos and videos. People who already saw it may have kept a copy."])
            snapshot(app, "\(device)-\(appearance)-post-delete-dialog")
            app.buttons["post-delete-keep"].tap()
            XCTAssertTrue(element(app, "post-delete-dialog").waitForNonExistence(timeout: 3))
            XCTAssertTrue(element(app, "post-\(ownPost)").exists)

            options.tap()
            app.buttons["post-menu-delete"].tap()
            app.buttons["post-delete-confirm"].tap()
            waitFor(app.staticTexts["Post deleted."])
            XCTAssertTrue(element(app, "post-\(ownPost)").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testBlockedOwnPostShowsTheNoteAndTheGuidelines() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", extra: ["-SHTestBlockedPost"])
            let note = element(app, "post-status-\(ownPost)")
            reveal(app, note)
            waitFor(note)
            XCTAssertEqual(note.label, "Not published. It looks like a threat of violence. Only you can see it. Community Guidelines")
            snapshot(app, "\(device)-\(appearance)-post-blocked-note")
            let link = app.links["Community Guidelines"].firstMatch
            waitFor(link)
            link.tap()
            waitFor(element(app, "legal-guidelines"))
            waitFor(app.buttons["Close Community Guidelines"])
            snapshot(app, "\(device)-\(appearance)-legal-guidelines")
            app.buttons["Close Community Guidelines"].tap()
            XCTAssertTrue(element(app, "legal-guidelines").waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    func testCommunityGuidelinesOpenFromTheMenu() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "legal")
        let link = app.buttons["menu-legal-guidelines"]
        waitFor(link)
        XCTAssertEqual(link.label, "Community Guidelines")
        link.tap()
        waitFor(element(app, "legal-guidelines"))
        waitFor(app.staticTexts["Community Guidelines"])
    }
}
