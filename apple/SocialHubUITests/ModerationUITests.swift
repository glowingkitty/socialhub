// Moderation UI tests (fixture demo; Kit DemoModeration stands in for the server's check like
// the web's lib/demo-moderation.ts): the report sheet with its immediate answer and the
// follow-ups (hide, block, human review, the stored answer), Edit post with the "· edited" mark
// and a blocked public edit's statement of reasons, comments (options menu, the post author's
// Delete, plain-text links from people who haven't met the author, "Checking…" for public
// comments and a stopped one's statement), a removed post's statement with Appeal and the
// guideline section, the suspended-pending-review notice, the paid partnership label, menu toggle
// and question, and the composer's strikes. Posts are seeded with `-SHModerationPreview`
// (ModerationPreviewStates.swift), composer states with `-SHComposerPreview`. Named screenshots
// match the web reference states in frontend/scripts/apple-reference.mjs (post-report-sheet-*,
// post-edit-dialog*, post-card-*, post-comments-moderation, post-composer-*).
//
// Web counterparts: frontend/tests/flows/moderation.spec.ts, frontend/tests/components/moderation-ui.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ModerationUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<14 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    private func seeded(_ variant: String, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        launch(appearance: appearance, section: "posts", extra: ["-SHModerationPreview", variant] + extra)
    }

    private func openMenu(_ app: XCUIApplication, post id: String, item: String) {
        let options = app.buttons["post-options-\(id)"]
        reveal(app, options)
        waitFor(options)
        options.tap()
        let row = app.buttons["post-menu-\(item)"]
        waitFor(row)
        row.tap()
    }

    // MARK: Report sheet

    func testReportSheetAnswersAtOnceBothWays() {
        for appearance in ["light", "dark"] {
            let app = seeded("flows", appearance: appearance)
            openMenu(app, post: "seed-spam", item: "report")
            waitFor(element(app, "report-sheet"))
            XCTAssertFalse(app.buttons["Send report"].exists)
            if appearance == "light" {
                XCTAssertEqual(element(app, "report-sheet-hint").label, "What’s wrong with this post? Tap one to send the report.")
            }
            app.buttons["report-category-spam"].tap()
            waitFor(element(app, "report-sheet-checking"), timeout: 2)
            waitFor(app.staticTexts["Removed — it breaks the community guidelines"])
            XCTAssertEqual(element(app, "report-sheet-answer").label, "Thanks for reporting. It’s hidden for everyone now (spam or ads).")
            XCTAssertFalse(app.buttons["report-sheet-hide"].exists)
            XCTAssertTrue(app.buttons["Request human review"].exists)
            XCTAssertTrue(app.buttons["Block Lena"].exists)
            snapshot(app, "\(device)-\(appearance)-post-report-sheet-removed")
            app.buttons["report-sheet-done"].tap()
            XCTAssertTrue(element(app, "post-seed-spam").waitForNonExistence(timeout: 5))

            // A normal post: it stays up; the reporter can still ask for a person and hide it.
            openMenu(app, post: "drawing", item: "report")
            app.buttons["report-category-harassment"].tap()
            waitFor(app.staticTexts["This post doesn’t break the community guidelines"])
            snapshot(app, "\(device)-\(appearance)-post-report-sheet-allowed")
            app.buttons["report-sheet-review"].tap()
            waitFor(element(app, "report-sheet-review-sent"))
            XCTAssertEqual(app.buttons["report-sheet-review"].label, "Human review requested")
            XCTAssertFalse(app.buttons["report-sheet-review"].isEnabled)
            app.buttons["report-sheet-close"].tap()
            XCTAssertTrue(element(app, "report-sheet").waitForNonExistence(timeout: 3))
            XCTAssertTrue(element(app, "post-drawing").exists)

            // Not hidden: reporting the same version again gives the stored answer.
            openMenu(app, post: "drawing", item: "report")
            app.buttons["report-category-hate"].tap()
            waitFor(element(app, "report-sheet-stored"))
            XCTAssertEqual(element(app, "report-sheet-stored").label, "This post was checked before. This is the same answer.")
            snapshot(app, "\(device)-\(appearance)-post-report-sheet-stored")
            app.buttons["report-sheet-hide"].tap()
            waitFor(app.buttons["Post hidden"])
            XCTAssertFalse(app.buttons["Post hidden"].isEnabled)
            app.buttons["report-sheet-done"].tap()
            XCTAssertTrue(element(app, "post-drawing").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testBlockingTheAuthorHidesTheirPosts() {
        let app = seeded("flows")
        openMenu(app, post: "garden", item: "report")
        app.buttons["report-category-other"].tap()
        waitFor(app.staticTexts["We’ll have a person look at it"])
        XCTAssertFalse(app.buttons["report-sheet-review"].exists)
        app.buttons["Block Amina"].tap()
        waitFor(app.staticTexts["You won’t see posts or comments from Amina anymore. They aren’t told."])
        app.buttons["report-sheet-block-confirm"].tap()
        waitFor(app.staticTexts["Amina is blocked."])
        app.buttons["report-sheet-done"].tap()
        XCTAssertTrue(element(app, "post-garden").waitForNonExistence(timeout: 5))
        XCTAssertFalse(element(app, "post-garden-notes").exists)
        app.terminate()

        // Remembered on this device.
        let again = launch(section: "posts", extra: ["-SHKeepModeration"])
        waitFor(element(again, "post-composer"))
        for _ in 0..<10 { again.swipeUp() }
        XCTAssertFalse(element(again, "post-garden-notes").exists)
        XCTAssertFalse(element(again, "post-garden").exists)
    }

    // MARK: Editing

    func testABlockedPublicEditKeepsTheOldTextThenAnEditShowsTheMark() {
        let app = seeded("flows")
        let pin = element(app, "post-seed-own")
        waitFor(pin)
        openMenu(app, post: "seed-own", item: "edit")
        waitFor(element(app, "post-edit-dialog"))
        XCTAssertFalse(app.buttons["post-edit-save"].isEnabled)
        let field = element(app, "post-edit-text")
        field.tap()
        field.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        field.typeText("Buy now: limited offer on sardines!")
        app.buttons["post-edit-save"].tap()
        waitFor(element(app, "post-edit-checking"), timeout: 2)
        waitFor(element(app, "post-edit-statement"))
        XCTAssertEqual(element(app, "post-edit-statement-decision").label, "Your edit wasn’t published. Your post shows the previous version.")
        XCTAssertTrue(element(app, "post-edit-statement-why").label.hasPrefix("Spam or ads."))
        XCTAssertTrue(element(app, "post-edit-statement-how").label.hasPrefix("This decision was made automatically"))
        XCTAssertTrue(app.links["Read the guideline: Spam or ads"].exists)
        snapshot(app, "\(device)-light-post-edit-dialog-blocked")
        app.buttons["post-edit-statement-appeal"].tap()
        waitFor(element(app, "post-edit-statement-sent"))
        app.buttons["post-edit-cancel"].tap()
        XCTAssertTrue(element(app, "post-edit-dialog").waitForNonExistence(timeout: 3))
        XCTAssertTrue(text(app, containing: "Sardines with lemon tonight.").exists)
        XCTAssertFalse(element(app, "post-edited-seed-own").exists)

        openMenu(app, post: "seed-own", item: "edit")
        let again = element(app, "post-edit-text")
        waitFor(again)
        again.tap()
        again.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        again.typeText("Sardines with lemon and parsley tonight.")
        app.buttons["post-edit-save"].tap()
        XCTAssertTrue(element(app, "post-edit-dialog").waitForNonExistence(timeout: 5))
        waitFor(text(app, containing: "Sardines with lemon and parsley tonight."))
        waitFor(element(app, "post-edited-seed-own"))
        XCTAssertTrue((element(app, "post-edited-seed-own").value as? String ?? "").hasPrefix("Edited "))

        // The strike from the blocked edit is listed in the composer with its statement.
        let summary = app.buttons["post-standing-summary"]
        for _ in 0..<6 where !summary.exists { app.swipeDown() }
        waitFor(summary)
        XCTAssertEqual(summary.label, "1 active strike on your account")
        summary.tap()
        waitFor(element(app, "post-strike-0"))
        XCTAssertTrue(element(app, "post-strike-0-decision").label.hasPrefix("Spam or ads · counts until"))
        XCTAssertEqual(element(app, "post-strike-0-appeal-how").label, "You appealed. A person is reviewing it.")
    }

    func testEditDialogShowsTextPlaceAndDisclosure() {
        for appearance in ["light", "dark"] {
            let app = seeded("flows", appearance: appearance)
            openMenu(app, post: "seed-own", item: "edit")
            waitFor(element(app, "post-edit-dialog"))
            XCTAssertEqual(element(app, "post-edit-place-label").label, "No place")
            XCTAssertEqual(app.buttons["post-edit-place"].label, "Add place")
            XCTAssertEqual(element(app, "post-edit-disclosure").label,
                           "Photos and videos stay as they are. Public edits are checked before anyone sees them.")
            snapshot(app, "\(device)-\(appearance)-post-edit-dialog")
            app.terminate()
        }
    }

    // MARK: Comments

    func testCommentsDeleteLinksAndTheCheck() {
        let app = seeded("flows")
        let open = app.buttons["comments-seed-own"]
        reveal(app, open)
        open.tap()
        waitFor(element(app, "comment-c-lena"))
        XCTAssertTrue(app.links["https://example.org/zest"].exists)
        XCTAssertFalse(app.links["example.org/toast"].exists)
        XCTAssertTrue(element(app, "comment-text-c-rowan").label.contains("example.org/toast"))

        app.buttons["comment-options-c-rowan"].tap()
        waitFor(app.buttons["post-menu-report-comment"])
        app.buttons["post-menu-delete-comment"].tap()
        waitFor(element(app, "comment-delete-dialog"))
        waitFor(app.staticTexts["Rowan’s comment is removed from your post for everyone."])
        app.buttons["comment-delete-confirm"].tap()
        XCTAssertTrue(element(app, "comment-c-rowan").waitForNonExistence(timeout: 5))
        XCTAssertEqual(element(app, "comments-heading-seed-own").label, "Comments · 1")

        let input = element(app, "comment-input-seed-own")
        typeText(into: input, "Thanks, trying it tonight.")
        app.buttons["comment-send-seed-own"].tap()
        waitFor(element(app, "comment-state-pending"), timeout: 2)
        waitFor(text(app, containing: "Thanks, trying it tonight."))
        XCTAssertTrue(element(app, "comment-state-pending").waitForNonExistence(timeout: 3))

        typeText(into: input, "Check out my shop for more sardines")
        app.buttons["comment-send-seed-own"].tap()
        let blocked = element(app, "comment-local-blocked")
        waitFor(blocked)
        XCTAssertEqual(element(app, "comment-statement-decision").label, "Your comment wasn’t published. Only you can see it.")
        XCTAssertTrue(element(app, "comment-statement-why").label.hasPrefix("Spam or ads."))
        app.buttons["comment-dismiss"].tap()
        XCTAssertTrue(blocked.waitForNonExistence(timeout: 3))
    }

    func testOwnPostCommentsShowPlainLinksFromPeopleWhoHaveNotMet() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: ["-SHOpenURL", "socialhub://profile/own/posts/demo-post-school-of-sardines"])
            let rowan = element(app, "comment-demo-post-school-of-sardines-reply-2")
            waitFor(rowan)
            XCTAssertTrue(app.links["https://example.org/sardines"].exists)
            XCTAssertFalse(app.links["example.org/sardine-toast"].exists)
            XCTAssertTrue(app.buttons["comment-options-demo-post-school-of-sardines-reply-2"].exists)
            snapshot(app, "\(device)-\(appearance)-post-comments-moderation")
            app.terminate()
        }
    }

    func testReportingACommentGetsTheSameAnswer() {
        let app = seeded("flows")
        let open = app.buttons["comments-craft-night"]
        reveal(app, open)
        open.tap()
        let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "comment-options-")).firstMatch
        waitFor(options)
        XCTAssertEqual(options.label, "Comment options: Lena")
        options.tap()
        waitFor(app.buttons["post-menu-report-comment"])
        XCTAssertFalse(app.buttons["post-menu-delete-comment"].exists)
        app.buttons["post-menu-report-comment"].tap()
        waitFor(app.staticTexts["Report comment"])
        app.buttons["report-category-harassment"].tap()
        waitFor(app.staticTexts["This comment doesn’t break the community guidelines"])
        app.buttons["report-sheet-hide"].tap()
        waitFor(app.buttons["Comment hidden"])
        app.buttons["report-sheet-done"].tap()
        XCTAssertTrue(text(app, containing: "Already looking forward to the next one!").waitForNonExistence(timeout: 5))
    }

    // MARK: Statements of reasons

    func testRemovedPostStatementWithAppealAndTheSuspendedNotice() {
        for appearance in ["light", "dark"] {
            let app = seeded("removed", appearance: appearance)
            let statement = element(app, "post-statement-seed-removed")
            reveal(app, statement)
            waitFor(statement)
            XCTAssertEqual(element(app, "post-statement-seed-removed-decision").label, "Your post was removed. Only you can see it.")
            XCTAssertTrue(element(app, "post-statement-seed-removed-why").label.hasPrefix("Harassment or bullying."))
            XCTAssertTrue(element(app, "post-statement-seed-removed-how").label.hasPrefix("This decision was made automatically"))
            snapshot(app, "\(device)-\(appearance)-post-card-own-removed")
            guard appearance == "light" else { app.terminate(); continue }

            let link = app.links["Read the guideline: Harassment or bullying"]
            waitFor(link)
            link.tap()
            waitFor(element(app, "legal-guidelines"))
            waitFor(element(app, "legal-section-harassment-and-bullying"))
            XCTAssertEqual(element(app, "legal-section-harassment-and-bullying").value as? String, "Highlighted")
            app.buttons["Close Community Guidelines"].tap()
            app.buttons["post-statement-seed-removed-appeal"].tap()
            waitFor(element(app, "post-statement-seed-removed-sent"))
            XCTAssertEqual(element(app, "post-statement-seed-removed-appeal-how").label, "You appealed. A person is reviewing it.")

            for _ in 0..<6 where !element(app, "post-restriction").exists { app.swipeDown() }
            waitFor(element(app, "post-restriction"))
            XCTAssertTrue(element(app, "post-restriction-text").label.hasPrefix("Your account is suspended until a person has reviewed it."))
            XCTAssertTrue(element(app, "post-restriction-text").label.contains("you can still read posts and chat"))
            XCTAssertFalse(element(app, "post-text-input").isEnabled)
            app.terminate()
        }
    }

    // MARK: Paid partnership

    func testPaidPartnershipMarkAndRemove() {
        let app = seeded("flows")
        waitFor(element(app, "post-seed-own"))
        XCTAssertFalse(element(app, "post-paid-seed-own").exists)
        openMenu(app, post: "seed-own", item: "paid")
        waitFor(element(app, "post-paid-seed-own"))
        XCTAssertEqual(element(app, "post-paid-seed-own").label, "Paid partnership")
        waitFor(app.staticTexts["Marked as a paid partnership."])
        app.buttons["post-options-seed-own"].tap()
        waitFor(app.buttons["post-menu-paid"])
        XCTAssertEqual(app.buttons["post-menu-paid"].label, "Remove paid partnership label")
        app.buttons["post-menu-paid"].tap()
        XCTAssertTrue(element(app, "post-paid-seed-own").waitForNonExistence(timeout: 3))
    }

    func testEditedMarkPaidLabelAndTheWaitingPostsQuestion() {
        for appearance in ["light", "dark"] {
            let app = seeded("card", appearance: appearance)
            let edited = element(app, "post-edited-drawing")
            reveal(app, edited)
            waitFor(edited)
            XCTAssertEqual(edited.value as? String, "Edited 30 Nov 2026, \(ModerationUITests.localTime("2026-11-30T09:12:00Z"))")
            XCTAssertEqual(element(app, "post-paid-drawing").label, "Paid partnership")
            snapshot(app, "\(device)-\(appearance)-post-card-edited-paid")
            app.terminate()

            let own = seeded("card", appearance: appearance)
            let question = element(own, "post-paid-question-seed-paid")
            reveal(own, question)
            waitFor(question)
            XCTAssertEqual(question.label, "Is this a paid partnership or ad?")
            snapshot(own, "\(device)-\(appearance)-post-card-own-paid-question")
            if appearance == "light" {
                own.buttons["post-paid-yes-seed-paid"].tap()
                waitFor(own.staticTexts["Post shared."])
                XCTAssertTrue(question.waitForNonExistence(timeout: 3))
                waitFor(element(own, "post-paid-seed-paid"))
            }
            own.terminate()
        }
    }

    /// "09:12" in the simulator's time zone (the mark shows local time like the web's tooltip).
    static func localTime(_ iso: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: ISO8601DateFormatter().date(from: iso)!)
    }

    // MARK: Composer

    private func composer(_ variant: String, appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
        waitFor(element(app, "post-composer"))
        return app
    }

    func testAPromotionalPublicPostAsksThePaidQuestionANormalOneDoesNot() {
        let app = composer("promoDraft")
        app.buttons["share-post"].tap()
        let question = element(app, "post-paid-question")
        waitFor(question)
        XCTAssertEqual(question.label, "Is this a paid partnership or ad?")
        XCTAssertFalse(app.buttons["share-post"].isEnabled)
        app.buttons["post-paid-yes"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 3))
        XCTAssertEqual(element(app, "post-text-input").value as? String ?? "", "")
        app.terminate()

        let normal = composer("normalPublicDraft")
        normal.buttons["share-post"].tap()
        XCTAssertTrue(element(normal, "post-paid-question").waitForNonExistence(timeout: 2))
    }

    func testComposerModerationStates() {
        for appearance in ["light", "dark"] {
            let strikes = composer("strikes", appearance: appearance)
            let summary = strikes.buttons["post-standing-summary"]
            waitFor(summary)
            XCTAssertEqual(summary.label, "1 active strike on your account")
            summary.tap()
            waitFor(element(strikes, "post-strike-0"))
            XCTAssertTrue(element(strikes, "post-strike-0-decision").label.hasPrefix("Harassment or bullying · counts until"))
            XCTAssertTrue(strikes.buttons["post-strike-0-appeal"].exists)
            snapshot(strikes, "\(device)-\(appearance)-post-composer-strikes")
            strikes.terminate()

            let review = composer("suspendedReview", appearance: appearance)
            waitFor(element(review, "post-restriction"))
            XCTAssertTrue(element(review, "post-restriction-text").label.hasPrefix("Your account is suspended until a person has reviewed it."))
            XCTAssertTrue(element(review, "post-restriction-statement").exists)
            XCTAssertFalse(element(review, "post-text-input").isEnabled)
            snapshot(review, "\(device)-\(appearance)-post-composer-suspendedReview")
            review.terminate()

            let paid = composer("paidQuestion", appearance: appearance)
            waitFor(element(paid, "post-paid-question"))
            snapshot(paid, "\(device)-\(appearance)-post-composer-paidQuestion")
            paid.terminate()
        }
    }
}
