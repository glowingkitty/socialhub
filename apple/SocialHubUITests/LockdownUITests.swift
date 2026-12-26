// Lockdown mode (docs/specs/lockdown.md) in the refined design: the sheets in every state of the
// web's bare previews (LockdownSheet.preview.ts, LockdownNotice.preview.ts), the Settings > Privacy
// row, and the refusals of public likes, comments and posts (LD-18 to LD-21). Named screenshots
// match the web reference states in frontend/scripts/apple-reference.mjs.
//
// Web counterparts: frontend/tests/flows/refined-lockdown.spec.ts, lockdown.spec.ts
import XCTest

final class LockdownUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private let look = ["-SHLook", "refined"]

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ app: XCUIApplication, _ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func sheet(_ variant: String, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = launch(appearance: appearance, extra: look + ["-SHLockdownSheetPreview", variant] + extra)
        waitFor(any(app, "lockdown-sheet"), timeout: 30)
        return app
    }

    private func expectAction(_ app: XCUIApplication, _ value: String, line: UInt = #line) {
        let done = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'preview-action' AND label == %@", value)).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "expected \(value)", line: line)
    }

    private func shot(_ app: XCUIApplication, _ name: String, appearance: String = "light") {
        snapshot(app, "\(device)-\(appearance)-\(name)")
    }

    func testTheOfferShowsSixTilesAndItsLimits() {
        let app = sheet("default")
        XCTAssertTrue(any(app, "lockdown-tile-5").exists)
        XCTAssertEqual(any(app, "lockdown-tile-3").label, "Hidden from other guests")
        XCTAssertTrue(text(app, "Update the app on all your devices").exists)
        shot(app, "lockdown-sheet-default")
        app.buttons["lockdown-limits"].tap()
        waitFor(text(app, "Hide your IP address and settings from our server"))
        shot(app, "lockdown-sheet-limits")
        app.buttons["lockdown-got-it"].tap()
        waitFor(app.buttons["lockdown-turn-on"])
        // From signup nothing is asked about places.
        app.buttons["lockdown-turn-on"].tap()
        expectAction(app, "confirm:keep")
    }

    func testPlacesAndTheSeparateDeleteConfirmation() {
        let app = sheet("settings")
        app.buttons["lockdown-turn-on"].tap()
        let keep = app.buttons["lockdown-places-keep"], delete = app.buttons["lockdown-places-delete"]
        waitFor(keep)
        XCTAssertTrue(keep.isSelected, "keep is selected first")
        shot(app, "lockdown-sheet-places")
        delete.tap()
        XCTAssertTrue(delete.isSelected)
        app.buttons["lockdown-confirm"].tap()
        waitFor(app.buttons["lockdown-delete"])
        shot(app, "lockdown-sheet-confirmDelete")
        app.buttons["lockdown-back"].tap()
        waitFor(delete)
        XCTAssertTrue(delete.isSelected, "going back keeps the choice")
        app.buttons["lockdown-confirm"].tap()
        waitFor(app.buttons["lockdown-delete"])
        app.buttons["lockdown-delete"].tap()
        expectAction(app, "confirm:delete")
    }

    func testOffAsksOnceMore() {
        let app = sheet("off")
        shot(app, "lockdown-sheet-off")
        app.buttons["lockdown-turn-off"].tap()
        waitFor(text(app, "People can find you again"))
        shot(app, "lockdown-sheet-confirmOff")
        app.buttons["lockdown-confirm"].tap()
        expectAction(app, "confirm:keep")
    }

    func testDarkModeBusyAndLargeText() {
        let dark = sheet("default", appearance: "dark")
        shot(dark, "lockdown-sheet-default", appearance: "dark")
        dark.terminate()
        let busy = sheet("busy")
        XCTAssertFalse(busy.buttons["lockdown-turn-on"].isEnabled)
        busy.terminate()
        let large = sheet("settings", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(large.buttons["lockdown-turn-on"].isHittable, "the button stays in reach")
        shot(large, "lockdown-sheet-largeText")
    }

    func testEveryNoticeSaysWhy() {
        for (reason, why) in [("comment", "Public comments show your username"), ("like", "Likes on public posts aren’t anonymous"),
                              ("picture", "The person would see who liked it"), ("post", "Public posts show your username")] {
            let app = launch(extra: look + ["-SHLockdownNoticePreview", reason])
            waitFor(any(app, "lockdown-notice"), timeout: 30)
            XCTAssertTrue(text(app, "Not in lockdown mode").exists)
            XCTAssertTrue(text(app, why).exists, why)
            shot(app, "lockdown-notice-\(reason)")
            app.buttons["lockdown-notice-ok"].tap()
            expectAction(app, "close")
            app.terminate()
        }
    }

    /// Settings > Privacy: the row only opens the sheet; on, then off again.
    func testTheSettingsRowChangesNothingUntilConfirmed() {
        let app = launch(section: "people", extra: look)
        waitFor(app.buttons["open-menu"].firstMatch, timeout: 30)
        app.buttons["open-menu"].firstMatch.tap()
        openSettingsGroup(app, "privacy")
        let row = app.buttons["lockdown-setting"].firstMatch
        waitFor(row)
        shot(app, "settings-privacy-lockdown")
        row.tap()
        waitFor(app.buttons["lockdown-turn-on"])
        app.buttons["lockdown-close"].tap()
        XCTAssertTrue(any(app, "lockdown-sheet").waitForNonExistence(timeout: 5))
        row.tap()
        waitFor(app.buttons["lockdown-turn-on"], timeout: 5) // still off
        app.buttons["lockdown-turn-on"].tap()
        waitFor(app.buttons["lockdown-confirm"])
        app.buttons["lockdown-confirm"].tap()
        XCTAssertTrue(any(app, "lockdown-sheet").waitForNonExistence(timeout: 5))
        row.tap()
        waitFor(app.buttons["lockdown-turn-off"])
        app.buttons["lockdown-turn-off"].tap()
        waitFor(app.buttons["lockdown-confirm"])
        app.buttons["lockdown-confirm"].tap()
        waitFor(text(app, "Lockdown is off"))
    }

    /// LD-18: under a public post the comment field only says why.
    func testAPublicCommentIsRefused() {
        let app = launch(section: "posts", extra: look + ["-SHLockdownOn"])
        let open = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'comments-'")).firstMatch
        waitFor(open, timeout: 30)
        for button in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'comments-'")).allElementsBoundByIndex where button.isHittable {
            button.tap()
            let off = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'comment-off-'")).firstMatch
            guard off.waitForExistence(timeout: 3) else { button.tap(); continue }
            off.tap()
            waitFor(any(app, "lockdown-notice"))
            XCTAssertTrue(text(app, "Public comments show your username").exists)
            shot(app, "lockdown-public-comment")
            return
        }
        XCTFail("no public post with comments on the first screen")
    }

    /// LD-19: a like on a public post opens the notice and stays off.
    func testAPublicLikeIsRefused() {
        let app = launch(section: "posts", extra: look + ["-SHLockdownOn"])
        let like = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'like-'")).firstMatch
        waitFor(like, timeout: 30)
        var tries = 0
        while !like.isHittable, tries < 6 { app.swipeUp(velocity: .slow); tries += 1 }
        let likes = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'like-'")).allElementsBoundByIndex
        for button in likes where button.isHittable && !button.isSelected {
            button.tap()
            if any(app, "lockdown-notice").waitForExistence(timeout: 2) {
                XCTAssertTrue(text(app, "Likes on public posts aren’t anonymous").exists)
                app.buttons["lockdown-notice-ok"].tap()
                XCTAssertTrue(any(app, "lockdown-notice").waitForNonExistence(timeout: 5))
                XCTAssertFalse(button.isSelected, "nothing was liked")
                return
            }
        }
        XCTFail("no public post on the first screen")
    }
}
