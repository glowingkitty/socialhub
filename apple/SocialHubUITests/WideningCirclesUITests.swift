// Widening circles and what comes with them (web c916744): People in circles a–e with demo
// filler last, Follow only for people you haven't met, the "We both have met" tab only with
// real mutual connections, the About me messenger circles (what you add gets a lock), and the bars
// coming back 2.5 s after scrolling stops. Named screenshots match the web reference states
// (frontend/scripts/apple-reference.mjs): person-met-actions, person-not-met-follow,
// person-mutual-tab, person-private-messengers, people-bars-idle-restored.
//
// Web counterparts: frontend/tests/flows/widening-circles.spec.ts, frontend/tests/flows/bars-idle.spec.ts,
// frontend/src/lib/components/ProfileHeader.tsx, frontend/src/lib/components/PrivateMessengers.tsx,
// frontend/src/lib/mutual.ts, frontend/src/lib/scroll-idle.ts
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class WideningCirclesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    /// Opens a People card, scrolling the list until it is on screen.
    private func open(_ app: XCUIApplication, _ id: String) {
        let card = app.buttons["person-\(id)"]
        let list = app.scrollViews["people-list"]
        waitFor(list)
        for _ in 0..<14 where !(card.exists && card.isHittable) { list.swipeUp() }
        waitFor(card)
        card.tap()
        waitFor(app.buttons["profile-message"])
    }

    func testPeopleListFollowsTheWideningCirclesWithFillerLast() {
        let app = launch()
        waitFor(text(app, containing: "Close friends nearby"))
        let list = app.scrollViews["people-list"]
        let other = text(app, containing: "Other people")
        for _ in 0..<20 where !other.exists { list.swipeUp() }
        waitFor(other)
        // The old tier wording is gone.
        XCTAssertFalse(text(app, containing: "around").exists)
    }

    func testFollowOnlyForPeopleYouHaventMet() {
        let app = launch()
        open(app, "lena")
        XCTAssertFalse(app.buttons["profile-follow"].exists, "met people and close friends get no Follow")
        waitFor(app.buttons["profile-relation"])
        XCTAssertFalse(app.buttons["profile-we-met"].exists)
        snapshot(app, "\(device)-light-person-met-actions")

        let back = app.buttons["breadcrumb"]
        if back.exists { back.tap() }
        open(app, "jonas")
        let follow = app.buttons["profile-follow"]
        waitFor(follow)
        waitFor(app.buttons["profile-we-met"])
        XCTAssertFalse(app.buttons["profile-relation"].exists)
        let before = follow.label
        follow.tap()
        XCTAssertNotEqual(app.buttons["profile-follow"].label, before)
        app.buttons["profile-follow"].tap()
        XCTAssertEqual(app.buttons["profile-follow"].label, before)
        snapshot(app, "\(device)-light-person-not-met-follow")
    }

    func testFillerProfilesInTheGuestPreviewAreNeverShownAsConnected() {
        let app = launch(extra: ["-SHGuestPreview"])
        open(app, "lena")
        XCTAssertFalse(app.buttons["profile-relation"].exists, "demo filler is never a connection")
        waitFor(app.buttons["profile-follow"])
        XCTAssertFalse(element(app, "private-messengers").exists)
    }

    func testMutualTabOnlyWithRealMutualConnections() {
        let app = launch()
        open(app, "lena")
        let tab = app.buttons["profile-tab-We both have met"]
        waitFor(tab)
        tab.tap()
        waitFor(app.buttons["profile-face-marco"])
        waitFor(app.buttons["profile-face-christopher"])
        // Only real connections: Amina and Sofia have met Lena, but not you.
        XCTAssertFalse(app.buttons["profile-face-amina"].exists)
        XCTAssertFalse(app.buttons["profile-face-sofia"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'profile-face-example-person-'")).firstMatch.exists)
        snapshot(app, "\(device)-light-person-mutual-tab")

        let back = app.buttons["breadcrumb"]
        if back.exists { back.tap() }
        open(app, "jonas")
        waitFor(app.buttons["profile-tab-Posts"])
        XCTAssertFalse(app.buttons["profile-tab-We both have met"].exists, "no mutuals: the tab is left out")
    }

    func testPrivateMessengersAreOnlyVisibleToYouAndEditable() {
        let app = launch()
        open(app, "lena")
        app.buttons["profile-tab-About me"].tap()
        let card = element(app, "private-messengers")
        let scroll = app.scrollViews["person-profile"]
        for _ in 0..<6 where !(card.exists && card.isHittable) { scroll.swipeUp() }
        waitFor(card)
        // Only what Lena shares (no lock) and nothing of yours to edit yet.
        waitFor(app.buttons["messenger-email"])
        XCTAssertFalse(app.buttons["private-edit-toggle"].exists)

        // Add Signal by number: it gets the lock (only visible to you).
        app.buttons["private-add"].tap()
        typeText(into: app.textFields["private-input"], "+49 151 5550101")
        app.buttons["private-save"].tap()
        waitFor(app.buttons["Open Signal +491515550101, only visible to you"])

        // A wrong email shows the parser's error and saves nothing.
        app.buttons["private-add"].tap()
        app.buttons["private-type-email"].tap()
        typeText(into: app.textFields["private-input"], "not-an-email")
        app.buttons["private-save"].tap()
        waitFor(element(app, "private-error"))
        app.buttons["private-cancel"].tap()
        XCTAssertFalse(app.buttons["Email not-an-email"].exists)
        snapshot(app, "\(device)-light-person-private-messengers")

        // Edit, then remove: only what Lena shares is left.
        app.buttons["private-edit-toggle"].tap()
        app.buttons.matching(NSPredicate(format: "identifier == 'private-edit-signal' AND label CONTAINS '5550101'")).firstMatch.tap()
        let input = app.textFields["private-input"]
        waitFor(input)
        input.tap()
        input.press(forDuration: 1.0)
        if app.menuItems["Select All"].exists { app.menuItems["Select All"].tap() }
        input.typeText("+49 151 5550199")
        app.buttons["private-save"].tap()
        let changed = app.buttons.matching(NSPredicate(format: "identifier == 'private-remove-signal' AND label CONTAINS '5550199'")).firstMatch
        waitFor(changed)
        changed.tap()
        XCTAssertTrue(app.buttons["private-edit-toggle"].waitForNonExistence(timeout: 5), "nothing of yours left")
        XCTAssertFalse(app.buttons["Open Signal +491515550199, only visible to you"].exists)
        waitFor(app.buttons["messenger-email"])

        // The private record never shows as its own People card.
        let back = app.buttons["breadcrumb"]
        if back.exists { back.tap() }
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-contact:'")).firstMatch.exists)
    }

    func testBarsComeBackAfterScrollingStops() {
        // UI tests keep hidden bars hidden unless they ask for the idle restore.
        let app = launch(extra: ["-SHChromeIdleMs", "2500"])
        let list = app.scrollViews["people-list"]
        let tabs = app.buttons["tab-people"]
        waitFor(tabs)
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.6))
        start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: tabs)
        waitForExpectations(timeout: 3)
        // Still hidden shortly after scrolling stopped …
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertFalse(tabs.exists)
        // … and back after 2.5 s without movement (Reduce Motion: a crossfade).
        XCTAssertTrue(tabs.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["open-menu"].exists)
        snapshot(app, "\(device)-light-people-bars-idle-restored")

        // The next scroll hides them again.
        start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        expectation(for: gone, evaluatedWith: app.buttons["tab-people"])
        waitForExpectations(timeout: 3)
    }
}
