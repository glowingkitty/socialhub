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
        for name in ["people", "posts", "events", "spaces", "chats"] {
            let tab = app.buttons["tab-\(name)"]
            waitFor(tab, file: file, line: line)
            XCTAssertTrue(tab.isHittable, "tab usable on a detail screen", file: file, line: line)
            XCTAssertGreaterThanOrEqual(tab.frame.width, 44, file: file, line: line)
            XCTAssertGreaterThanOrEqual(tab.frame.height, 44, file: file, line: line)
        }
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
