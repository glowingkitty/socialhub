// Named frames match the profile section states in frontend/scripts/apple-reference.mjs.
import XCTest

final class ProfileSectionsUITests: SocialHubUITestCase {
    func testContentPagingAndSwitcherScrub() {
        let app = launch(section: "profile", reduceMotion: false)
        let profile = app.scrollViews["own-profile"].firstMatch
        let posts = app.buttons["profile-tab-Posts"]
        let about = app.buttons["profile-tab-About me"]
        let events = app.buttons["profile-tab-Events"]
        let pager = app.descendants(matching: .any)["profile-section-content"].firstMatch
        waitFor(posts)
        waitFor(pager)
        let beforeScroll = posts.frame.minY
        profile.swipeUp(velocity: .slow)
        XCTAssertLessThan(posts.frame.minY, beforeScroll)
        XCTAssertTrue(posts.isSelected)
        profile.swipeDown(velocity: .fast)
        XCTAssertTrue(posts.isSelected)

        // iPad uses the wide order when the app is at least 900 pt wide.
        let second = app.frame.width >= 900 ? events : about
        let third = app.frame.width >= 900 ? app.buttons["profile-tab-Projects"] : events
        func dragContent(towardLeadingEdge: Bool) {
            let bodyY = max(pager.frame.minY + 45, 80)
            let left = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.width * 0.22, dy: bodyY))
            let right = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.width * 0.78, dy: bodyY))
            let start = towardLeadingEdge ? right : left
            let end = towardLeadingEdge ? left : right
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            printTrace(app)
        }
        dragContent(towardLeadingEdge: true)
        expectSelected(second)
        snapshot(app, "\(device)-light-profile-section-switched")
        dragContent(towardLeadingEdge: false)
        expectSelected(posts)

        let bar = app.descendants(matching: .any)["profile-tabs"].firstMatch
        waitFor(bar)
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        let delta = third.frame.midX - posts.frame.midX
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -delta, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        printTrace(app)
        expectSelected(third)
        XCTAssertEqual(third.frame.midX, bar.frame.midX, accuracy: 3)
        snapshot(app, "\(device)-light-profile-section-scrubbed")
    }

    private func printTrace(_ app: XCUIApplication) {
        let trace = app.descendants(matching: .any)["profile-pan-trace"].firstMatch
        print("PROFILE-PAN-TRACE \(trace.exists ? trace.value as? String ?? "" : "missing")")
    }

    private func expectSelected(_ tab: XCUIElement) {
        let selection = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: tab)
        XCTAssertEqual(XCTWaiter.wait(for: [selection], timeout: 4), .completed)
    }
}
