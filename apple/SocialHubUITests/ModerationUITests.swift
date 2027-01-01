// Moderation UI tests (fixture demo; Kit DemoModeration stands in for the server's check like
// the web's lib/demo-moderation.ts): the report sheet with its immediate answer and the
// follow-ups (hide, block, human review, the stored answer), Edit post with the "· edited" mark
// and a blocked public edit's statement of reasons, comments (options menu, the post author's
// Delete, plain-text links from people who haven't met the author, "Checking…" for public
// comments and a stopped one's statement), a removed post's statement with Appeal and the
// guideline section and the "Hidden: …" line, the suspended-pending-review notice without strike
// details, the paid partnership label, menu toggle and question, Settings → Account and profile →
// Moderation status (strikes are private: listed only there), the attempt rule (one stopped edit
// gives no strike, three do) and a hidden-post notice (banner → the post pinned on your own
// profile with the next step and Appeal). Posts are seeded with `-SHModerationPreview`
// (ModerationPreviewStates.swift), composer states with `-SHComposerPreview`. Named screenshots
// match the web reference states in frontend/scripts/apple-reference.mjs (post-report-sheet-*,
// post-edit-dialog*, post-card-*, post-comments-moderation, post-composer-*).
//
// Web counterparts: frontend/tests/flows/moderation.spec.ts, frontend/tests/components/moderation-ui.spec.ts,
// frontend/src/lib/components/ModerationStatus.preview.ts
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

    func testExpiredReportShowsDateAndOutcomeWithoutReview() {
        let app = seeded("expiredReceipt")
        openMenu(app, post: "seed-expired-report", item: "report")
        waitFor(app.staticTexts["This post doesn’t break the community guidelines"])
        XCTAssertTrue(text(app, containing: "Apr 15, 2026").exists)
        XCTAssertFalse(app.buttons["report-category-harassment"].exists)
        XCTAssertFalse(app.buttons["report-sheet-review"].exists)
        XCTAssertTrue(app.buttons["report-sheet-hide"].isEnabled)
        XCTAssertTrue(app.buttons["Block Rowan"].isEnabled)
        snapshot(app, "\(device)-light-post-report-sheet-expiredReceipt")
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

        // One rejected attempt gives no strike, and strikes are never shown in the composer or on posts.
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'strike'")).count, 0)
        openModerationStatus(app)
        waitFor(element(app, "moderation-no-strikes"))
        XCTAssertEqual(element(app, "moderation-no-strikes").label, "No active strikes.")
    }

    /// Settings → Account and profile → Moderation status (web `openSettings(page, 'Account and profile')`).
    private func openModerationStatus(_ app: XCUIApplication) {
        app.buttons["open-menu"].tap()
        waitFor(element(app, "demo-menu"))
        openSettingsGroup(app, "account")
        app.buttons["menu-moderation-status"].tap()
        waitFor(element(app, "moderation-status"))
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.buttons["Close settings"].firstMatch.tap()
        XCTAssertTrue(element(app, "demo-menu").waitForNonExistence(timeout: 3))
    }

    /// One stopped edit gives no strike, three within 7 days give one, a threat counts at once
    /// (only Settings shows it; web moderation.spec.ts "stopped attempts").
    func testStoppedAttemptsCountOnlyWhenRepeatedOrAThreat() {
        let app = seeded("flows")
        waitFor(element(app, "post-seed-own"))
        func blockedEdit(_ text: String) {
            openMenu(app, post: "seed-own", item: "edit")
            let field = element(app, "post-edit-text")
            waitFor(field)
            field.tap()
            field.press(forDuration: 1.0)
            if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
            field.typeText(text)
            app.buttons["post-edit-save"].tap()
            waitFor(element(app, "post-edit-statement"))
            XCTAssertEqual(element(app, "post-edit-statement-decision").label, "Your edit wasn’t published. Your post shows the previous version.")
            app.buttons["post-edit-cancel"].tap()
            XCTAssertTrue(element(app, "post-edit-dialog").waitForNonExistence(timeout: 3))
        }
        func strikes() -> Int {
            openModerationStatus(app)
            let count = element(app, "moderation-no-strikes").exists ? 0
                : app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'moderation-strike-[0-9]+'")).count
            closeSettings(app)
            return count
        }
        blockedEdit("Buy now: limited offer on sardines!")
        blockedEdit("Free followers for everyone who buys sardines.")
        XCTAssertEqual(strikes(), 0)
        blockedEdit("Click this link for a limited offer.")
        XCTAssertEqual(strikes(), 1)
        blockedEdit("I will hurt you if you take my sardines.")
        XCTAssertEqual(strikes(), 2)
        openModerationStatus(app)
        waitFor(app.staticTexts["3 posts stopped before publishing within 7 days."])
        XCTAssertTrue(text(app, containing: "Threat of violence").exists)
        // A threat freezes at once, with one request for a human review.
        waitFor(element(app, "freeze-title"))
        XCTAssertFalse(element(app, "moderation-restriction").exists)
        app.buttons["freeze-wrong"].tap()
        waitFor(app.buttons["freeze-send"])
        app.buttons["freeze-send"].tap()
        waitFor(element(app, "freeze-review-state"))
        XCTAssertEqual(element(app, "freeze-review-state").label, "You asked for a review. A person will look at it.")
        XCTAssertFalse(app.buttons["freeze-wrong"].exists)
    }

    /// Settings → Moderation status: strikes with when they end and Appeal, the next step, hidden
    /// posts and the rules (web moderation-ui.spec.ts; ModerationStatus.preview.ts states).
    func testModerationStatusListsStrikesNextStepNoticesAndRules() {
        for appearance in ["light", "dark"] {
            let app = seeded("status", appearance: appearance)
            openModerationStatus(app)
            let strike = element(app, "moderation-strike-0")
            waitFor(strike)
            XCTAssertTrue(element(app, "moderation-strike-0-head").label.contains("Harassment or bullying"))
            XCTAssertTrue(element(app, "moderation-strike-0-head").label.contains("Counts until"))
            XCTAssertEqual(element(app, "moderation-strike-0-source").label,
                           "A post or comment of yours was reported and breaks the guidelines.")
            XCTAssertTrue(element(app, "moderation-next-step").label.contains("A second strike within that time means 7 days without public posting"))
            XCTAssertTrue(element(app, "moderation-next-step").label.contains("it is not deleted"))
            XCTAssertTrue(element(app, "moderation-notice-notice-1").label.contains("A post of yours was hidden")
                          || text(app, containing: "A post of yours was hidden").exists)
            XCTAssertTrue(text(app, containing: "Three stopped posts within 7 days count as one strike").exists)
            snapshot(app, "\(device)-\(appearance)-moderation-status")
            if appearance == "light" {
                app.buttons["moderation-strike-0-appeal"].tap()
                waitFor(element(app, "moderation-strike-0-sent"))
            }
            app.terminate()
        }
        let paused = seeded("statusPaused")
        openModerationStatus(paused)
        waitFor(element(paused, "moderation-strike-1"))
        XCTAssertTrue(element(paused, "moderation-restriction-text").label.hasPrefix("Public posting is paused until"))
        waitFor(paused.staticTexts["3 posts stopped before publishing within 7 days."])
        snapshot(paused, "\(device)-light-moderation-status-paused")
        paused.terminate()

        let frozen = seeded("statusFrozen")
        openModerationStatus(frozen)
        waitFor(frozen.buttons["freeze-wrong"])
        snapshot(frozen, "\(device)-light-moderation-status-frozen")
        frozen.terminate()

        let none = launch(section: "posts")
        openModerationStatus(none)
        waitFor(element(none, "moderation-no-strikes"))
        XCTAssertFalse(element(none, "moderation-restriction").exists)
    }

    /// `?moderation=status` (a hidden comment's notice) opens Settings at Moderation status.
    func testModerationStatusLink() {
        let app = launch(section: "posts", extra: ["-SHOpenURL", "https://socialhub-ui-demo.vercel.app/?moderation=status"])
        waitFor(element(app, "settings-subpage-moderation"))
        waitFor(element(app, "moderation-status"))
        app.buttons["moderation-back"].tap()
        waitFor(app.buttons["menu-moderation-status"])
    }

    /// A hidden-post notice: one "Moderation" banner (no content, never who reported it) that opens
    /// the own profile's Posts tab with the post pinned on top, marked, the next step and Appeal;
    /// seen, no banner after a relaunch (web moderation.spec.ts "a hidden-post notice opens …").
    func testHiddenPostNoticeOpensThePinnedPost() {
        let app = seeded("notice")
        let banner = app.buttons["banner-open-moderation-n-1"]
        waitFor(banner)
        XCTAssertTrue(banner.label.hasPrefix("Moderation: Your post was hidden. It breaks the community guidelines. See why and appeal."))
        XCTAssertFalse(banner.label.contains("A post someone reported."))
        snapshot(app, "\(device)-light-moderation-banner")
        banner.tap()
        let pinned = element(app, "hidden-post-seed-hidden")
        waitFor(pinned)
        XCTAssertEqual(element(app, "post-hidden-notice-seed-hidden").label,
                       "Hidden: this post was reported and breaks the community guidelines: Spam or ads")
        let next = element(app, "hidden-post-next-step")
        waitFor(next)
        XCTAssertTrue(next.label.contains("A second strike within that time means 7 days without public posting"))
        XCTAssertTrue(next.label.contains("not deleted"))
        snapshot(app, "\(device)-light-own-profile-hidden-post")
        app.buttons["post-statement-seed-hidden-appeal"].tap()
        waitFor(element(app, "post-statement-seed-hidden-sent"))
        // The profile header shows no strike information.
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'strike' AND NOT (label CONTAINS[c] 'second strike')")).count, 0)
        app.terminate()

        // Seen: no banner after a relaunch.
        let again = launch(section: "posts", extra: ["-SHKeepModeration"])
        waitFor(element(again, "post-composer"))
        XCTAssertTrue(again.buttons["banner-open-moderation-n-1"].waitForNonExistence(timeout: 3))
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

    func testEditDialogExplainsCutoffsAndChangesInMeaning() {
        for (variant, message) in [
            ("expired", "Posts can only be edited for 12 hours."),
            ("engagementLocked", "Editing closes after 5 likes or 3 comments."),
            ("meaningChanged", "Public edits must keep the original meaning."),
        ] {
            let app = seeded(variant)
            openMenu(app, post: variant, item: "edit")
            let field = element(app, "post-edit-text")
            waitFor(field)
            field.tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Meet for tea on Saturday.".count))
            field.typeText("Meet for tea on Sunday.")
            app.buttons["post-edit-save"].tap()
            let error = element(app, "post-edit-error")
            waitFor(error)
            XCTAssertEqual(error.label, message)
            snapshot(app, "\(device)-light-post-edit-dialog-\(variant)")
            app.terminate()
        }
    }

    func testReaderCanOpenEditHistory() {
        let app = seeded("previousVersions")
        openMenu(app, post: "seed-edit-history", item: "history")
        waitFor(element(app, "post-edit-history"))
        let newest = element(app, "post-edit-version-1")
        let first = element(app, "post-edit-version-0")
        waitFor(newest)
        XCTAssertTrue(newest.label.contains("Meet for tea on Saturday around noon."))
        XCTAssertTrue(newest.label.contains("Kiez Café"))
        XCTAssertTrue(first.label.contains("Meet for tea on Saturday."))
        XCTAssertLessThan(newest.frame.minY, first.frame.minY)
        snapshot(app, "\(device)-light-post-edit-history")
        app.buttons["post-edit-history-done"].tap()
        XCTAssertTrue(element(app, "post-edit-history").waitForNonExistence(timeout: 3))
    }

    func testPrivateShareLinkShowsEditHistoryOnly() {
        let app = seeded("sharedHistory")
        waitFor(element(app, "shared-visit"))
        let options = app.buttons["post-options-seed-edit-history"]
        reveal(app, options)
        options.tap()
        let history = app.buttons["post-menu-history"]
        waitFor(history)
        XCTAssertFalse(app.buttons["post-menu-edit"].exists)
        XCTAssertFalse(app.buttons["post-menu-report"].exists)
        history.tap()
        waitFor(element(app, "post-edit-version-1"))
        snapshot(app, "\(device)-light-post-edit-history-shared")
    }

    func testPublicHistoryMenuExposesNoAccountActions() {
        let app = seeded("guestHistory")
        let options = app.buttons["post-options-seed-edit-history"]
        reveal(app, options)
        options.tap()
        let history = app.buttons["post-menu-history"]
        waitFor(history)
        XCTAssertFalse(app.buttons["post-menu-edit"].exists)
        XCTAssertFalse(app.buttons["post-menu-report"].exists)
        history.tap()
        waitFor(element(app, "post-edit-version-1"))
        snapshot(app, "\(device)-light-post-edit-history-guest")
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
            XCTAssertEqual(element(app, "post-hidden-notice-seed-removed").label,
                           "Hidden: this post was reported and breaks the community guidelines: Harassment or bullying")
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'strike' OR label CONTAINS[c] 'reported by'")).count, 0)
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
            XCTAssertTrue(element(app, "post-restriction-text").label.hasPrefix("Posting is paused for your account. You can post again once a person has reviewed it"))
            XCTAssertTrue(element(app, "post-restriction-detail").label.hasPrefix("You can still read posts and chat."))
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'strike'")).count, 0)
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
            // No strike information; only a restriction says when posting works again.
            let review = composer("suspendedReview", appearance: appearance)
            waitFor(element(review, "post-restriction"))
            XCTAssertTrue(element(review, "post-restriction-text").label.hasPrefix("Posting is paused for your account. You can post again once a person has reviewed it"))
            XCTAssertTrue(element(review, "post-restriction-detail").label.contains("Settings → Account and profile → Moderation status"))
            XCTAssertFalse(element(review, "post-standing").exists)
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
