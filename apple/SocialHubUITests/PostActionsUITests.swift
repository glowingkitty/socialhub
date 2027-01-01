// Post options UI tests (fixture demo): "Report post" on someone else's post opens the report
// sheet and, once hidden, the post leaves the feed, "Delete post" on your own asks first and removes it, an own post
// the public check blocked shows the moderation note, and the Community Guidelines open from
// the note and the menu. Named screenshots match the web reference states in
// frontend/scripts/apple-reference.mjs (post-options-menu, post-report-sheet-encrypted,
// post-delete-dialog, post-blocked-note, legal-guidelines).
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx, ReportSheet.tsx,
// frontend/src/lib/legal/LegalDocument.tsx, frontend/tests/real/posting.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostActionsUITests: SocialHubUITestCase {
    /// First discovery card (someone else's post) and the latest own post (a compact row above
    /// the feed that opens the full card in the post dialog: LatestOwnPostUITests).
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

            // The report sheet (ReportSheet.swift): the categories (priority reasons too), picking one sends it.
            waitFor(element(app, "report-sheet"))
            waitFor(app.buttons["report-category-spam"])
            for label in ["Harassment", "Hate", "Threat of violence", "Violence", "Sexual content", "Intimate image shared without consent",
                          "Threatening to share intimate images (sextortion)", "Fake or AI image of me", "Child safety", "Spam or ads", "Other"] {
                XCTAssertTrue(app.buttons[label].exists, "Missing category \(label)")
            }
            XCTAssertFalse(app.buttons["Send report"].exists)
            XCTAssertTrue(element(app, "report-sheet-note").label.contains("This post is end-to-end encrypted."))
            snapshot(app, "\(device)-\(appearance)-post-report-sheet-encrypted")
            app.buttons["report-category-spam"].tap()
            waitFor(app.staticTexts["This post doesn’t break the community guidelines"])
            let reportedAt = app.staticTexts["report-sheet-reported-at"]
            waitFor(reportedAt)
            let original = reportedAt.label
            app.buttons["report-sheet-done"].tap()
            XCTAssertTrue(element(app, "report-sheet").waitForNonExistence(timeout: 5))
            options.tap()
            app.buttons["post-menu-report"].tap()
            waitFor(reportedAt)
            XCTAssertEqual(reportedAt.label, original)
            XCTAssertFalse(app.buttons["report-category-spam"].exists)
            snapshot(app, "\(device)-\(appearance)-post-report-sheet-receipt")
            app.buttons["report-sheet-hide"].tap()
            waitFor(app.buttons["Post hidden"])
            app.buttons["report-sheet-done"].tap()
            XCTAssertTrue(element(app, "post-\(otherPost)").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testReportCloseKeepsThePost() {
        let app = launch(section: "posts")
        let options = app.buttons["post-options-\(otherPost)"]
        reveal(app, options)
        options.tap()
        app.buttons["post-menu-report"].tap()
        waitFor(element(app, "report-sheet"))
        app.buttons["report-sheet-close"].tap()
        XCTAssertTrue(element(app, "report-sheet").waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(app, "post-\(otherPost)").exists)
    }

    func testPostOptionsCloseAtTheSameButtonPositionAndOutside() {
        let app = launch(section: "posts")
        let options = app.buttons["post-options-\(otherPost)"]
        reveal(app, options)
        waitFor(options)
        let windowOrigin = app.coordinate(withNormalizedOffset: .zero)
        let point = windowOrigin.withOffset(CGVector(dx: options.frame.midX - app.frame.minX,
                                                    dy: options.frame.midY - app.frame.minY))
        let menu = element(app, "post-actions-menu")
        point.tap()
        waitFor(menu)
        point.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        point.tap()
        waitFor(menu)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.18)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
    }

    func testDeleteOwnPostAsksFirstThenRemovesIt() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            openLatestOwnPost(app)
            let dialog = element(app, "post-dialog")
            waitFor(dialog)
            let options = dialog.buttons["post-options-\(ownPost)"]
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
            if dialog.exists { dialog.buttons["Close post"].firstMatch.tap() }
            XCTAssertTrue(latestRow(app, containing: "labelled the spare tools").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testBlockedOwnPostShowsTheNoteAndTheGuidelines() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", extra: ["-SHTestBlockedPost"])
            // The blocked post is the latest own post: its card (and note) opens from the row.
            openLatestOwnPost(app)
            let dialog = element(app, "post-dialog")
            waitFor(dialog)
            let note = dialog.descendants(matching: .any).matching(identifier: "post-status-\(ownPost)").firstMatch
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
