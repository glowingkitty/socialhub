// Profile UI tests: your own profile from the top-bar avatar, another person's profile
// (no Follow once you've met, the Met / Close dropdown, Message opens the chat), the share page with its QR
// code, and the named screenshots compared with the web reference
// (frontend/scripts/apple-reference.mjs states "profile", "person", "share-profile",
// "own-profile-name-handle", "profile-relation-icons").
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ProfileUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The web reference opens the second person card of People (Lena with the fixed seed).
    private func openSecondPerson(_ app: XCUIApplication) {
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'"))
        waitFor(cards.element(boundBy: 1))
        cards.element(boundBy: 1).tap()
        waitFor(app.buttons["profile-message"])
    }

    func testOwnProfileOpensFromTopBarAvatar() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["profile-name"])
        XCTAssertTrue(app.staticTexts["Lives in Berlin, Germany"].exists)
        waitFor(app.buttons["profile-tab-Posts"])
        // No top bar on your own profile; "‹ People" goes back. No Edit profile button: the
        // profile is edited in place (OwnAboutUITests).
        XCTAssertFalse(app.buttons["open-menu"].exists)
        XCTAssertFalse(app.buttons["edit-profile"].exists)
        app.buttons["profile-back"].tap()
        waitFor(app.staticTexts["Close friends nearby"])
    }

    func testPinAndUnpinOwnPost() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(app.buttons["my-profile"])
            app.buttons["my-profile"].tap()
            waitFor(app.buttons["profile-tab-Posts"])
            app.buttons["profile-tab-Posts"].tap()
            let options = app.buttons["post-options-my-workbench-update"]
            for _ in 0..<8 where !options.isHittable { app.swipeUp() }
            waitFor(options)
            options.tap()
            app.buttons["post-menu-profile-pin"].tap()
            let pinned = element(app, "profile-pinned-posts")
            waitFor(pinned)
            for _ in 0..<8 where !pinned.isHittable { app.swipeDown() }
            snapshot(app, "\(device)-\(appearance)-profile-post-pinned")
            options.tap()
            let unpin = app.buttons["post-menu-profile-pin"]
            XCTAssertEqual(unpin.label, "Unpin from profile")
            unpin.tap()
            XCTAssertTrue(pinned.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    /// The own profile shows the private name large with @username small below (web
    /// tests/flows/post-names.spec.ts; reference state "profile" measures `.profile-handle`).
    func testOwnProfileShowsThePrivateNameWithTheUsernameBelow() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        // Your own name is a button that edits it in place (About me).
        let name = app.buttons["profile-name"]
        waitFor(name)
        XCTAssertEqual(name.label, "Alex")
        let handle = app.staticTexts["profile-handle"]
        waitFor(handle)
        XCTAssertEqual(handle.label, "@alex")
        XCTAssertLessThan(name.frame.maxY, handle.frame.minY + 1)
        snapshot(app, "\(device)-light-own-profile-name-handle")
        // The own posts in the Posts tab (met) carry the private name too.
        let mine = app.buttons["post-author-my-workbench-update"]
        for _ in 0..<8 where !mine.exists { app.swipeUp() }
        if mine.exists { XCTAssertTrue(mine.label.hasPrefix("Alex,"), mine.label) }
    }

    /// Met / Close friend use the one audience icon language (people, star; never a heart).
    func testTheRelationMenuUsesTheAudienceIcons() {
        let app = launch()
        openSecondPerson(app)
        XCTAssertFalse(app.staticTexts["profile-handle"].exists, "only the own profile shows @username")
        let relation = app.buttons["profile-relation"]
        waitFor(relation)
        let before = relation.value as? String
        XCTAssertTrue(["glyph:people", "glyph:star"].contains(before ?? ""), before ?? "nil")
        relation.tap()
        waitFor(app.buttons["relation-met"])
        XCTAssertEqual(app.buttons["relation-met"].value as? String, "glyph:people")
        XCTAssertEqual(app.buttons["relation-close-friend"].value as? String, "glyph:star")
        snapshot(app, "\(device)-light-profile-relation-icons")
    }

    func testConnectedProfileCentersMessageAndKeepsControlsInThePage() {
        let app = launch()
        let person = app.buttons["person-marco"]
        waitFor(person)
        person.tap()

        let call = app.buttons["profile-call"]
        let message = app.buttons["profile-message"]
        let relation = app.buttons["profile-relation"]
        waitFor(call)
        waitFor(message)
        waitFor(relation)
        XCTAssertLessThan(call.frame.maxX, message.frame.minX)
        XCTAssertLessThan(message.frame.maxX, relation.frame.minX)
        XCTAssertEqual(call.frame.width, relation.frame.width, accuracy: 1)
        XCTAssertEqual(call.frame.height, message.frame.height, accuracy: 1)
        XCTAssertEqual(relation.frame.height, message.frame.height, accuracy: 1)
        XCTAssertEqual((call.frame.midX + relation.frame.midX) / 2, message.frame.midX, accuracy: 1)

        let controls = element(app, "profile-inline-view-controls")
        waitFor(controls)
        XCTAssertEqual(app.buttons.matching(identifier: "toggle-map").count, 1)
        XCTAssertTrue(controls.buttons["toggle-map"].exists)
        XCTAssertTrue(controls.buttons["open-filter"].exists)
        snapshot(app, "\(device)-light-profile-connected-actions")
    }

    func testPersonFollowRelationAndMessage() {
        let app = launch()
        openSecondPerson(app)
        waitFor(app.buttons["breadcrumb"])

        // Lena is someone you've met: no Follow (WideningCirclesUITests covers Follow for people
        // you haven't met).
        XCTAssertFalse(app.buttons["profile-follow"].exists)

        // Met / Close friend menu.
        let relation = app.buttons["profile-relation"]
        waitFor(relation)
        relation.tap()
        waitFor(app.buttons["relation-met"])
        XCTAssertTrue(app.buttons["relation-remove"].exists)
        app.buttons["relation-met"].tap()
        XCTAssertTrue(app.buttons["profile-relation"].label.contains("Met"))
        app.buttons["profile-relation"].tap()
        waitFor(app.buttons["relation-close-friend"])
        app.buttons["relation-close-friend"].tap()
        XCTAssertTrue(app.buttons["profile-relation"].label.contains("Close friend"))

        // Message opens the conversation page.
        app.buttons["profile-message"].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["profile-message"])
        waitForExpectations(timeout: 5)
    }

    func testPersonTabsShowAboutMe() {
        let app = launch()
        openSecondPerson(app)
        app.buttons["profile-tab-About me"].tap()
        // The old Chat / Phone / Signal / Instagram chips are gone: messenger circles instead.
        XCTAssertFalse(app.buttons["profile-contact-Chat"].exists)
        waitFor(app.descendants(matching: .any)["private-messengers"].firstMatch)
        if app.buttons["profile-met-at"].exists {
            app.buttons["profile-met-at"].tap()
            waitFor(element(app, "profile-met-here"))
        }
    }

    func testProfileMediaGridFillsItsContainer() {
        let app = launch()
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        waitFor(element(app, "profile-posts-grid"))
        let tiles = ["drawing", "studio-motion", "quiet-sunday"].map {
            app.buttons["post-tile-\($0)"]
        }
        if !tiles[2].exists { app.scrollViews["person-profile"].swipeUp() }
        tiles.forEach { waitFor($0) }
        let available = app.frame.width >= 900 ? app.frame.width - 444 : app.frame.width
        let width = min(available - 28, 1280)
        let columns = width >= 768 ? 3 : 2
        let first = tiles[0].frame
        XCTAssertEqual(first.width, (width - CGFloat(columns - 1) * 12) / CGFloat(columns), accuracy: 2)
        for tile in tiles {
            XCTAssertEqual(tile.frame.width, first.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, first.width, accuracy: 1)
        }
        XCTAssertEqual(tiles[1].frame.minX - first.maxX, 12, accuracy: 1)
        let third = tiles[2].frame
        XCTAssertEqual(third.minY, columns == 3 ? first.minY : first.maxY + 12, accuracy: 1)
        app.buttons["toggle-grid"].tap()
        let card = element(app, "post-drawing")
        waitFor(card)
        XCTAssertEqual(card.frame.width, min(width, 720), accuracy: 2)
    }

    func testProfilePostsDefaultToMediaGrid() {
        let app = launch()
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        waitFor(element(app, "profile-posts-grid"))
        XCTAssertEqual(app.buttons["toggle-grid"].label, "Show list")
        XCTAssertEqual(app.buttons["toggle-map"].label, "Show map")
        waitFor(app.buttons["open-filter"])
        XCTAssertFalse(app.buttons["post-tile-demo-post-balcony-morning"].exists)

        app.buttons["toggle-grid"].tap()
        waitFor(element(app, "profile-posts-list"))
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "profile-posts-map"))
        app.buttons["toggle-grid"].tap()
        waitFor(element(app, "profile-posts-grid"))
        let tile = app.buttons["post-tile-drawing"]
        waitFor(tile)
        if !tile.isHittable { app.swipeUp() }
        tile.tap()
        waitFor(element(app, "media-viewer"))
        app.buttons["media-view-post"].tap()
        waitFor(element(app, "post-detail"))
        app.buttons["breadcrumb"].tap()
        waitFor(element(app, "profile-posts-grid"))
    }

    func testProfileEventsReuseMiniMapAndFilters() {
        let app = launch()
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        selectEventsTab(app)
        waitFor(element(app, "community-map"))
        XCTAssertFalse(app.buttons["toggle-grid"].exists)
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "profile-events-map"))
        XCTAssertEqual(app.buttons["toggle-map"].label, "Hide map")
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "profile-events-list"))

        app.buttons["open-filter"].tap()
        waitFor(element(app, "events-search"))
        app.buttons["filter-mine"].tap()
        app.buttons["show-results"].tap()
        waitFor(app.buttons["event-drawing-circle"])
        XCTAssertFalse(app.buttons["event-crafting"].exists)
    }

    private func selectEventsTab(_ app: XCUIApplication) {
        let tabs = app.descendants(matching: .any)["profile-tabs"].firstMatch
        let events = app.buttons["profile-tab-Events"]
        waitFor(tabs)
        if !events.isHittable { tabs.swipeLeft() }
        waitFor(events)
        events.tap()
    }

    func testShareProfileShowsQRCode() {
        let app = launch()
        waitFor(app.buttons["share-profile"])
        app.buttons["share-profile"].tap()
        waitFor(element(app, "share-qr"))
        waitFor(app.staticTexts["Tap via NFC or scan QR code"])
        // No username link under the QR any more; the demo plays an account with a profile link.
        XCTAssertFalse(app.buttons["share-copy-link"].exists)
        waitFor(app.buttons["share-profile-link"])
        app.buttons["share-select"].tap()
        waitFor(element(app, "share-url"))
        app.buttons["share-done"].tap()
        // The demo's requesters are pending: the bottom circle (docs/specs/invite-links.md).
        waitFor(app.buttons["share-pending-requests"])
    }

    /// Named screenshots for the web comparison: profile, person, share-profile.
    func testProfileScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(app.buttons["my-profile"])
            app.buttons["my-profile"].tap()
            waitFor(app.buttons["profile-name"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-profile")

            app.buttons["profile-back"].tap()
            openSecondPerson(app)
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-person")

            app.buttons["breadcrumb"].tap()
            waitFor(app.buttons["share-profile"])
            app.buttons["share-profile"].tap()
            waitFor(element(app, "share-qr"))
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-share-profile")

            app.buttons["share-back"].tap()
            let lena = app.buttons["person-lena"]
            waitFor(lena)
            lena.tap()
            waitFor(element(app, "profile-posts-grid"))
            waitFor(app.buttons["post-tile-drawing"])
            snapshot(app, "\(device)-\(appearance)-person-posts-grid")
            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "profile-posts-list"))
            snapshot(app, "\(device)-\(appearance)-person-posts-list")
            app.buttons["toggle-map"].tap()
            waitFor(element(app, "profile-posts-map"))
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-person-posts-map")
            app.buttons["toggle-map"].tap()
            selectEventsTab(app)
            waitFor(element(app, "community-map"))
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-person-events")
            app.buttons["toggle-map"].tap()
            waitFor(element(app, "profile-events-map"))
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-person-events-map")
            app.terminate()
        }
    }
}
