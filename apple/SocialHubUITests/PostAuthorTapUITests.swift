// Regression (owner, 30 Nov 2026): the author's name and avatar always open the author's
// profile: in the feed, the map's post dialog, the full-screen viewer, a profile's Posts tab (its
// list, its viewer and its map) and on a shared-link post pinned on the author's profile. Only
// the audience icon (change-audience dialog) and the share-link icon (share panel with Stop
// sharing) have their own actions. Written, not run (no Apple test runs, owner rule 28 Nov 2026).
// Web counterpart: frontend/tests/flows/author-tap.spec.ts.
import XCTest

final class PostAuthorTapUITests: SocialHubUITestCase {
    /// The latest own post: a compact row above the Posts feed that opens its full card in the
    /// post dialog (LatestOwnPostUITests), where its icons and name are.
    private let own = "my-workbench-update"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    /// The avatar (the 47pt photo at the row's start) or the name (first line beside it).
    private func tap(_ part: String, of author: XCUIElement) {
        let start = author.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        if part == "avatar" {
            start.withOffset(CGVector(dx: 23, dy: 0)).tap()
        } else {
            author.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.3)).withOffset(CGVector(dx: 80, dy: 0)).tap()
        }
    }

    /// Someone's profile is shown with their name in the header.
    private func expectProfile(_ app: XCUIApplication, named name: String, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element(app, "person-profile"), file: file, line: line)
        let header = element(app, "profile-name")
        waitFor(header, file: file, line: line)
        XCTAssertTrue(header.label.localizedCaseInsensitiveContains(name), header.label, file: file, line: line)
    }

    func testInTheFeedTheNameAndTheAvatarOpenTheAuthorsProfile() {
        for part in ["name", "avatar"] {
            let app = launch(section: "posts")
            let marco = app.buttons["post-author-craft-night"]
            reveal(app, marco)
            waitFor(marco)
            tap(part, of: marco)
            expectProfile(app, named: "Marco")
            app.terminate()
        }
        // A public post by Lena: her profile, not someone else's.
        let app = launch(section: "posts")
        let lena = app.buttons["post-author-drawing"]
        reveal(app, lena)
        tap("name", of: lena)
        expectProfile(app, named: "lena")
    }

    func testTheMapsPostDialogClosesAndOpensTheAuthorsProfile() {
        let app = launch(section: "posts")
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-map"))
        let pin = app.buttons["map-pin-craft-night"]
        waitFor(pin)
        pin.tap()
        let dialog = element(app, "post-dialog")
        waitFor(dialog)
        let author = dialog.buttons["post-author-craft-night"]
        waitFor(author)
        tap("avatar", of: author)
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3), "the dialog gives way to the profile")
        expectProfile(app, named: "Marco")
    }

    func testTheViewersAuthorRowClosesTheViewerAndOpensTheProfile() {
        let app = launch(section: "posts")
        let media = app.buttons["post-media-demo-post-folded-light"]
        reveal(app, media)
        waitFor(media)
        media.tap()
        let author = app.buttons["media-author"]
        waitFor(author)
        author.tap()
        XCTAssertTrue(app.buttons["close-media"].waitForNonExistence(timeout: 3))
        expectProfile(app, named: "Marco")
    }

    /// The profile's Posts tab (list, viewer, map): the author's name and avatar stay enabled and
    /// open that author's profile (here the profile already shown, so it stays, without a second
    /// copy pushed on top).
    func testInAProfilesPostsTabTheNameAndAvatarOpenThatProfile() {
        let app = launch(section: "posts", extra: ["-SHOpenPerson", "marco"])
        expectProfile(app, named: "Marco")
        let grid = app.buttons["toggle-grid"]
        if grid.exists, grid.label == "Show list" { grid.tap() }
        let author = app.buttons.matching(identifier: "post-author-craft-night").firstMatch
        reveal(app, author)
        waitFor(author)
        XCTAssertTrue(author.isEnabled)
        tap("avatar", of: author)
        expectProfile(app, named: "Marco")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "person-profile").count, 1, "not pushed twice")

        // Its viewer.
        let media = app.buttons.matching(identifier: "post-media-demo-post-folded-light").firstMatch
        reveal(app, media)
        waitFor(media)
        media.tap()
        app.buttons["media-author"].tap()
        XCTAssertTrue(app.buttons["close-media"].waitForNonExistence(timeout: 3))
        expectProfile(app, named: "Marco")

        // Its map: a pin opens the post, whose author row opens the profile.
        for _ in 0..<8 where !app.buttons["toggle-map"].isHittable { app.swipeDown() }
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "profile-posts-map"))
        let pin = app.buttons["map-pin-craft-night"]
        waitFor(pin)
        pin.tap()
        let dialog = element(app, "post-dialog")
        let opened = app.buttons.matching(identifier: "post-author-craft-night").firstMatch
        waitFor(opened)
        tap("name", of: opened)
        if dialog.exists { XCTAssertTrue(dialog.waitForNonExistence(timeout: 3)) }
        expectProfile(app, named: "Marco")
    }

    func testTheAudienceAndLinkIconsOpenTheirPanelsNeverTheProfile() {
        let app = launch(section: "posts", extra: ["-SHShareLinkWarned"])
        openLatestOwnPost(app)
        waitFor(element(app, "post-dialog"))
        let audience = app.buttons["post-audience-icon-\(own)"]
        reveal(app, audience)
        waitFor(audience)
        audience.tap()
        let dialog = element(app, "post-audience-dialog")
        waitFor(dialog)
        XCTAssertFalse(element(app, "own-profile").exists)
        XCTAssertFalse(element(app, "person-profile").exists)
        app.buttons["post-audience-cancel"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))

        // A share link makes the link icon appear; it opens the share panel with Stop sharing.
        let share = app.buttons["share-\(own)"]
        reveal(app, share)
        share.tap()
        waitFor(element(app, "post-share-link"))
        share.tap()
        XCTAssertTrue(element(app, "post-share-link").waitForNonExistence(timeout: 3))
        let link = app.buttons["post-link-icon-\(own)"]
        reveal(app, link)
        waitFor(link)
        link.tap()
        waitFor(app.buttons["post-share-stop"])
        XCTAssertFalse(element(app, "own-profile").exists)
        XCTAssertFalse(element(app, "person-profile").exists)

        // The own name still opens the own profile.
        let name = app.buttons["post-author-\(own)"]
        reveal(app, name)
        tap("name", of: name)
        XCTAssertTrue(element(app, "post-dialog").waitForNonExistence(timeout: 3), "the dialog gives way to the profile")
        waitFor(element(app, "own-profile"))
    }

    func testASharedLinkPostsAuthorOpensTheAuthorsProfile() {
        let persistence = UUID().uuidString
        let author = launch(section: "posts", extra: ["-SHShareLinkWarned", "-SHPostPersistence", persistence])
        openLatestOwnPost(author)
        waitFor(element(author, "post-dialog"))
        let share = author.buttons["share-\(own)"]
        reveal(author, share)
        share.tap()
        let field = element(author, "post-share-link")
        waitFor(field)
        let link = field.value as? String ?? ""
        XCTAssertTrue(link.contains("#k="), link)
        author.terminate()

        let viewer = launch(section: "posts", extra: ["-SHOpenURL", link, "-SHPostPersistence", persistence])
        let shared = element(viewer, "shared-visit")
        waitFor(shared)
        let row = shared.buttons["post-author-\(own)"]
        waitFor(row)
        XCTAssertTrue(row.isEnabled, "the shared post's author is a link to the profile")
        tap("name", of: row)
        // The author's profile (here your own), already shown with the post pinned: it stays.
        waitFor(element(viewer, "own-profile"))
        XCTAssertTrue(element(viewer, "shared-visit").exists, "still the author's profile with the post pinned")
        XCTAssertEqual(viewer.descendants(matching: .any).matching(identifier: "own-profile").count, 1, "not pushed twice")
    }
}
