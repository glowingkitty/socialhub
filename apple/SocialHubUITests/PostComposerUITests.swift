// Composer states for posting with media and moderation (fixture demo with the bare-preview
// states of the web's PostComposer.preview.ts, launched with `-SHComposerPreview <variant>`):
// background uploads per tile, a video being prepared, the posting bar, the guideline check,
// a blocked public post with the flagged text highlighted or the flagged image marked "Remove this
// image" (Post waits; the same image attached again is marked by its content hash) and no strike
// information, paused public posting and a suspension saying when posting works again, a
// restored draft, a held post, the quota note near the limit with the limit-reached notes, the
// Post button, the growing field, the 2,200-character counter, the photo-or-video camera and the
// upload-time AI check of a public draft (checking dot, AI label with its hint). Named screenshots match the web reference states in
// frontend/scripts/apple-reference.mjs (post-composer-<variant>).
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx, PostComposer.preview.ts,
// frontend/src/lib/post-quota.ts, frontend/tests/components/post-composer-ai.spec.ts,
// frontend/tests/components/composer-flagged.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostComposerUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func postInput(_ root: XCUIElement) -> XCUIElement {
        let input = root.textViews["post-text-input"].firstMatch
        let singleLine = root.textFields["post-text-input"].firstMatch
        let available = NSPredicate { _, _ in input.exists || singleLine.exists }
        let ready = XCTNSPredicateExpectation(predicate: available, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        return input.exists ? input : singleLine
    }

    private func preview(_ variant: String, appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
        waitFor(element(app, "post-composer"))
        return app
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    func testQuestionnaireDraftAndBallot() {
        snapshots("questionnaire") { app in
            app.buttons["post-poll-edit"].tap()
            let question = element(app, "post-poll-question-0")
            waitFor(question)
            XCTAssertEqual(question.value as? String, "What should we call the neighbourhood garden?")
            XCTAssertTrue(app.buttons["composer-poll-save"].isEnabled)
        }

        let app = preview("questionnaire")
        element(app, "share-post").tap()
        let latest = app.buttons.matching(identifier: "latest-own-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "What should we call the neighbourhood garden?")).firstMatch
        waitFor(latest)
        latest.tap()
        let first = app.buttons["post-poll-choice-0-0"]
        let second = app.buttons["post-poll-choice-1-1"]
        let submit = app.buttons["post-poll-submit"]
        waitFor(submit)
        XCTAssertFalse(submit.isEnabled)
        first.tap()
        XCTAssertFalse(submit.isEnabled)
        second.tap()
        XCTAssertTrue(submit.isEnabled)
        submit.tap()
        waitFor(element(app, "post-poll-saved"))
        XCTAssertTrue(first.isSelected)
        XCTAssertFalse(submit.isEnabled)
        snapshot(app, "\(device)-light-post-poll-voted")
    }

    func testAudioClipDraft() {
        snapshots("audioClip") { app in
            waitFor(app.buttons["post-remove-audio"])
            XCTAssertEqual(postInput(app).value as? String, "Notes from the garden.\n\nThe first seedlings are ready to move outside.")
        }
    }

    func testRecordingAppendsPostTextAndRemovalKeepsIt() {
        let app = launch(section: "posts", extra: ["-SHTestVoice", "-SHTestTranscriber"])
        waitFor(app.buttons["add-fab"])
        waitFor(app.buttons["open-filter"])
        typeText(into: postInput(app), "Notes from the garden.")
        app.buttons["post-record-audio"].tap()
        waitFor(element(app, "voice-timer"))
        app.buttons["post-audio-done"].tap()

        let remove = app.buttons["post-remove-audio"]
        waitFor(remove)
        waitFor(app.buttons["post-audio-play"])
        waitFor(element(app, "post-audio-waveform"))
        let expected = "Notes from the garden.\n\nBring the drill to the workshop on Saturday."
        XCTAssertEqual(postInput(app).value as? String, expected)
        for id in ["add-fab", "open-filter", "toggle-map", "toggle-grid"] {
            XCTAssertFalse(app.buttons[id].exists, "\(id) must not obscure the expanded composer")
        }
        snapshot(app, "\(device)-light-post-audio-draft-inline")

        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["post-audio-play"].exists)
        XCTAssertEqual(postInput(app).value as? String, expected)
        snapshot(app, "\(device)-light-post-audio-draft-removed")
    }

    /// The first post for Everyone with a clip asks once in a bottom sheet: audio, transcript only,
    /// or cancel (web tests/components/post-composer-public-audio.spec.ts).
    func testPublicClipAsksOnceBeforePosting() {
        let app = preview("publicAudioClip")
        let post = app.buttons["share-post"]
        waitFor(post)
        post.tap()
        let sheet = element(app, "public-audio-sheet")
        waitFor(sheet)
        XCTAssertTrue(element(app, "public-audio-notice").label.contains("voices can be copied by AI"))
        snapshot(app, "\(device)-light-post-composer-public-audio")
        element(app, "public-audio-cancel").tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["post-remove-audio"].exists)
        post.tap()
        waitFor(sheet)
        element(app, "public-audio-transcript-only").tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    func testClipForPeopleMetPostsWithoutThePublicNotice() {
        let app = preview("audioClip")
        let post = app.buttons["share-post"]
        waitFor(post)
        post.tap()
        XCTAssertFalse(element(app, "public-audio-sheet").waitForExistence(timeout: 2))
    }

    func testRecordPostAudioAndPlayFromTheFeed() {
        let app = launch(section: "posts", extra: ["-SHTestVoice", "-SHTestTranscriber",
                                                   "-SHComposerPreview", "photoLocation"])
        let photo = app.buttons["Remove photo"].firstMatch
        waitFor(photo)
        typeText(into: postInput(app), "The spring garden is open.")
        let record = element(app, "post-record-audio")
        waitFor(record)
        record.tap()
        let start = element(app, "post-audio-done")
        waitFor(start)
        snapshot(app, "\(device)-light-post-audio-recorder")
        waitFor(element(app, "voice-timer"))
        start.tap()
        waitFor(app.buttons["post-remove-audio"])
        let wave = element(app, "post-audio-waveform")
        waitFor(wave)
        XCTAssertLessThanOrEqual(wave.frame.maxY, postInput(app).frame.minY)
        XCTAssertTrue(photo.exists)
        element(app, "share-post").tap()
        let play = element(app, "post-audio-play")
        waitFor(play)
        XCTAssertEqual(play.label, "Play audio clip")
        play.tap()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pause audio clip"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
        snapshot(app, "\(device)-light-post-audio-playback")
    }

    func testOpeningPostsFromChatsRendersTheComposerToolbar() {
        let app = launch(section: "chats")
        let posts = app.buttons["tab-posts"]
        waitFor(posts)
        XCTAssertFalse(element(app, "post-tool-row").exists)
        posts.tap()

        waitFor(element(app, "posts-list"))
        waitFor(element(app, "post-tool-row"))
        for identifier in ["post-camera", "post-location", "post-audience", "post-more", "post-record-audio"] {
            waitFor(app.buttons[identifier])
        }
        XCTAssertFalse(app.buttons["share-post"].exists)
        snapshot(app, "\(device)-light-posts")

        app.buttons["post-more"].tap()
        waitFor(element(app, "post-scheduled"))
    }

    func testSharedPostControlsAndScheduleSheet() {
        let app = launch(section: "posts")
        let toggle = app.buttons["post-more"]
        let camera = app.buttons["post-camera"]
        let microphone = app.buttons["post-record-audio"]
        let post = app.buttons["share-post"]
        waitFor(toggle)
        XCTAssertEqual(toggle.label, "Add")
        XCTAssertTrue(camera.isHittable)
        XCTAssertTrue(microphone.isHittable)
        XCTAssertFalse(post.exists)
        toggle.tap()

        let scheduled = app.buttons["post-scheduled"]
        waitFor(scheduled)
        XCTAssertEqual(toggle.label, "Close")
        XCTAssertFalse(camera.exists)
        XCTAssertFalse(microphone.exists)
        XCTAssertFalse(element(app, "post-more-options").exists)
        XCTAssertEqual(app.buttons["post-add-photo"].label, "Photo")
        XCTAssertEqual(app.buttons["post-add-media"].label, "File")
        snapshot(app, "\(device)-light-posts-composer-more")
        let strip = app.scrollViews["composer-action-options"]
        if !scheduled.isHittable { strip.swipeLeft() }
        scheduled.tap()
        waitFor(element(app, "composer-schedule"))
        waitFor(app.buttons["schedule-close"])
        app.buttons["schedule-close"].tap()
        XCTAssertTrue(element(app, "composer-schedule").waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Add")

        let text = postInput(app)
        text.tap()
        typeText(into: text, "A draft")
        XCTAssertTrue(post.isEnabled)
        XCTAssertFalse(camera.exists)
        XCTAssertTrue(microphone.exists, "like the web, the microphone stays beside Post once there is a draft")
    }

    /// Several drafts (docs/specs/posting.md "Drafts"; web tests/flows/post-drafts.spec.ts): the
    /// demo keeps them on this device; "…" → Drafts lists them, "New draft" keeps the open one,
    /// Open switches back, Delete asks first.
    func testDemoKeepsSeveralDraftsAndSwitchesBetweenThem() {
        let app = launch(section: "posts")
        let input = postInput(app)
        waitFor(input)
        input.tap()
        input.typeText("First idea for the weekend")
        let openDrafts = {
            self.element(app, "post-more").tap()
            let drafts = self.element(app, "post-drafts")
            self.waitFor(drafts)
            drafts.tap()
            self.waitFor(self.element(app, "post-drafts-sheet"))
        }
        openDrafts()
        XCTAssertEqual(element(app, "post-drafts-note").label, "Kept on this device only.")
        waitFor(app.staticTexts["First idea for the weekend"])
        element(app, "post-drafts-new").tap()
        input.tap()
        input.typeText("Second idea")
        openDrafts()
        waitFor(app.staticTexts["Second idea"])
        XCTAssertEqual(element(app, "post-draft-row").exists, true)
        waitFor(element(app, "post-draft-current"))
        snapshot(app, "\(device)-light-post-drafts")
        element(app, "post-draft-open").tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "First idea for the weekend"), object: input)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        openDrafts()
        app.buttons["Delete draft “Second idea”"].tap()
        element(app, "post-draft-delete-confirm").tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["Second idea"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
    }

    /// Owner bug, 11 Dec 2026: the clip renders inside the latest post card, not below it.
    func testClipSitsInsideTheLatestPostCard() {
        let app = launch(section: "posts", extra: ["-SHTestVoice", "-SHTestTranscriber"])
        let record = element(app, "post-record-audio")
        waitFor(record)
        record.tap()
        let start = element(app, "post-audio-done")
        waitFor(start)
        waitFor(element(app, "voice-timer"))
        start.tap()
        waitFor(app.buttons["post-remove-audio"])
        element(app, "share-post").tap()
        let card = element(app, "latest-own-post")
        let row = card.buttons["latest-own-row"].firstMatch
        let play = card.buttons["post-audio-play"].firstMatch
        waitFor(play)
        waitFor(row)
        XCTAssertLessThanOrEqual(play.frame.maxY, row.frame.minY, "the clip sits above the text inside the card")
        XCTAssertGreaterThanOrEqual(play.frame.minX, card.frame.minX)
        XCTAssertLessThanOrEqual(play.frame.maxX, card.frame.maxX)
    }

    func testOutsideTapCollapsesComposerAndKeepsDraft() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let input = postInput(app)
            waitFor(input)
            let surface = element(app, "post-text-field")
            let collapsedHeight = surface.frame.height
            input.tap()
            typeText(into: input, "A draft that stays")
            XCTAssertGreaterThan(surface.frame.height, collapsedHeight)
            snapshot(app, "\(device)-\(appearance)-post-composer-focused")
            let composer = element(app, "post-composer")
            let outside = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.midX, dy: min(app.frame.maxY * 0.75, composer.frame.maxY + 45)))
            outside.tap()
            let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                abs(surface.frame.height - collapsedHeight) <= 2
            }, object: surface)
            XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 4), .completed)
            XCTAssertEqual(input.value as? String, "A draft that stays")
            snapshot(app, "\(device)-\(appearance)-post-composer-collapsed")
            app.terminate()
        }
    }

    #if os(iOS)
    func testScrollingPastThePostInputDismissesTheKeyboardAndKeepsDraft() {
        let app = launch(section: "posts")
        let input = postInput(app)
        waitFor(input)
        input.tap()
        typeText(into: input, "Keep this draft")
        let keyboard = app.keyboards.firstMatch
        waitFor(keyboard)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        snapshot(app, "\(device)-light-post-composer-scrolled")
        end.press(forDuration: 0.05, thenDragTo: start)
        waitFor(input)
        XCTAssertEqual(input.value as? String, "Keep this draft")
    }
    #endif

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
            waitFor(app.staticTexts["Publishing…"])
            XCTAssertEqual(app.buttons["post-audience"].label, "Audience: Everyone")
        }
    }

    /// A rejected public post names what to change and never mentions strikes (owner decisions,
    /// 30 Nov 2026; web composer-flagged.spec.ts "static states").
    func testBlockedTextIsHighlightedWithoutStrikeInformation() {
        snapshots("blockedText") { app in
            waitFor(element(app, "post-blocked"))
            waitFor(app.staticTexts["This post violates the community guidelines: threat of violence"])
            waitFor(app.staticTexts["It wasn’t published. Change the highlighted text and post again."])
            XCTAssertEqual(postInput(app).value as? String, "I know where you live.")
            let note = element(app, "post-text-flag")
            waitFor(note)
            XCTAssertTrue(note.label.contains("This text breaks the community guidelines: threat of violence."))
            XCTAssertTrue(note.label.contains("It looks like a threat of violence. Change it to post."))
            XCTAssertFalse(app.buttons["share-post"].isEnabled, "Post waits until the text changes")
            XCTAssertTrue(app.links["Community Guidelines"].firstMatch.exists)
            XCTAssertEqual(app.buttons["post-edit-retry"].label, "Edit and try again")
            XCTAssertFalse(element(app, "post-public-note").exists, "no general public-post note while posting")
            XCTAssertNoStrikeText(app)
        }
        let app = preview("blockedText")
        app.buttons["post-discard-post"].tap()
        XCTAssertTrue(element(app, "post-blocked").waitForNonExistence(timeout: 3))
    }

    func testFlaggedImageIsMarkedAndPostWaits() {
        snapshots("flaggedImage") { app in
            waitFor(element(app, "post-media-flagged"))
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "post-media-flagged").count, 1)
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "post-media-preview").count, 2)
            XCTAssertEqual(app.buttons["post-media-flag-remove"].label, "Remove this image")
            let note = element(app, "post-media-flag")
            XCTAssertTrue(note.label.contains("The marked image breaks the community guidelines: graphic violence."))
            XCTAssertTrue(note.label.contains("Remove it to post."))
            waitFor(app.staticTexts["It wasn’t published. Remove the marked image and post again."])
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
            XCTAssertNoStrikeText(app)
        }
    }

    /// Post answers like the server: the attached image is flagged; removing it enables Post; the
    /// same image attached again is marked at once (its content hash) and never sent.
    func testFlagImageOnPostThenTheSameImageAgainIsMarked() {
        let app = launch(appearance: "light", section: "posts", extra: ["-SHComposerPreview", "flagImageOnPost", "-SHTestPostPhoto"])
        waitFor(element(app, "post-composer"))
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(element(app, "post-media-preview"))
        app.buttons["share-post"].tap()
        waitFor(element(app, "post-media-flagged"))
        XCTAssertFalse(app.buttons["share-post"].isEnabled)
        snapshot(app, "\(device)-light-post-composer-flagImageOnPost")
        XCTAssertNoStrikeText(app)
        app.buttons["post-media-flag-remove"].tap()
        XCTAssertTrue(element(app, "post-media-preview").waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["share-post"].isEnabled)
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(element(app, "post-media-flagged"))
        XCTAssertFalse(app.buttons["share-post"].isEnabled, "the same image is caught on this device")
    }

    func testFlagTextOnPostUntilItChanges() {
        let app = preview("flagTextOnPost")
        app.buttons["share-post"].tap()
        let field = postInput(app)
        waitFor(element(app, "post-text-flag"))
        XCTAssertEqual(field.value as? String, "I know where you live.")
        XCTAssertFalse(app.buttons["share-post"].isEnabled)
        snapshot(app, "\(device)-light-post-composer-flagTextOnPost")
        XCTAssertNoStrikeText(app)
        field.tap()
        field.typeText(" See you at the market.")
        XCTAssertTrue(element(app, "post-text-flag").waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["share-post"].isEnabled)
    }

    func testPausedPublicPostingDisablesEveryone() {
        snapshots("publicPaused") { app in
            let everyone = app.buttons["audience-public"]
            waitFor(everyone)
            XCTAssertFalse(everyone.isEnabled)
            XCTAssertTrue(app.buttons["audience-met"].isEnabled)
            let note = element(app, "post-paused-note")
            waitFor(note)
            XCTAssertTrue(note.label.contains("Public posting is paused for your account. You can post publicly again on "))
            XCTAssertTrue(note.label.contains("Details are in Settings → Account and profile → Moderation status."))
            XCTAssertNoStrikeText(app)
        }
    }

    func testSuspendedAccountCannotPost() {
        snapshots("suspended") { app in
            let restriction = element(app, "post-restriction-text")
            waitFor(restriction)
            XCTAssertTrue(restriction.label.hasPrefix("Posting is paused for your account. You can post again on "))
            waitFor(app.staticTexts["You can still read posts and chat. Details are in Settings → Account and profile → Moderation status."])
            XCTAssertFalse(postInput(app).isEnabled)
            XCTAssertFalse(app.buttons["post-add-media"].isEnabled)
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
            XCTAssertNoStrikeText(app)
        }
    }

    /// Strikes are private: the composer never names them.
    private func XCTAssertNoStrikeText(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let strike = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'strike' OR label CONTAINS[c] 'violation within'"))
        XCTAssertEqual(strike.count, 0, "no strike information in the composer", file: file, line: line)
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
    // No always-visible counter (owner decision, 29 Nov 2026): a gentle note only when 2 or fewer
    // posts are left for the audience, a clear message with the reset when none are left.

    func testPlentyLeftShowsNoCounterAtAll() {
        for variant in ["quotaPlenty", "quotaPromo"] {
            snapshots(variant) { app in
                waitFor(postInput(app))
                XCTAssertFalse(element(app, "post-quota").exists)
                XCTAssertFalse(text(app, containing: " left today").exists)
                XCTAssertFalse(text(app, containing: " left this month").exists)
                XCTAssertFalse(text(app, containing: "a launch gift").exists)
                XCTAssertTrue(app.buttons["share-post"].isEnabled)
            }
        }
    }

    func testNearTheLimitAGentleNoteForTheAudience() {
        snapshots("quota") { app in
            let line = element(app, "post-quota")
            waitFor(line)
            XCTAssertEqual(line.label, "2 public posts left today. More tomorrow.")
            XCTAssertTrue(app.buttons["share-post"].isEnabled)
        }
        snapshots("quotaPrivate") { app in
            let line = element(app, "post-quota")
            waitFor(line)
            XCTAssertTrue(line.label.hasPrefix("2 posts to Met and Close friends left this month. More on 1 "))
            XCTAssertTrue(line.label.hasSuffix("."))
        }
    }

    func testUsedUpQuotaIsAClearNoteAndAnotherAudienceStillPosts() {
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
        XCTAssertFalse(element(app, "post-quota").exists, "plenty of posts to Met and Close friends: no note")
    }

    /// Public posts wait for one connection in person; the note says what to do.
    func testPublicPostsWaitForOneMeeting() {
        snapshots("needsMeeting") { app in
            let note = element(app, "post-paused-note")
            waitFor(note)
            XCTAssertTrue(note.label.contains("connect with one person in person first") || app.staticTexts["To post publicly, connect with one person in person first."].exists)
            XCTAssertFalse(app.buttons["share-post"].isEnabled)
        }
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
        XCTAssertFalse(element(app, "post-quota").exists)
        XCTAssertTrue(app.buttons["share-post"].isEnabled)
    }

    /// Videos have their own allowance: a full day of photo units does not block one.
    func testAVideoHasItsOwnAllowance() {
        snapshots("quotaVideo") { app in
            waitFor(element(app, "post-media-preview"))
            XCTAssertEqual(element(app, "post-media-preview").label, "Video preview")
            XCTAssertFalse(element(app, "post-quota-reached").exists)
            XCTAssertTrue(app.buttons["share-post"].isEnabled)
        }
    }

    /// Demo mode: the Free plan is counted in the background, and with plenty left the composer
    /// says nothing about it, before or after sharing (web tests/flows/post-quota.spec.ts).
    func testDemoComposerCountsTheFreePlanQuietly() {
        let app = launch(section: "posts")
        let field = postInput(app)
        waitFor(field)
        XCTAssertFalse(element(app, "post-quota").exists, "no quota note until a post is started")
        field.tap()
        XCTAssertFalse(element(app, "post-quota").waitForExistence(timeout: 1), "299 of 300 left: no note")
        field.typeText("Counting down.")
        app.buttons["share-post"].tap()
        waitFor(app.staticTexts["Counting down."])
        field.tap()
        XCTAssertFalse(element(app, "post-quota").waitForExistence(timeout: 1))
        snapshot(app, "\(device)-light-post-composer-quota-demo")
    }

    // MARK: Composer basics (web tests/components/post-composer-basics.spec.ts)

    /// Post appears as the main action (48pt high, at least 96pt wide) as soon as the draft has content.
    func testPostIsTheClearMainAction() {
        let app = preview("basics")
        let post = app.buttons["share-post"]
        XCTAssertFalse(post.exists)
        snapshot(app, "\(device)-light-post-composer-basics-empty")
        let field = postInput(app)
        typeText(into: field, "Hello")
        waitFor(post)
        XCTAssertTrue(post.isEnabled)
        XCTAssertEqual(post.label, "Post")
        XCTAssertGreaterThanOrEqual(post.frame.height, 48)
        XCTAssertGreaterThanOrEqual(post.frame.width, 96)
        snapshot(app, "\(device)-light-post-composer-basics")
    }

    /// Polls a measured condition; the message says which size or position was wrong.
    private func waitUntil(_ message: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else { return XCTFail(message, file: file, line: line) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// The empty field is one line and doesn't scroll; it opens when focused and grows with all of
    /// its text. Owner, build 14: post text never scrolls inside the field and is never cut, and
    /// it stays whole when the focus goes elsewhere (it showed one line after the Buffer picker).
    func testTheFieldGrowsWithAllOfItsTextAndKeepsItWithoutFocus() {
        let app = preview("basics")
        let field = postInput(app)
        waitFor(field)
        // The drawn field around the text: the text field itself is only as tall as its lines.
        let surface = element(app, "post-text-field")
        waitFor(surface)
        surface.waitUntilStill()
        let collapsed = surface.frame.height
        XCTAssertLessThanOrEqual(collapsed, 60, "collapsed: one line")
        // A finger dragged from the field scrolls the page. `field.swipeUp()` moves only the field's
        // own 22 pt, which iOS takes as a tap (Tier 1 51545832331).
        let start = field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let resting = surface.frame.minY
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -40)))
        XCTAssertEqual(surface.frame.height, collapsed, accuracy: 1, "an empty field doesn't scroll or change")
        app.swipeDown()
        waitUntil("the page is back at its top") { surface.frame.minY >= resting - 1 }
        field.tap()
        waitUntil("the field opens") { surface.frame.height >= 87 }
        let open = surface.frame.height
        field.typeText("one\ntwo\nthree\nfour\nfive")
        waitUntil("the field grows with five lines") { surface.frame.height > open }
        field.typeText((0..<12).map { "\nline \($0)" }.joined())
        waitUntil("the field is as tall as its 17 lines") { surface.frame.height > 300 }
        let focused = surface.frame.height
        // The page follows while writing: the last line and the buttons stay above the keyboard.
        let audience = app.buttons["post-audience"].firstMatch
        if app.keyboards.firstMatch.exists {
            waitUntil("the last line and the buttons are above the keyboard") {
                surface.frame.maxY <= audience.frame.minY && audience.frame.maxY <= app.keyboards.firstMatch.frame.minY
            }
        }
        // Focus elsewhere: close the keyboard the way a picker or sheet takes it.
        audience.tapWhereShown(in: app)
        waitUntil("the field keeps its height without focus") { surface.frame.height >= focused - 1 }
        XCTAssertTrue((field.value as? String ?? "").hasSuffix("line 11"), "the whole text is still there")
    }

    /// Owner, 23 Dec 2026: while writing on a phone, the menu, share and profile buttons covered the
    /// first line. They are gone while the composer is open and back once it closes (web post-composer-focus.spec.ts).
    func testNothingCoversTheTextWhileWriting() throws {
        let app = launch(section: "posts")
        let top = ["open-menu", "share-profile", "my-profile"]
        for id in top { waitFor(app.buttons[id]) }
        try XCTSkipIf(app.windows.firstMatch.frame.width >= 900, "wide windows have the buttons beside the composer")
        let field = postInput(app)
        field.tap()
        field.typeText((0..<14).map { "line \($0)" }.joined(separator: "\n"))
        for id in top + ["add-fab", "open-filter", "toggle-map", "toggle-grid"] {
            XCTAssertTrue(app.buttons[id].waitForNonExistence(timeout: 5), "\(id) covers the text while writing")
        }
        waitUntil("all 14 lines are visible") { self.element(app, "post-text-field").frame.height > 280 }
        snapshot(app, "\(device)-light-post-writing-long")
        app.swipeUp()
        app.swipeUp()
        // Scrolled away, the composer closes; scrolling down also hides the bar, so go back up.
        app.swipeDown()
        app.swipeDown()
        for id in top { waitFor(app.buttons[id]) }
    }

    /// From 2,000 characters a counter; above 2,200 an alert and Post waits.
    func testTheCounterAppearsNearTheLimitAndPostIsBlockedAbove() {
        let app = preview("textLimit")
        let field = postInput(app)
        let post = app.buttons["share-post"]
        waitFor(field)
        XCTAssertFalse(element(app, "post-text-count").exists, "1,999 characters: no counter")
        field.tap()
        field.typeText("a")
        let count = element(app, "post-text-count")
        waitFor(count)
        XCTAssertEqual(count.label, "2,000 / 2,200")
        field.typeText(String(repeating: "a", count: 200))
        XCTAssertEqual(element(app, "post-text-count").label, "2,200 / 2,200")
        XCTAssertTrue(post.isEnabled)
        field.typeText("aaaaa")
        let over = element(app, "post-text-over")
        waitFor(over)
        XCTAssertEqual(over.label, "5 characters over the limit of 2,200. Shorten your post to share it.")
        XCTAssertFalse(post.isEnabled)
        snapshot(app, "\(device)-light-post-composer-text-limit")
    }

    /// The camera offers photo and video (the system camera itself is the OS's; simulators have
    /// none, so the button is forced on with `-SHTestCameraAvailable` and not opened).
    func testTheCameraOffersPhotoAndVideo() {
        let app = launch(section: "posts", extra: ["-SHComposerPreview", "basics", "-SHTestCameraAvailable"])
        let camera = app.buttons["post-camera"]
        waitFor(camera)
        XCTAssertEqual(camera.label, "Take a photo or video")
    }

    // MARK: Upload-time AI check (docs/specs/posting.md "AI labels"; web post-composer-ai.spec.ts)

    func testAPublicDraftShowsTheCheckRunningThenTheAiLabelOnAiMediaOnly() {
        snapshots("aiChecking") { app in
            let dots = app.descendants(matching: .any).matching(identifier: "post-ai-checking")
            waitFor(dots.firstMatch)
            XCTAssertEqual(dots.count, 2)
            XCTAssertEqual(dots.firstMatch.label, "Checking whether it is AI generated")
            XCTAssertFalse(element(app, "post-ai-label").exists)
        }
        snapshots("aiLabelled") { app in
            let labels = app.descendants(matching: .any).matching(identifier: "post-ai-label")
            waitFor(labels.firstMatch)
            XCTAssertEqual(labels.count, 1, "only the AI-generated photo is labelled")
            let label = labels.firstMatch
            XCTAssertEqual(label.label, "AI generated")
            XCTAssertFalse(element(app, "post-ai-checking").exists)
            // Top right of the first tile, next to the remove button.
            let tile = app.descendants(matching: .any).matching(identifier: "post-media-preview").element(boundBy: 0).frame
            let box = label.frame
            XCTAssertLessThan(box.minY - tile.minY, 20)
            XCTAssertLessThan(tile.maxX - box.maxX, 64)
            XCTAssertLessThan(box.maxX, tile.maxX)
        }
    }

    func testDeclaredAiShowsTheExistingLabelWithoutACheckingState() {
        snapshots("aiDeclared") { app in
            let label = element(app, "post-ai-label")
            waitFor(label)
            XCTAssertEqual(label.label, "AI generated")
            XCTAssertFalse(element(app, "post-ai-checking").exists)
        }
    }

    func testMetAndCloseFriendsDraftsNeverShowACheckOrLabel() {
        snapshots("aiPrivate") { app in
            XCTAssertEqual(app.buttons["post-audience"].label, "Audience: Met")
            XCTAssertFalse(element(app, "post-ai-checking").exists)
            XCTAssertFalse(element(app, "post-ai-label").exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
        }
    }

    func testAFailedCheckShowsNothingAlarming() {
        snapshots("aiFailed") { app in
            waitFor(element(app, "post-media-preview"))
            XCTAssertFalse(element(app, "post-ai-checking").exists)
            XCTAssertFalse(element(app, "post-ai-label").exists)
            let alarming = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'fail' OR label CONTAINS[c] 'error'"))
            XCTAssertEqual(alarming.count, 0)
        }
    }

    func testCreatePostSheetSharesTheInlineDraftAndAttachment() {
        let app = launch(section: "posts", extra: ["-SHTestPostDocument"])
        let input = postInput(app)
        waitFor(input)
        // One "Your post" for VoiceOver: a second, frameless copy could not be tapped (22 Dec 2026).
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "post-text-input").count, 1)
        XCTAssertTrue(input.isHittable)
        typeText(into: input, "Workshop plans")
        app.buttons["post-more"].tap()
        app.selectComposerAttachment("Choose File", in: "post-more", button: "post-add-media")
        waitFor(element(app, "post-media-preview"))
        // An open composer on screen hides the + (owner, 23 Dec 2026); scrolled away, the + moves
        // the draft into the sheet (web post-documents.spec.ts).
        let create = app.buttons["add-fab"]
        XCTAssertFalse(create.exists, "the + is hidden while the composer is open")
        for _ in 0..<4 where !create.exists { app.swipeUp() }
        waitFor(create)
        create.tap()

        let sheet = element(app, "post-create-sheet")
        waitFor(sheet)
        let sheetInput = postInput(sheet)
        XCTAssertEqual(sheetInput.value as? String, "Workshop plans")
        waitFor(element(app, "post-media-preview"))
        snapshot(app, "\(device)-light-post-create-sheet")

        sheet.buttons["post-create-close"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Workshop plans")
        waitFor(element(app, "post-media-preview"))
    }

    func testDocumentPostShowsPreviewAndDownload() {
        let app = launch(section: "posts", extra: ["-SHTestPostDocument"])
        let create = app.buttons["add-fab"]
        waitFor(create)
        create.tap()
        waitFor(element(app, "post-create-sheet"))
        app.buttons["post-more"].tap()
        app.selectComposerAttachment("Choose File", in: "post-more", button: "post-add-media")
        let post = app.buttons["share-post"]
        waitFor(post)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: post)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 20), .completed)
        post.tap()
        let latest = app.buttons["latest-own-row"].firstMatch
        waitFor(latest, timeout: 30)
        latest.tap()
        waitFor(app.buttons["post-download-document"])
        XCTAssertTrue(app.staticTexts["Workshop plan.pdf"].exists)
        snapshot(app, "post-document-viewer")
    }

}

extension XCUIElement {
    /// Waits until the element has a real position and stopped moving.
    func waitUntilStill(timeout: TimeInterval = 5) {
        let end = Date().addingTimeInterval(timeout)
        var last = frame
        var same = 0
        repeat {
            Thread.sleep(forTimeInterval: 0.25)
            let now = frame
            // A sheet that is still being put up has a place, loses it and gets it again: one equal reading isn't enough.
            same = now == last && now.minX.isFinite && now.minY.isFinite && !now.isEmpty ? same + 1 : 0
            if same == 3 { return }
            last = now
        } while Date() < end
    }
}
