// Composer states for posting with media and moderation (fixture demo with the bare-preview
// states of the web's PostComposer.preview.ts, launched with `-SHComposerPreview <variant>`):
// background uploads per tile, a video being prepared, the posting bar, the guideline check,
// a blocked public post with each strike sentence, paused public posting, a suspension, a
// restored draft, a held post, and the plan's quota line with its limit-reached notes. Named screenshots match the web reference states in
// frontend/scripts/apple-reference.mjs (post-composer-<variant>).
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx, PostComposer.preview.ts,
// frontend/src/lib/post-quota.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostComposerUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func preview(_ variant: String, appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
        waitFor(element(app, "post-composer"))
        return app
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    /// Light and dark screenshots of one state, after `check` ran on the light one.
    private func snapshots(_ variant: String, check: (XCUIApplication) -> Void) {
        for appearance in ["light", "dark"] {
            let app = preview(variant, appearance: appearance)
            if appearance == "light" { check(app) }
            snapshot(app, "\(device)-\(appearance)-post-composer-\(variant)")
            app.terminate()
        }
    }

    func testUploadingTilesShowProgressPerFile() {
        snapshots("uploading") { app in
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "post-media-preview").count, 2)
            let progress = app.descendants(matching: .any).matching(identifier: "post-tile-progress")
            waitFor(progress.firstMatch)
            XCTAssertEqual(progress.element(boundBy: 0).label, "Uploading…")
            XCTAssertEqual(progress.element(boundBy: 0).value as? String, "38%")
            XCTAssertEqual(progress.element(boundBy: 1).label, "Waiting…")
            XCTAssertTrue(app.buttons["Remove photo"].firstMatch.isEnabled)
            XCTAssertTrue(app.buttons["share-post"].isEnabled)
        }
    }

    func testPreparingVideoShowsItsProgress() {
        snapshots("preparingVideo") { app in
            waitFor(element(app, "post-media-preparing"))
            let progress = element(app, "post-tile-progress")
            XCTAssertEqual(progress.label, "Preparing video…")
            XCTAssertEqual(progress.value as? String, "42%")
            XCTAssertTrue(app.buttons["Stop preparing video"].exists)
            XCTAssertFalse(app.buttons["post-add-media"].isEnabled, "one attachment is prepared at a time")
        }
    }

    func testPostingBarShowsTheUpload() {
        snapshots("posting") { app in
            let bar = element(app, "post-posting-bar")
            waitFor(bar)
            XCTAssertEqual(bar.value as? String, "Uploading photo 2 of 2… 71%")
            waitFor(app.staticTexts["Uploading photo 2 of 2… 71%"])
            XCTAssertEqual(app.buttons["share-post"].label, "Posting…")
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
            XCTAssertTrue(element(app, "post-upload-done").exists, "the first photo is uploaded")
        }
    }

    func testPublicPostIsCheckedAgainstTheGuidelines() {
        snapshots("checking") { app in
            waitFor(app.staticTexts["Checking against the community guidelines…"])
            XCTAssertEqual(app.buttons["post-audience"].label, "Audience: Everyone")
        }
    }

    func testBlockedPostStaysWithTheWarningStrike() {
        snapshots("blockedWarning") { app in
            waitFor(element(app, "post-blocked"))
            waitFor(app.staticTexts["This post violates the community guidelines: threat of violence"])
            waitFor(app.staticTexts["The post threatens another person with violence."])
            waitFor(app.staticTexts["This is a warning. Another violation within 30 days pauses public posting for 7 days."])
            XCTAssertTrue(app.links["Community Guidelines"].firstMatch.exists)
            XCTAssertTrue(app.buttons["post-edit-retry"].isEnabled)
            XCTAssertEqual(app.buttons["post-edit-retry"].label, "Edit and try again")
            XCTAssertEqual((element(app, "post-text-input").value as? String), "I know where you live.")
            XCTAssertFalse(element(app, "post-public-note").exists, "the warning replaces the public note")
        }
        let app = preview("blockedWarning")
        app.buttons["post-discard-post"].tap()
        XCTAssertTrue(element(app, "post-blocked").waitForNonExistence(timeout: 3))
        XCTAssertFalse(element(app, "post-media-preview").exists)
    }

    func testBlockedPostWithPausedPublicPosting() {
        snapshots("blockedPaused") { app in
            waitFor(element(app, "post-blocked"))
            let strike = element(app, "post-strike")
            waitFor(strike)
            XCTAssertTrue(strike.label.hasPrefix("Public posting is paused until "))
            XCTAssertTrue(strike.label.hasSuffix(". One more violation within 30 days suspends your account."))
        }
    }

    func testPausedPublicPostingDisablesEveryone() {
        snapshots("publicPaused") { app in
            let everyone = app.buttons["audience-public"]
            waitFor(everyone)
            XCTAssertFalse(everyone.isEnabled)
            XCTAssertTrue(app.buttons["audience-met"].isEnabled)
            let note = element(app, "post-paused-note")
            waitFor(note)
            XCTAssertTrue(note.label.contains("after two violations."))
            XCTAssertTrue(note.label.contains("One more violation within 30 days suspends your account."))
        }
    }

    func testSuspendedAccountCannotPost() {
        snapshots("suspended") { app in
            let restriction = element(app, "post-restriction")
            waitFor(restriction)
            XCTAssertTrue(restriction.label.hasPrefix("Your account is suspended until "))
            XCTAssertTrue(restriction.label.hasSuffix(". You can still read posts and chat."))
            XCTAssertFalse(element(app, "post-text-input").isEnabled)
            XCTAssertFalse(app.buttons["post-add-media"].isEnabled)
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
        }
    }

    func testRestoredDraftCanBeDiscarded() {
        snapshots("restored") { app in
            waitFor(app.staticTexts["Your post wasn’t finished. It’s still here."])
            XCTAssertEqual(app.buttons["post-discard-draft"].label, "Discard draft")
            XCTAssertEqual(element(app, "post-tile-progress").label, "Uploading…")
        }
        let app = preview("restored")
        app.buttons["post-discard-draft"].tap()
        XCTAssertTrue(element(app, "post-restored").waitForNonExistence(timeout: 3))
        XCTAssertFalse(element(app, "post-media-preview").exists)
        XCTAssertFalse(app.buttons["share-post"].isEnabled)
    }

    func testHeldPostWaitsForReview() {
        snapshots("held") { app in
            waitFor(app.staticTexts["Your post is waiting for review. Only you can see it until then."])
        }
    }

    // MARK: Plan quotas (web post-quota.ts; tests/components/post-composer-quota.spec.ts)

    func testQuotaLineShowsWhatIsLeftForTheAudience() {
        snapshots("quota") { app in
            let line = element(app, "post-quota")
            waitFor(line)
            XCTAssertEqual(line.label, "9 of 10 public posts left today · 3 of 5 public photos left today")
            XCTAssertTrue(app.buttons["share-post"].isEnabled)
        }
        snapshots("quotaPrivate") { app in
            let line = element(app, "post-quota")
            waitFor(line)
            XCTAssertEqual(line.label, "259 of 300 posts to Met and Close friends left this month · 26 of 30 photos and videos left today")
        }
        snapshots("quotaPromo") { app in
            let line = element(app, "post-quota")
            waitFor(line)
            XCTAssertTrue(line.label.hasPrefix("Plus until "))
            XCTAssertTrue(line.label.hasSuffix(", a launch gift. 19 of 20 public posts left today · 10 of 10 public photos left today"))
        }
    }

    func testUsedUpQuotaIsAFriendlyNoteAndAnotherAudienceStillPosts() {
        snapshots("quotaReached") { app in
            let note = element(app, "post-quota-reached")
            waitFor(note)
            XCTAssertEqual(note.label, "You’ve shared all 10 public posts for today. You can post publicly again tomorrow, or share this with Met or Close friends now. Your draft is still here.")
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
            XCTAssertFalse(element(app, "post-quota").exists)
        }
        let app = preview("quotaReached")
        app.buttons["post-audience"].tap()
        app.buttons["audience-met"].tap()
        XCTAssertTrue(element(app, "post-quota-reached").waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["share-post"].isEnabled)
        let line = element(app, "post-quota")
        waitFor(line)
        XCTAssertEqual(line.label, "300 of 300 posts to Met and Close friends left this month")
    }

    func testTooManyPublicPhotosNameWhatIsLeft() {
        snapshots("quotaMediaReached") { app in
            let note = element(app, "post-quota-reached")
            waitFor(note)
            XCTAssertEqual(note.label, "This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.")
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
        }
        let app = preview("quotaMediaReached")
        app.buttons["Remove photo"].firstMatch.tap()
        XCTAssertTrue(element(app, "post-quota-reached").waitForNonExistence(timeout: 3))
        XCTAssertEqual(element(app, "post-quota").label, "10 of 10 public posts left today · 1 of 5 public photos left today")
        XCTAssertTrue(app.buttons["share-post"].isEnabled)
    }

    /// Demo mode: the Free plan counts down as posts are shared (web tests/flows/post-quota.spec.ts).
    func testDemoComposerCountsDownTheFreePlan() {
        let app = launch(section: "posts")
        let field = element(app, "post-text-input")
        waitFor(field)
        XCTAssertFalse(element(app, "post-quota").exists, "no quota line until a post is started")
        field.tap()
        let line = element(app, "post-quota")
        waitFor(line)
        XCTAssertEqual(line.label, "300 of 300 posts to Met and Close friends left this month")
        field.typeText("Counting down.")
        app.buttons["share-post"].tap()
        waitFor(app.staticTexts["Counting down."])
        field.tap()
        let counted = expectation(for: NSPredicate(format: "label == %@", "299 of 300 posts to Met and Close friends left this month"),
                                  evaluatedWith: element(app, "post-quota"))
        wait(for: [counted], timeout: 5)
        snapshot(app, "\(device)-light-post-composer-quota-demo")
    }
}
