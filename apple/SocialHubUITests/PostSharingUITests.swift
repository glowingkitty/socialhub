// Sharing posts (fixture demo): the share panel, a public post's link, changing who can see
// your post, share links for met and close-friends posts in one tap (link + QR at once, the
// one-time warning beside them, Stop sharing, "Make a new link", the same link on the next
// open), "only the author" for someone else's, and a share link opening the author's profile
// with the post pinned (or the note in the feed that it no longer works).
// Named screenshots match the web reference states in frontend/scripts/apple-reference.mjs
// (posts-actions, posts-share, posts-map-times, post-options-own-menu, post-audience-dialog,
// post-share-one-tap-warning, post-share-link-active, post-share-only-author,
// shared-post-view, shared-post-expired, post-own-icons, post-own-icons-link).
//
// Web counterparts: frontend/tests/flows/posts-actions.spec.ts, posts-sharing.spec.ts and
// apple-reference.mjs.
import XCTest
import UIKit

final class PostSharingUITests: SocialHubUITestCase {
    private let id = "my-workbench-update"
    private let link = "https://socialhub-ui-demo.vercel.app/p/my-workbench-update"

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The latest own post is a compact row above the Posts feed (owner, 5 Dec 2026); its full
    /// card (actions, icons, options) is in the post dialog the row opens (LatestOwnPostUITests).
    @discardableResult
    private func openOwn(_ app: XCUIApplication) -> XCUIElement {
        openLatestOwnPost(app)
        let dialog = element(app, "post-dialog")
        waitFor(dialog)
        waitFor(element(app, "post-\(id)"))
        return dialog
    }

    private func closeOwn(_ app: XCUIApplication) {
        let dialog = element(app, "post-dialog")
        dialog.buttons["Close post"].firstMatch.tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
    }

    func testPostActionsShareAndMapTimeScreenshots() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            openOwn(app)
            let actions = element(app, "post-actions-\(id)")
            waitFor(actions)
            XCTAssertEqual(actions.buttons.count, 3)
            let comment = app.buttons["comments-\(id)"]
            let share = app.buttons["share-\(id)"]
            XCTAssertLessThan(app.buttons["like-\(id)"].frame.midX, comment.frame.midX)
            XCTAssertLessThan(comment.frame.midX, share.frame.midX)
            XCTAssertEqual(comment.label, "1 · Lena")
            // Opened from the row, the post starts with its comments showing; close them for the shot.
            let reply = element(app, "comment-input-\(id)")
            waitFor(reply)
            comment.tap()
            XCTAssertTrue(reply.waitForNonExistence(timeout: 3))
            snapshot(app, "\(device)-\(appearance)-posts-actions")
            comment.tap()
            waitFor(reply)
            share.tap()
            XCTAssertTrue(reply.waitForNonExistence(timeout: 3))
            // Your own met post: the link (with its key) and QR code at once, in one tap.
            waitFor(element(app, "post-share-link"))
            waitFor(app.buttons["post-share-qr"])
            app.buttons["post-share-qr"].tap()
            waitFor(app.buttons["post-share-qr-close"])
            snapshot(app, "\(device)-\(appearance)-posts-fullscreen-qr")
            app.buttons["post-share-qr-close"].tap()
            XCTAssertFalse(app.buttons["post-share-new"].exists)
            // The shared share sheet (bottom sheet) holds the link, QR code and recent chats.
            let panel = element(app, "post-share")
            waitFor(panel)
            let send = app.buttons["post-share-send"]
            XCTAssertFalse(send.isEnabled)
            app.buttons["post-share-recipient-christopher"].tap()
            app.buttons["post-share-recipient-makers"].tap()
            XCTAssertTrue(send.isEnabled)
            snapshot(app, "\(device)-\(appearance)-posts-share")
            send.tap()
            waitFor(app.staticTexts["Sent to Christopher and Friday Makers."])
            XCTAssertFalse(send.isEnabled)
            app.buttons["post-share-close"].tap()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 3))
            closeOwn(app)

            app.buttons["open-filter"].tap()
            let search = app.textFields["search-posts"]
            waitFor(search)
            search.tap()
            typeText(into: search, "labelled the spare tools")
            app.buttons["show-results"].tap()
            app.buttons["toggle-map"].tap()
            let pin = app.buttons["map-pin-\(id)"]
            waitFor(pin)
            XCTAssertFalse((pin.value as? String ?? "").isEmpty)
            snapshot(app, "\(device)-\(appearance)-posts-map-times")
            if UIDevice.current.userInterfaceIdiom == .phone {
                let map = element(app, "posts-map")
                map.pinch(withScale: 0.25, velocity: -2)
                let hiddenTime = NSPredicate { _, _ in
                    pin.exists && (pin.value as? String ?? "").isEmpty
                }
                expectation(for: hiddenTime, evaluatedWith: pin)
                waitForExpectations(timeout: 5)
            }
            app.terminate()
        }
    }

    func testSharedPostLinkOpensPostDetail() {
        let app = launch(extra: ["-SHOpenURL", link])
        waitFor(element(app, "post-detail"))
        waitFor(element(app, "post-\(id)"))
    }

    // MARK: Who can see a post (web posts-sharing.spec.ts, first test)

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    private func openAudienceDialog(_ app: XCUIApplication) -> XCUIElement {
        if !element(app, "post-dialog").exists { openOwn(app) }
        let options = app.buttons["post-options-\(id)"]
        reveal(app, options)
        waitFor(options)
        options.tap()
        let item = app.buttons["post-menu-audience"]
        waitFor(item)
        XCTAssertEqual(item.label, "Change who can see this")
        item.tap()
        let dialog = element(app, "post-audience-dialog")
        waitFor(dialog)
        return dialog
    }

    func testAuthorChangesWhoCanSeeAPostInBothDirections() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            openOwn(app)
            // The author sees the audience as an icon of its own beside the name (not part of it).
            let label = app.buttons["post-audience-icon-\(id)"]
            reveal(app, label)
            waitFor(label)
            XCTAssertEqual(label.label, "People you have met. Change who can see this")
            XCTAssertEqual(label.value as? String, "glyph:people")
            XCTAssertFalse(app.buttons["post-author-\(id)"].label.contains("Met"))

            let options = app.buttons["post-options-\(id)"]
            options.tap()
            waitFor(app.buttons["post-menu-audience"])
            XCTAssertTrue(app.buttons["post-menu-delete"].exists)
            XCTAssertFalse(app.buttons["post-menu-stop-sharing"].exists)
            XCTAssertFalse(app.buttons["post-menu-report"].exists)
            snapshot(app, "\(device)-\(appearance)-post-options-own-menu")
            app.buttons["post-menu-audience"].tap()
            waitFor(element(app, "post-audience-dialog"))
            waitFor(app.staticTexts["Who can see this post?"])
            XCTAssertTrue(app.buttons["post-audience-met"].isSelected)
            XCTAssertFalse(app.buttons["post-audience-change"].isEnabled)
            XCTAssertFalse(element(app, "post-audience-note").exists)
            app.buttons["post-audience-close"].tap()
            let note = element(app, "post-audience-note")
            waitFor(note)
            XCTAssertTrue(note.label.contains("may already have seen it"))
            XCTAssertTrue(app.buttons["post-audience-change"].isEnabled)
            snapshot(app, "\(device)-\(appearance)-post-audience-dialog")
            app.buttons["post-audience-change"].tap()
            XCTAssertTrue(element(app, "post-audience-dialog").waitForNonExistence(timeout: 3))
            waitFor(app.staticTexts["Only your close friends can see your post now."])
            XCTAssertEqual(label.label, "Close friends. Change who can see this")
            XCTAssertEqual(label.value as? String, "glyph:star")

            _ = openAudienceDialog(app)
            app.buttons["post-audience-public"].tap()
            XCTAssertTrue(element(app, "post-audience-note").label.contains("anyone can see it"))
            app.buttons["post-audience-change"].tap()
            waitFor(app.staticTexts["Your post is public now."])
            XCTAssertEqual(label.label, "Public: anyone can see it. Change who can see this")
            XCTAssertEqual(label.value as? String, "glyph:globe")

            // The icon itself opens the same dialog.
            label.tap()
            waitFor(element(app, "post-audience-dialog"))
            app.buttons["post-audience-met"].tap()
            XCTAssertTrue(element(app, "post-audience-note").label.contains("the public copy is removed"))
            app.buttons["post-audience-change"].tap()
            waitFor(app.staticTexts["Only people you’ve met can see your post now."])
            XCTAssertEqual(label.value as? String, "glyph:people")
            app.terminate()
        }
    }

    func testAudienceDialogCancelKeepsTheAudience() {
        let app = launch(section: "posts")
        _ = openAudienceDialog(app)
        app.buttons["post-audience-public"].tap()
        app.buttons["post-audience-cancel"].tap()
        XCTAssertTrue(element(app, "post-audience-dialog").waitForNonExistence(timeout: 3))
        XCTAssertEqual(app.buttons["post-audience-icon-\(id)"].value as? String, "glyph:people")
    }

    // MARK: Share links (web posts-sharing.spec.ts, second to fourth test)

    func testOnlyTheAuthorSharesAnEncryptedPostByLinkAndStoppingEndsIt() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            openOwn(app)
            let share = app.buttons["share-\(id)"]
            reveal(app, share)
            share.tap()
            // One tap: the link and QR code are there at once, with the one-time warning beside them.
            let field = element(app, "post-share-link")
            waitFor(field)
            XCTAssertFalse(app.buttons["post-share-new"].exists)
            let warning = element(app, "post-share-warning")
            waitFor(warning)
            XCTAssertTrue(element(app, "post-share-warning-text").label.contains("Anyone with the link can read this post"))
            XCTAssertLessThan(field.frame.minY, warning.frame.minY)
            waitFor(app.buttons["post-share-qr"])
            snapshot(app, "\(device)-\(appearance)-post-share-one-tap-warning")
            let ok = app.buttons["post-share-warning-ok"]
            XCTAssertEqual(ok.label, "Got it")
            ok.tap()
            XCTAssertTrue(warning.waitForNonExistence(timeout: 3))
            let link = field.value as? String ?? ""
            XCTAssertTrue(link.hasPrefix("https://socialhub-ui-demo.vercel.app/s/demo_my-workbench-update"), link)
            XCTAssertTrue(link.contains("#k="), link)
            waitFor(element(app, "post-share-active"))
            waitFor(app.staticTexts["Shared by link: anyone with it can read this post."])
            let linkIcon = app.buttons["post-link-icon-\(id)"]
            waitFor(linkIcon)
            XCTAssertEqual(linkIcon.label, "Shared by link. Manage the link")
            snapshot(app, "\(device)-\(appearance)-post-share-link-active")
            app.buttons["post-share-copy"].tap()
            XCTAssertEqual(app.buttons["post-share-copy"].label, "Copied")
            XCTAssertEqual(UIPasteboard.general.string, link)

            // The menu offers Stop sharing link now; the panel's Stop sharing asks first.
            app.buttons["post-share-stop"].tap()
            let stop = element(app, "post-stop-sharing-dialog")
            waitFor(stop)
            waitFor(app.staticTexts["Stop sharing this post by link?"])
            XCTAssertTrue(element(app, "post-stop-sharing-body").label.hasPrefix("Every link to this post stops working"))
            app.buttons["post-stop-sharing-keep"].tap()
            XCTAssertTrue(stop.waitForNonExistence(timeout: 3))
            app.buttons["post-share-stop"].tap()
            app.buttons["post-stop-sharing-confirm"].tap()
            waitFor(app.staticTexts["Stopped sharing. Old links no longer work."])
            XCTAssertTrue(app.buttons["post-link-icon-\(id)"].waitForNonExistence(timeout: 3))
            XCTAssertTrue(field.waitForNonExistence(timeout: 3))

            // After stopping, a new link is one tap again, without the warning a second time.
            let again = app.buttons["post-share-new"]
            waitFor(again)
            XCTAssertEqual(again.label, "Make a new link")
            again.tap()
            waitFor(element(app, "post-share-link"))
            XCTAssertFalse(element(app, "post-share-warning").exists)
            XCTAssertTrue((element(app, "post-share-link").value as? String ?? "").contains("#k="))

            // Closing and opening Share again shows the same link (kept for the session).
            let shown = element(app, "post-share-link").value as? String ?? ""
            share.tap()
            XCTAssertTrue(element(app, "post-share-link").waitForNonExistence(timeout: 3))
            share.tap()
            waitFor(element(app, "post-share-link"))
            XCTAssertEqual(element(app, "post-share-link").value as? String, shown)
            share.tap()

            // And the post options stop it too.
            app.buttons["post-options-\(id)"].tap()
            let menuStop = app.buttons["post-menu-stop-sharing"]
            waitFor(menuStop)
            XCTAssertEqual(menuStop.label, "Stop sharing link")
            menuStop.tap()
            app.buttons["post-stop-sharing-confirm"].tap()
            XCTAssertTrue(app.buttons["post-link-icon-\(id)"].waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    func testOthersNeverGetALinkForAnEncryptedPostButCanSharePublicPosts() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let share = app.buttons["share-craft-night"]
            reveal(app, share)
            share.tap()
            let eligible = app.buttons["post-share-recipient-lena"]
            waitFor(eligible)
            XCTAssertFalse(app.buttons["post-share-recipient-makers"].exists)
            waitFor(element(app, "post-audience-label-craft-night"))
            XCTAssertFalse(element(app, "post-share-link").exists)
            XCTAssertFalse(app.buttons["post-share-new"].exists)
            XCTAssertFalse(element(app, "post-share-making").exists)
            XCTAssertFalse(app.buttons["post-share-qr"].exists)
            snapshot(app, "\(device)-\(appearance)-post-share-mutuals")
            share.tap()
            app.buttons["post-options-craft-night"].tap()
            waitFor(app.buttons["post-menu-report"])
            XCTAssertFalse(app.buttons["post-menu-audience"].exists)
            app.buttons["post-menu-report"].tap()
            app.buttons["report-cancel"].tap()

            let open = app.buttons["share-drawing"]
            reveal(app, open)
            open.tap()
            let field = element(app, "post-share-link")
            waitFor(field)
            XCTAssertEqual(field.value as? String, "https://socialhub-ui-demo.vercel.app/p/drawing")
            waitFor(app.buttons["post-share-qr"])
            app.terminate()
        }
    }

    func testFullscreenShareAndReport() {
        let app = launch(appearance: "light", section: "posts")
        let photo = app.buttons["post-media-drawing"]
        reveal(app, photo)
        photo.tap()
        let share = app.buttons["media-share"]
        waitFor(share)
        share.tap()
        let qr = app.buttons["post-share-qr"]
        waitFor(qr)
        XCTAssertTrue(app.frame.contains(qr.frame))
        snapshot(app, "\(device)-light-fullscreen-share")
        app.buttons["media-close-share"].tap()
        app.buttons["post-options-drawing"].tap()
        app.buttons["post-menu-report"].tap()
        waitFor(app.buttons["report-cancel"])
        snapshot(app, "\(device)-light-fullscreen-report")
    }

    func testSignedOutPublicFeedShowsLocationCrosspostsGridAndMapPin() {
        let app = launch(appearance: "light", section: "posts", extra: ["-SHGuestPreview", "-SHPublicPostsPreview"])
        waitFor(app.staticTexts["Berlin"].firstMatch)
        waitFor(element(app, "public-crosspost-links"))
        snapshot(app, "\(device)-light-guest-public-heading")
        app.buttons["toggle-grid"].tap()
        waitFor(app.buttons["post-tile-guest-1"])
        app.buttons["toggle-grid"].tap()
        app.buttons["post-location-guest-1"].tap()
        let pin = app.buttons["map-pin-guest-1"]
        waitFor(pin)
        snapshot(app, "\(device)-light-guest-public-map")
        pin.tap()
        waitFor(element(app, "post-dialog"))
    }

    func testGatheringShareOffersTheSameChatAndPublishingChoices() {
        let cases = [("event", "crafting", "events"), ("space", "xhain", "spaces"), ("project", "repair-library", "profile")]
        for (kind, id, section) in cases {
            let url = "https://socialhub-ui-demo.vercel.app/?panel=\(kind)%3A\(id)"
            let app = launch(appearance: "light", section: section, extra: ["-SHOpenURL", url])
            let share = app.buttons["share-\(kind)"]
            reveal(app, share)
            share.tap()
            waitFor(app.buttons["post-share-recipient-makers"])
            waitFor(app.buttons["share-repost"])
            waitFor(app.buttons["share-quote"])
            snapshot(app, "\(device)-light-share-\(kind)")
            app.terminate()
        }
    }

    // MARK: The link viewer

    func testASharedLinkShowsThePostPlainlyAndAStoppedLinkSaysSo() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            // The sample post and its link survive the relaunch (a test repository on disk).
            let persistence = UUID().uuidString
            let author = launch(appearance: appearance, section: "posts", extra: ["-SHShareLinkWarned", "-SHPostPersistence", persistence])
            openOwn(author)
            let share = author.buttons["share-\(id)"]
            reveal(author, share)
            share.tap()
            // One tap; seen before: no warning this time.
            let field = element(author, "post-share-link")
            waitFor(field)
            XCTAssertFalse(element(author, "post-share-warning").exists)
            let link = field.value as? String ?? ""
            XCTAssertTrue(link.contains("#k="), link)
            author.terminate()

            // Opening the link (a cold launch with the URL, as a universal link arrives): the
            // author's profile opens on its Posts tab with the post pinned at the top, highlighted
            // briefly, plainly (no audience, likes, comments, share or options), then the author's
            // other posts, the shared one not twice (web shared-visit.ts).
            let viewer = launch(appearance: appearance, section: "posts", extra: ["-SHOpenURL", link, "-SHPostPersistence", persistence])
            let screen = element(viewer, "shared-visit")
            waitFor(screen)
            XCTAssertEqual(screen.value as? String, "Highlighted")
            waitFor(viewer.staticTexts["Shared with you via link"])
            XCTAssertTrue(element(viewer, "own-profile").exists, "the author's profile (here your own)")
            let card = element(viewer, "post-\(id)")
            waitFor(card)
            XCTAssertEqual(viewer.descendants(matching: .any).matching(identifier: "post-\(id)").count, 1, "not listed twice")
            XCTAssertTrue(card.staticTexts["I labelled the spare tools and left them on the shared workbench for the next repair meetup."].exists)
            XCTAssertFalse(card.buttons["post-audience-icon-\(id)"].exists)
            XCTAssertFalse(card.buttons["post-link-icon-\(id)"].exists)
            XCTAssertFalse(card.buttons["like-\(id)"].exists)
            XCTAssertFalse(card.buttons["comments-\(id)"].exists)
            XCTAssertFalse(card.buttons["share-\(id)"].exists)
            XCTAssertFalse(card.buttons["post-options-\(id)"].exists)
            for text in ["Close friends", "People you have met", "Public"] { XCTAssertFalse(screen.staticTexts[text].exists, text) }
            let other = element(viewer, "post-my-community-note")
            for _ in 0..<6 where !other.exists { viewer.swipeUp() }
            waitFor(other)
            XCTAssertLessThan(screen.frame.minY, other.frame.minY)
            snapshot(viewer, "\(device)-\(appearance)-shared-post-view")
            let highlightOver = NSPredicate { _, _ in (screen.value as? String ?? "") != "Highlighted" }
            expectation(for: highlightOver, evaluatedWith: screen)
            waitForExpectations(timeout: 6)
            // Back: the main Posts section.
            let back = viewer.buttons["profile-back"].exists ? viewer.buttons["profile-back"] : viewer.buttons["breadcrumb"]
            for _ in 0..<8 where !back.isHittable { viewer.swipeDown() }
            back.tap()
            waitFor(viewer.buttons["post-audience"])
            XCTAssertFalse(element(viewer, "shared-visit").exists)

            // The author stops sharing: the same link no longer works.
            openOwn(viewer)
            let options = viewer.buttons["post-options-\(id)"]
            reveal(viewer, options)
            options.tap()
            viewer.buttons["post-menu-stop-sharing"].tap()
            viewer.buttons["post-stop-sharing-confirm"].tap()
            waitFor(viewer.staticTexts["Stopped sharing. Old links no longer work."])
            viewer.terminate()
            let stopped = launch(appearance: appearance, section: "posts", extra: ["-SHOpenURL", link, "-SHPostPersistence", persistence])
            waitFor(element(stopped, "shared-visit-expired"))
            waitFor(stopped.staticTexts["This link doesn’t work anymore"])
            stopped.terminate()
        }
    }

    func testAnUnknownOrCutOffShareLinkSaysItNoLongerWorks() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            // The note sits at the top of the Posts feed, the normal feed below; Dismiss removes it.
            let app = launch(appearance: appearance, extra: ["-SHOpenURL", "https://socialhub-ui-demo.vercel.app/s/demo_unknown-post___"])
            let note = element(app, "shared-visit-expired")
            waitFor(note)
            waitFor(app.staticTexts["This link doesn’t work anymore"])
            waitFor(app.staticTexts["The person who shared it may have stopped sharing, or the link was cut off. Ask them for a new link."])
            waitFor(element(app, "latest-own-post"))
            XCTAssertLessThan(note.frame.minY, element(app, "latest-own-post").frame.minY)
            XCTAssertEqual(app.buttons["shared-visit-dismiss"].label, "Dismiss")
            snapshot(app, "\(device)-\(appearance)-shared-post-expired")
            app.buttons["shared-visit-dismiss"].tap()
            XCTAssertTrue(note.waitForNonExistence(timeout: 3))
            app.terminate()
        }
        // The real post's link without its key (cut off at the #) never opens it.
        let cut = launch(extra: ["-SHOpenURL", "https://socialhub.glowingkitty.com/s/demo_my-workbench-update"])
        waitFor(element(cut, "shared-visit-expired"))
    }

    // MARK: Author-only icons, one icon language, names by audience (29 Nov 2026;
    // web tests/flows/posts-sharing.spec.ts, post-names.spec.ts)

    func testTheLinkIconOpensTheSharePanelWithStopSharing() {
        let app = launch(section: "posts", extra: ["-SHShareLinkWarned"])
        openOwn(app)
        let share = app.buttons["share-\(id)"]
        reveal(app, share)
        share.tap()
        waitFor(element(app, "post-share-link"))
        share.tap()
        XCTAssertTrue(element(app, "post-share-link").waitForNonExistence(timeout: 3))
        let icon = app.buttons["post-link-icon-\(id)"]
        waitFor(icon)
        icon.tap()
        waitFor(app.buttons["post-share-stop"])
        snapshot(app, "\(device)-light-post-own-icons-link")
    }

    func testOthersNeverSeeAnAudienceAndTheAuthorsIconsMatchTheComposerPicker() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let other = element(app, "post-craft-night")
            reveal(app, other)
            waitFor(other)
            XCTAssertFalse(app.buttons["post-audience-icon-craft-night"].exists, "someone else's post shows no audience")
            for text in ["Close friends", "People you have met", "Public", "● Met", "◎ Public"] {
                XCTAssertFalse(other.staticTexts[text].exists, text)
            }
            for _ in 0..<12 where !app.buttons["latest-own-row"].firstMatch.isHittable { app.swipeDown() }
            openOwn(app)
            let ownIcon = app.buttons["post-audience-icon-\(id)"].value as? String
            XCTAssertEqual(ownIcon, "glyph:people")
            closeOwn(app)
            for _ in 0..<12 where !app.buttons["post-audience"].isHittable { app.swipeDown() }
            let trigger = app.buttons["post-audience"]
            waitFor(trigger)
            XCTAssertEqual(trigger.value as? String, "glyph:people")
            trigger.tap()
            // One icon language: the same glyph per audience in the picker and on the post.
            for (value, glyph) in [("met", "people"), ("close", "star")] {
                let option = app.buttons["audience-\(value)"]
                waitFor(option)
                XCTAssertEqual(option.value as? String, "glyph:\(glyph)", value)
            }
            if app.buttons["audience-public"].exists { XCTAssertEqual(app.buttons["audience-public"].value as? String, "glyph:globe") }
            // The own (met) post's icon, read in the post dialog it opens in from its row.
            XCTAssertEqual(ownIcon, app.buttons["audience-met"].value as? String)
            snapshot(app, "\(device)-\(appearance)-post-own-icons")
            app.terminate()
        }
    }

    func testPostsShowTheNameTheirAudienceSees() {
        let app = launch(section: "posts")
        // A met post: the private name; the latest own post (met, opened from its row): the own private name.
        openOwn(app)
        let mine = app.buttons["post-author-\(id)"]
        waitFor(mine)
        XCTAssertTrue(mine.label.hasPrefix("Alex,"), mine.label)
        closeOwn(app)
        let marco = app.buttons["post-author-craft-night"]
        reveal(app, marco)
        XCTAssertTrue(marco.label.hasPrefix("Marco,"), marco.label)
        // A public post by Lena: her username.
        let lena = app.buttons["post-author-drawing"]
        reveal(app, lena)
        XCTAssertTrue(lena.label.hasPrefix("lena,"), lena.label)
    }
}
