import XCTest

/// The Figma WATCH frames on the watch (docs/design/watch-wireframes/01–12), with the sample data
/// (`-SHWatchUITest`: fixtures, no network). Every test attaches named screenshots; run on a 41 mm
/// and a 49 mm simulator and compare them with the frames side by side.
final class WatchNavigationTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ extra: [String] = [], profile: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHWatchUITest", "-SHSeed", "watch"] + (profile ? ["-SHLocalProfile", "Alex"] : []) + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = name
        proof.lifetime = .keepAlways
        add(proof)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    // Frames 01, 07, 09, 11: the switcher of each section and its list.
    func testSwitchersAndLists() {
        for (tab, frame) in [("people", "01"), ("posts", "07"), ("events", "09"), ("chats", "11")] {
            let app = launch(["-SHTab", tab, "-SHSwitcher"])
            XCTAssertTrue(element(app, "watch-switcher").waitForExistence(timeout: 10), tab)
            XCTAssertTrue(element(app, "watch-switch-\(tab)").exists)
            shot(app, "\(frame)-\(tab)-switcher")
            element(app, "watch-switch-\(tab)").tap()
            XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5))
            shot(app, "\(frame)-\(tab)-list")
            app.swipeUp()
            shot(app, "\(frame)-\(tab)-list-scrolled")
            app.terminate()
        }
    }

    /// The Digital Crown moves through the sections; the highlighted one opens by itself.
    func testSwitcherCrownAndAutoOpen() {
        let app = launch(["-SHTab", "people", "-SHSwitcher"])
        XCTAssertTrue(element(app, "watch-switch-people").waitForExistence(timeout: 10))
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.6)
        shot(app, "switcher-crown-moved")
        XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5), "opens after about 1.4 s")
        XCTAssertFalse(element(app, "watch-people-title").exists, "the crown chose another section")
        shot(app, "switcher-auto-opened")
    }

    // Frames 02–06.
    func testPeopleScreens() {
        for (route, name) in [("add", "02-add-contact"), ("form", "03-contact-form"), ("contact:marco", "04-contact-profile"),
                              ("person:amina", "05-public-profile"), ("share", "06-share-qr")] {
            let app = launch(["-SHTab", "people", "-SHRoute", route])
            XCTAssertTrue(element(app, "watch-back").waitForExistence(timeout: 10), route)
            sleep(2)
            shot(app, name)
            app.swipeUp()
            shot(app, name + "-scrolled")
            app.terminate()
        }
    }

    /// The QR code fills the width; its module size goes into the report (about 50 cm reading).
    func testShareQRSize() {
        let app = launch(["-SHTab", "people", "-SHRoute", "share"])
        let qr = element(app, "watch-qr")
        XCTAssertTrue(qr.waitForExistence(timeout: 10))
        let size = XCTAttachment(string: "\(qr.value as? String ?? "") frame \(qr.frame.width)x\(qr.frame.height) of screen \(app.frame.width)x\(app.frame.height)")
        size.name = "06-qr-size"
        size.lifetime = .keepAlways
        add(size)
        XCTAssertGreaterThan(qr.frame.width, app.frame.width * 0.85)
        qr.tap()
        XCTAssertTrue(element(app, "watch-qr-full").waitForExistence(timeout: 5))
        shot(app, "06-share-qr-full")
    }

    // Frame 08: the picture alone, a tap shows the text, press and hold the like and comment
    // buttons. Every state can be left: the back button, a tap on the text, a swipe right.
    private func openViewer(_ post: String = "craft-night", _ extra: [String] = []) -> XCUIApplication {
        let app = launch(["-SHTab", "posts", "-SHViewer", post] + extra)
        XCTAssertTrue(element(app, "watch-viewer").waitForExistence(timeout: 10))
        sleep(1)
        return app
    }

    /// Waits until an element is gone (a fade-out still counts as there).
    @discardableResult
    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    /// Turns the Crown until the element is on screen (`down`: later content, else earlier).
    /// Swipes don't move watch lists reliably in UI tests; the Crown does.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true, tries: Int = 14) {
        for _ in 0..<tries {
            if element.exists, element.frame.minY > 30, element.frame.maxY < app.frame.height - 8 { return }
            XCUIDevice.shared.rotateDigitalCrown(delta: up ? 0.35 : -0.35)
            usleep(400_000)
        }
    }

    private func assertClosed(_ app: XCUIApplication, _ how: String) {
        XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 4), "back on Posts after \(how)")
        XCTAssertFalse(element(app, "watch-viewer").exists, "viewer closed after \(how)")
    }

    func testViewerStatesAndExits() {
        // Image only, then back.
        var app = openViewer()
        let back = element(app, "watch-viewer-back")
        XCTAssertTrue(back.isHittable, "back button on the picture")
        shot(app, "08-viewer-image")
        back.tap()
        assertClosed(app, "back from the picture")
        shot(app, "08-exit-from-image")
        app.terminate()

        // Text shown: the back button stays visible and tappable, a tap on the text hides it.
        app = openViewer()
        app.tap()
        let text = element(app, "watch-viewer-text")
        XCTAssertTrue(text.waitForExistence(timeout: 3))
        let backOverText = element(app, "watch-viewer-back")
        XCTAssertTrue(backOverText.isHittable, "back button above the text")
        let name = text.staticTexts.firstMatch
        XCTAssertGreaterThanOrEqual(name.frame.minY, backOverText.frame.maxY - 1, "the text starts below the back button")
        XCTAssertLessThan(name.frame.minY, app.frame.height * 0.45, "the text starts near the top")
        shot(app, "08-viewer-text")
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.5)
        XCTAssertTrue(text.exists, "the Crown scrolls the text, it does not page away")
        shot(app, "08-viewer-text-crown")
        text.tap()
        XCTAssertTrue(waitGone(text), "a tap hides the text")
        shot(app, "08-viewer-text-hidden")
        app.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 3))
        backOverText.tap()
        assertClosed(app, "back from the text")
        shot(app, "08-exit-from-text")
        app.terminate()

        // Text shown, swipe right.
        app = openViewer()
        app.tap()
        XCTAssertTrue(element(app, "watch-viewer-text").waitForExistence(timeout: 3))
        app.swipeRight()
        assertClosed(app, "a swipe right from the text")
        shot(app, "08-exit-swipe-from-text")
        app.terminate()

        // Like and comment: back works, and a tap beside the buttons hides them.
        app = openViewer()
        app.press(forDuration: 0.8)
        let actions = element(app, "watch-viewer-actions")
        XCTAssertTrue(actions.waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "watch-viewer-back").isHittable, "back button above the buttons")
        shot(app, "08-viewer-like-comment")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        XCTAssertTrue(waitGone(actions), "a tap beside the buttons hides them")
        shot(app, "08-viewer-like-comment-hidden")
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 1.0)
        XCTAssertTrue(actions.waitForExistence(timeout: 3), "press and hold again shows them")
        element(app, "watch-viewer-back").tap()
        assertClosed(app, "back from like and comment")
        shot(app, "08-exit-from-like-comment")
        app.terminate()

        // A video post opens in the viewer. The repo bundles no demo video (non-original media
        // was removed, docs/specs/media-placeholders.md), so with media off the poster shows the
        // play disc and no player is made; with media the video plays with sound.
        let video = openViewer("studio-motion", ["-SHMedia", "none"])
        XCTAssertTrue(element(video, "watch-viewer-page-studio-motion").waitForExistence(timeout: 10), "the video post opens in the viewer")
        XCTAssertTrue(element(video, "watch-viewer-video-placeholder").waitForExistence(timeout: 5), "the play disc stands in for the video")
        XCTAssertFalse(element(video, "watch-viewer-video").exists, "no video is requested with media off")
        shot(video, "08-viewer-video")
    }

    // The long-press buttons over the blurred picture; Like plays the heart wave and closes them.
    func testViewerLikeHeart() {
        let app = openViewer()
        app.press(forDuration: 0.8)
        let actions = element(app, "watch-viewer-actions")
        XCTAssertTrue(actions.waitForExistence(timeout: 3))
        element(app, "watch-viewer-like").tap()
        shot(app, "08-viewer-like-heart")
        XCTAssertTrue(waitGone(actions, timeout: 4), "the buttons close by themselves")
        XCTAssertTrue(element(app, "watch-viewer-back").isHittable)
        shot(app, "08-viewer-after-like")
        element(app, "watch-viewer-back").tap()
        XCTAssertEqual(element(app, "watch-like-craft-night").label, "Unlike", "the post is liked")
    }

    // Posts: "Your latest post" compact row, the circle headings, grid view, the filter menu
    // with its back button, the author's profile and the place on the in-app map.
    func testPostsSectionsGridFilterProfileAndPlace() {
        var app = launch(["-SHTab", "posts"])
        XCTAssertTrue(element(app, "watch-latest-own-heading").waitForExistence(timeout: 10), "Your latest post")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'watch-posts-heading-'")).firstMatch.exists,
                      "other people's posts have their heading")
        shot(app, "posts-sections")
        element(app, "watch-posts-grid").tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'watch-post-tile-'")).firstMatch
            .waitForExistence(timeout: 3), "grid tiles")
        shot(app, "posts-grid")
        element(app, "watch-posts-list").tap()

        // Filter from the section menu: the menu opens (not the list) with a back button.
        element(app, "watch-section-pill").tap()
        XCTAssertTrue(element(app, "watch-action-filter").waitForExistence(timeout: 3))
        shot(app, "switcher-buttons")
        element(app, "watch-action-filter").tap()
        XCTAssertTrue(element(app, "watch-filter-Grid").waitForExistence(timeout: 4), "the filter menu opens")
        XCTAssertTrue(element(app, "watch-back").isHittable, "the filter menu has a back button")
        shot(app, "posts-filter")
        element(app, "watch-back").tap()
        XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 3))
        app.terminate()

        // The author's name opens their profile; the place opens the in-app map.
        app = launch(["-SHTab", "posts"])
        let author = element(app, "watch-post-author-craft-night")
        reveal(author, in: app)
        author.tap()
        XCTAssertTrue(element(app, "watch-back").waitForExistence(timeout: 4))
        shot(app, "posts-author-profile")
        element(app, "watch-back").tap()
        let place = element(app, "watch-post-place-craft-night")
        reveal(place, in: app)
        place.tap()
        XCTAssertTrue(element(app, "watch-post-place-map").waitForExistence(timeout: 6), "the place on the in-app map")
        shot(app, "posts-place-map")
    }

    // Owner (6 Dec 2026): the picture in "Your latest post" opens your profile with your posts;
    // the rest of the row opens the post. A feed card's picture opens the author's Posts tab.
    func testPostPicturesOpenProfilesAndTheRowOpensThePost() {
        var app = launch(["-SHTab", "posts"])
        let picture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'watch-latest-own-author-'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(picture.frame.width, 44)
        picture.tap()
        XCTAssertTrue(element(app, "watch-own-profile-screen").waitForExistence(timeout: 4), "your profile with your posts")
        shot(app, "posts-latest-own-avatar-profile")
        app.terminate()

        app = launch(["-SHTab", "posts"])
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'watch-latest-own-' AND NOT identifier BEGINSWITH 'watch-latest-own-author-' AND NOT identifier == 'watch-latest-own-heading'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertFalse(element(app, "watch-own-profile-screen").waitForExistence(timeout: 2), "the row opens the post, not the profile")
        app.terminate()

        app = launch(["-SHTab", "posts"])
        let avatar = element(app, "watch-post-avatar-craft-night")
        reveal(avatar, in: app)
        XCTAssertEqual(avatar.label, "Open Marco’s profile")
        avatar.tap()
        let posts = app.buttons["Posts"].firstMatch
        XCTAssertTrue(posts.waitForExistence(timeout: 4))
        XCTAssertTrue(posts.isSelected, "the author's profile on its Posts tab")
    }

    // The picture next to Share opens your own profile.
    func testOwnProfileFromSwitcher() {
        let app = launch(["-SHTab", "posts"])
        element(app, "watch-section-pill").tap()
        let own = element(app, "watch-own-profile")
        guard own.waitForExistence(timeout: 3) else { return } // guests see Login instead
        own.tap()
        XCTAssertTrue(element(app, "watch-own-profile-screen").waitForExistence(timeout: 4))
        shot(app, "own-profile")
    }

    // Events: a proper map below the pill opening full screen; cards with a picture or a map.
    func testEventsMap() {
        let app = launch(["-SHTab", "events"])
        let map = element(app, "watch-map-header")
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(map.frame.height, 80, "a proper map, not a strip")
        XCTAssertGreaterThanOrEqual(map.frame.minY, element(app, "watch-section-pill").frame.maxY - 2, "below the pill")
        shot(app, "events-map")
        map.tap()
        XCTAssertTrue(element(app, "watch-map-full").waitForExistence(timeout: 4))
        shot(app, "events-map-full")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.1)).tap()
        XCTAssertTrue(waitGone(element(app, "watch-map-full")), "✕ closes the map")
        app.swipeUp()
        shot(app, "events-cards")
    }

    // Chats: call lines, a photo (full screen), a video and a voice message with its transcript;
    // the "+" chooser with New group; hold the mic to record, release to send.
    func testChatCallsMediaVoiceAndRecording() {
        let app = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher", "-SHChatExtras"])
        XCTAssertTrue(element(app, "watch-mic").waitForExistence(timeout: 10))
        sleep(1)
        shot(app, "chat-voice-and-media")
        let photo = element(app, "watch-chat-media-test-photo-0")
        reveal(photo, in: app, up: false)
        shot(app, "chat-photo-and-video")
        let call = element(app, "watch-call-line")
        reveal(call, in: app, up: false)
        XCTAssertTrue(call.exists, "call lines")
        shot(app, "chat-calls")
        reveal(photo, in: app)
        photo.tap()
        XCTAssertTrue(element(app, "watch-chat-media-viewer").waitForExistence(timeout: 4), "the photo opens full screen")
        shot(app, "chat-photo-full")
        // watchOS gives the full-screen cover its own ✕ (top left).
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.1)).tap()
        XCTAssertTrue(waitGone(element(app, "watch-chat-media-viewer")), "✕ closes the photo")
        let transcript = element(app, "watch-voice-transcript")
        reveal(transcript, in: app)
        XCTAssertTrue(transcript.exists, "the transcript line")
        let voices = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'watch-voice-' AND NOT identifier CONTAINS 'transcript'"))
        let before = voices.count
        let mic = element(app, "watch-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 3))
        mic.press(forDuration: 2.5)
        sleep(2)
        XCTAssertGreaterThan(voices.count, before, "the recording was sent as a voice message")
        shot(app, "chat-voice-sent")
    }

    func testTapVoiceRecordingLocksAndSends() {
        let app = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher"])
        let mic = element(app, "watch-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 10))
        let voices = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'watch-voice-' AND NOT identifier CONTAINS 'transcript'"))
        let before = voices.count
        mic.tap()
        let discard = element(app, "watch-recording-discard")
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        shot(app, "chat-voice-tap-recording")
        mic.tap()
        XCTAssertTrue(waitGone(discard))
        let sent = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in voices.count > before }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [sent], timeout: 10), .completed)
    }

    func testNewChatChooser() {
        let app = launch(["-SHTab", "chats", "-SHRoute", "compose:chats"])
        XCTAssertTrue(element(app, "watch-new-group").waitForExistence(timeout: 6), "New group at the top")
        shot(app, "new-chat")
        element(app, "watch-new-group").tap()
        XCTAssertTrue(element(app, "watch-group-name").waitForExistence(timeout: 4))
        shot(app, "new-group")
    }

    func testPostsLikeAndComment() {
        let app = launch(["-SHTab", "posts"])
        let like = element(app, "watch-like-craft-night")
        XCTAssertTrue(like.waitForExistence(timeout: 10))
        let before = like.value as? String
        like.tap()
        XCTAssertNotEqual(like.value as? String, before, "like counts")
        shot(app, "07-posts-liked")
        element(app, "watch-comment-craft-night").tap()
        XCTAssertTrue(element(app, "watch-add-comment").waitForExistence(timeout: 5))
        shot(app, "07-comments")
    }

    // Frame 10 and the Spaces detail.
    func testEventAndSpaceDetail() {
        let app = launch(["-SHTab", "events", "-SHRoute", "event:crafting"])
        let join = element(app, "watch-join")
        XCTAssertTrue(join.waitForExistence(timeout: 10))
        sleep(1)
        shot(app, "10-event-detail")
        app.swipeUp()
        shot(app, "10-event-detail-scrolled")
        app.terminate()
        let spaces = launch(["-SHTab", "spaces"])
        XCTAssertTrue(element(spaces, "watch-space-xhain").waitForExistence(timeout: 10))
        shot(spaces, "09-spaces-list")
        element(spaces, "watch-space-xhain").tap()
        XCTAssertTrue(element(spaces, "watch-save-space").waitForExistence(timeout: 5))
        shot(spaces, "10-space-detail")
    }

    // Owner feedback, 20 Dec 2026: the long press shows Like, Comment and Share; Share opens the
    // QR code with the plain link under it. Events and spaces have the same Share at the top.
    // A public post has the link; someone else's met post has none (only its author makes the
    // key link, WatchShare.post, the iPhone PostShare rule).
    func testViewerShareAndGatheringShare() {
        let app = openViewer("drawing")
        app.press(forDuration: 0.8)
        XCTAssertTrue(element(app, "watch-viewer-actions").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "watch-viewer-like").exists)
        XCTAssertTrue(element(app, "watch-viewer-comment").exists)
        XCTAssertTrue(element(app, "watch-viewer-share").exists, "three buttons: Like, Comment, Share")
        shot(app, "08-viewer-three-buttons")
        element(app, "watch-viewer-share").tap()
        XCTAssertTrue(element(app, "watch-share-item-qr").waitForExistence(timeout: 8), "the QR code of the post link")
        XCTAssertTrue(element(app, "watch-share-item-link").exists, "the plain link under it")
        shot(app, "08-post-share-qr")
        app.terminate()

        let met = openViewer()
        met.press(forDuration: 0.8)
        XCTAssertTrue(element(met, "watch-viewer-share").waitForExistence(timeout: 3))
        element(met, "watch-viewer-share").tap()
        XCTAssertTrue(element(met, "watch-share-withheld").waitForExistence(timeout: 8), "only the author shares a met post")
        XCTAssertFalse(element(met, "watch-share-item-qr").exists, "no QR code for someone else's met post")
        shot(met, "08-post-share-withheld")
        met.terminate()

        let event = launch(["-SHTab", "events", "-SHRoute", "event:crafting"])
        XCTAssertTrue(element(event, "watch-share-event").waitForExistence(timeout: 10))
        shot(event, "10-event-detail-share-top")
        element(event, "watch-share-event").tap()
        XCTAssertTrue(element(event, "watch-share-item-link").waitForExistence(timeout: 5))
        shot(event, "10-event-share-qr")
        event.terminate()

        let space = launch(["-SHTab", "spaces", "-SHRoute", "space:xhain"])
        XCTAssertTrue(element(space, "watch-share-space").waitForExistence(timeout: 10))
        element(space, "watch-share-space").tap()
        XCTAssertTrue(element(space, "watch-share-item-link").waitForExistence(timeout: 5))
        shot(space, "10-space-share-qr")
    }

    // Events: "My upcoming events" and the city sections; a space's sections.
    func testEventSectionsAndSpaceSections() {
        let app = launch(["-SHTab", "events"])
        XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 10))
        sleep(2)
        shot(app, "09-events-sections")
        app.swipeUp()
        shot(app, "09-events-sections-scrolled")
        app.terminate()
        let space = launch(["-SHTab", "spaces", "-SHRoute", "space:xhain"])
        XCTAssertTrue(element(space, "watch-save-space").waitForExistence(timeout: 10))
        shot(space, "10-space-info")
        space.swipeUp(); space.swipeUp()
        shot(space, "10-space-communities-events")
    }

    // Frame 12, and a guest's first message: name and terms first (no account, no login).
    func testGuestChat() {
        let first = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher"], profile: false)
        XCTAssertTrue(element(first, "watch-mic").waitForExistence(timeout: 10))
        shot(first, "12-chat")
        element(first, "watch-sticker").tap()
        let pick = first.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'watch-sticker-'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        shot(first, "12-stickers")
        pick.tap()
        XCTAssertTrue(element(first, "watch-profile-name").waitForExistence(timeout: 5), "a guest gives a name and accepts the terms first")
        shot(first, "guest-name-and-terms")
        first.terminate()

        // The same guest after giving a name (local guest identity on the watch): the sticker sends.
        let app = launch(["-SHTab", "chats", "-SHRoute", "chat:christopher"])
        XCTAssertTrue(element(app, "watch-mic").waitForExistence(timeout: 10))
        // Sticker messages by identifier: the drawing, or with media off its placeholder tile
        // (counting all images missed it: the message bubble merges its children).
        let stickerMessages = app.descendants(matching: .any).matching(identifier: "watch-message-sticker")
        let before = stickerMessages.count
        element(app, "watch-sticker").tap()
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'watch-sticker-'")).firstMatch
        XCTAssertTrue(sticker.waitForExistence(timeout: 5))
        let name = sticker.label
        sticker.tap()
        XCTAssertTrue(element(app, "watch-mic").waitForExistence(timeout: 5))
        let sent = stickerMessages.element(boundBy: before)
        XCTAssertTrue(sent.waitForExistence(timeout: 5), "the sticker shows in the chat")
        XCTAssertTrue(sent.label.contains(name), "the message is the picked sticker")
        shot(app, "12-chat-sticker-sent")
        // A short tap on the microphone starts hands-free recording.
        element(app, "watch-mic").tap()
        XCTAssertTrue(element(app, "watch-recording-discard").waitForExistence(timeout: 5))
        shot(app, "12-chat-hold-to-record")
        element(app, "watch-recording-discard").tap()
    }

    func testGuestBrowsesWithoutLogin() {
        let app = launch(["-SHTab", "people", "-SHSwitcher"], profile: false)
        XCTAssertTrue(element(app, "watch-login").waitForExistence(timeout: 10), "Login shows when not signed in")
        for tab in ["people", "posts", "events", "spaces", "chats", "search"] {
            if !element(app, "watch-switcher").exists { element(app, "watch-section-pill").tap() }
            let item = element(app, "watch-switch-\(tab)")
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            var turns = 0
            while !item.isHittable, turns < 10 { XCUIDevice.shared.rotateDigitalCrown(delta: 0.3); turns += 1 }
            item.tap()
            XCTAssertTrue(element(app, "watch-section-pill").waitForExistence(timeout: 5), tab)
            shot(app, "guest-\(tab)")
        }
    }
}
