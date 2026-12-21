// Detail screens (owner request 29 Nov 2026): the tab bar stays on every detail screen (person,
// event, space, chat) and switches sections from there; on iPhone only the back button sits top
// left (no ••• menu), on iPad the ••• menu stays; Back follows the route stack (Share opened from
// your profile returns to your profile, labelled "Profile").
// Screenshots: <device>-light-detail-event-tabbar, <device>-light-detail-profile-tabbar.
//
// Web counterparts: frontend/tests/flows/detail-navigation.spec.ts, AppShell.tsx (phoneDetail),
// lib/panels.ts (history back). These run on simulators only on Marco's Mac, never in the cloud.
import XCTest

final class DetailNavigationUITests: SocialHubUITestCase {
    private var phone: Bool { device == "iphone" }

    private func expectTabBar(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        var widths: [CGFloat] = []
        for name in ["people", "posts", "events", "spaces", "chats"] {
            let tab = app.buttons["tab-\(name)"]
            waitFor(tab, file: file, line: line)
            XCTAssertTrue(tab.isHittable, "tab usable on a detail screen", file: file, line: line)
            XCTAssertGreaterThanOrEqual(tab.frame.width, 44, file: file, line: line)
            XCTAssertGreaterThanOrEqual(tab.frame.height, 44, file: file, line: line)
            widths.append(tab.frame.width)
        }
        XCTAssertEqual(widths.min()!, widths.max()!, accuracy: 1, file: file, line: line)
    }

    private func expectHeader(_ app: XCUIApplication, back: String, file: StaticString = #filePath, line: UInt = #line) {
        let crumb = app.buttons.matching(NSPredicate(format: "label == %@", "Back to \(back)")).firstMatch
        waitFor(crumb, file: file, line: line)
        if phone {
            XCTAssertFalse(app.buttons["open-menu"].exists, "iPhone: only the back button top left", file: file, line: line)
            XCTAssertLessThan(crumb.frame.minY, 90, file: file, line: line)
        } else {
            XCTAssertTrue(app.buttons["open-menu"].exists, "iPad: the ••• menu stays", file: file, line: line)
        }
    }

    func testEventSpacePersonAndChatKeepTheTabBar() {
        let app = launch(section: "events")
        app.buttons["event-crafting"].tap()
        expectTabBar(app)
        expectHeader(app, back: "Events")
        snapshot(app, "\(device)-light-detail-event-tabbar")
        app.buttons["tab-spaces"].tap()
        waitFor(app.buttons["space-xhain"])
        app.buttons["space-xhain"].tap()
        expectTabBar(app)
        expectHeader(app, back: "Spaces")
        app.buttons["tab-people"].tap()
        waitFor(app.buttons["person-lena"])
        app.buttons["person-lena"].tap()
        expectTabBar(app)
        expectHeader(app, back: "People")
        snapshot(app, "\(device)-light-detail-profile-tabbar")
        app.buttons["tab-chats"].tap()
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        expectTabBar(app)
    }

    func testReselectingPeopleEventsAndSpacesReturnsToTheirLists() {
        let app = launch()
        for (tab, rowPattern) in [("people", "person-.+"), ("events", "event-(?!card-).+"),
                                  ("spaces", "space-.+")] {
            let active = app.buttons["tab-\(tab)"]
            if !active.isSelected { active.tap() }
            let row = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@", rowPattern)).firstMatch
            waitFor(row)
            let item = app.buttons[row.identifier]
            item.tap()
            let back = app.buttons["breadcrumb"].firstMatch
            waitFor(back)
            active.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 4))
            XCTAssertTrue(active.isSelected)
            waitFor(item)
        }
    }

    func testReselectingPostsClosesThePostThenScrollsToTop() {
        let app = launch(section: "posts", extra: ["-SHOpenURL", "https://socialhub.glowingkitty.com/p/craft-night"])
        let post = app.descendants(matching: .any)["post-detail"].firstMatch
        waitFor(post)
        let tab = app.buttons["tab-posts"]
        tab.tap()
        XCTAssertTrue(post.waitForNonExistence(timeout: 4))

        let list = app.scrollViews["posts-list"].firstMatch
        let composer = app.descendants(matching: .any)["post-composer"].firstMatch
        waitFor(list)
        waitFor(composer)
        let top = composer.frame.minY
        #if os(iOS)
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.47))
        let end = start.withOffset(CGVector(dx: 0, dy: -100))
        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.22)
        #else
        list.scroll(byDeltaX: 0, deltaY: -600)
        #endif
        XCTAssertTrue(waitForPredicate { !composer.exists || composer.frame.minY < top - 50 })
        if !waitForPredicate({ tab.exists && tab.isHittable }) {
            revealControlsIfNeeded(app)
            // The controls may unfold as the scroll settles, putting Filters under the tap.
            let closeFilters = app.buttons["close-filters"].firstMatch
            if closeFilters.exists && closeFilters.isHittable { closeFilters.tap() }
        }
        XCTAssertTrue(waitForPredicate { tab.exists && tab.isHittable })
        XCTAssertTrue(!composer.exists || composer.frame.minY < top - 50)
        tab.tap()
        XCTAssertTrue(waitForPredicate { composer.exists && abs(composer.frame.minY - top) <= 2 })
        snapshot(app, "\(device)-light-active-tab-posts-top")
    }

    func testReselectingMapTabsRestoresTheDefaultView() {
        let app = launch()
        for name in ["people", "posts", "events", "spaces"] {
            let tab = app.buttons["tab-\(name)"]
            if !tab.isSelected { tab.tap() }
            let toggle = app.buttons["toggle-map"]
            waitFor(toggle)
            toggle.tap()
            let map = name == "posts"
                ? app.descendants(matching: .any)["posts-map"].firstMatch
                : app.buttons["map-zoom-in"]
            waitFor(map)
            XCTAssertTrue(toggle.isSelected)
            tab.tap()
            XCTAssertTrue(map.waitForNonExistence(timeout: 4), "\(name) should show its default view")
            XCTAssertTrue(tab.isSelected)
            XCTAssertFalse(toggle.isSelected)
        }
    }

    private func waitForPredicate(_ predicate: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in predicate() }, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
    }

    /// Owner, 12 Dec 2026: an edge swipe from the left drags the page out with the finger (the
    /// list behind it), goes back past half the width and snaps back short of it
    /// (InteractivePop.swift; web tests/flows/edge-swipe-back.spec.ts).
    func testEdgeSwipeBackFromAChat() throws {
        guard phone else { throw XCTSkip("phones: pages cover the list (iPad and Mac use the pane)") }
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        waitFor(field)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        // Short of half: the chat stays.
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        XCTAssertLessThan(field.frame.minX, app.frame.width * 0.2, "snapped back in place")
        // Past half: back to the list.
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.05)
        waitFor(app.buttons["chat-christopher"])
        XCTAssertTrue(app.buttons["chat-christopher"].isHittable)
        XCTAssertFalse(field.exists)
    }

    func testEdgeSwipeBackFromAProfileToItsSection() throws {
        guard phone else { throw XCTSkip("phones only") }
        let app = launch(section: "people")
        let firstCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "person-")).firstMatch
        waitFor(firstCard)
        let card = app.buttons[firstCard.identifier]
        card.tap()
        expectHeader(app, back: "People")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        waitFor(card)
        XCTAssertTrue(card.isHittable)
    }

    func testShareFromYourProfileGoesBackToYourProfile() {
        let app = launch(section: "posts")
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["share-profile"].firstMatch)
        app.buttons["share-profile"].firstMatch.tap()
        let back = app.buttons["share-back"]
        waitFor(back)
        XCTAssertTrue(app.staticTexts["Profile"].exists, "Share's back link names the screen behind")
        back.tap()
        waitFor(app.buttons["profile-back"])
        XCTAssertEqual(app.buttons["profile-back"].label, "Back to Posts")
    }

    func testShareFromASectionGoesBackToThatSection() {
        let app = launch(section: "events")
        app.buttons["share-profile"].firstMatch.tap()
        waitFor(app.buttons["share-back"])
        XCTAssertTrue(app.staticTexts["Events"].exists)
        app.buttons["share-back"].tap()
        waitFor(app.buttons["event-crafting"])
    }
}
