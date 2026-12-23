// Shell UI tests: tabs, section switching, detail page and back, demo menu, and the named
// screenshots the comparison on Marco's Mac checks against the web reference (frontend/scripts/apple-reference.mjs).
// Screenshot names: <iphone|ipad>-<light|dark>-<state>, the same as the web reference files.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

class SocialHubUITestCase: XCTestCase {
    /// Same seed as the web reference, so people appear in the same order.
    static let seed = "apple-reference"

    var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    /// `reduceMotion: false` leaves out `-SHReduceMotion` for tests that exercise the real slide motion.
    func launch(appearance: String = "light", section: String? = nil, extra: [String] = [], media: String? = nil,
                reduceMotion: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures"] + (reduceMotion ? ["-SHReduceMotion"] : [])
            + ["-SHSeed", Self.seed, "-SHAppearance", appearance] + extra
        if let section { app.launchArguments += ["-SHSection", section] }
        if let media = media ?? ProcessInfo.processInfo.environment["SOCIALHUB_MEDIA"] {
            app.launchEnvironment["SOCIALHUB_MEDIA"] = media
        }
        app.launch()
        return app
    }

    /// Attach a full-screen screenshot that CI exports and compares with the web.
    func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Tap a text field until it has keyboard focus, then type (custom fields inside overlays
    /// sometimes need a second tap before the first responder moves).
    func typeText(into element: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 0..<3 {
            if (element.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            if attempt == 0 { element.tap() } else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap() }
            Thread.sleep(forTimeInterval: 0.4)
        }
        element.typeText(text)
    }

    func waitFor(_ element: XCUIElement, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)", file: file, line: line)
    }

    /// Tap a row of the open ••• menu. On a phone the menu scrolls (like the web's max-height menu),
    /// so lower rows (Export my data, Delete account, palettes, Log out) may first need a swipe.
    func tapMenuItem(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        openSettingsGroup(app, SettingsGroupID.holding(identifier), file: file, line: line)
        let item = app.buttons[identifier].firstMatch
        waitFor(item, file: file, line: line)
        let menu = app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch
        for _ in 0..<6 where !item.isHittable { menu.swipeUp(velocity: .slow) }
        item.tap()
    }

    /// Open a Settings group page (nil: the group list) in the open ••• menu (DemoMenu.swift).
    func openSettingsGroup(_ app: XCUIApplication, _ group: String?, file: StaticString = #filePath, line: UInt = #line) {
        let back = app.buttons["settings-back"].firstMatch
        if let group {
            if app.descendants(matching: .any)["settings-page-\(group)"].exists { return }
            if back.exists { back.tap() }
            let row = app.buttons["settings-group-\(group)"].firstMatch
            waitFor(row, file: file, line: line)
            row.tap()
            waitFor(app.descendants(matching: .any)["settings-page-\(group)"], file: file, line: line)
        } else if back.exists {
            back.tap()
        }
    }

    /// A settings row that opens the bottom sheet (a list, choices, or a section's "Learn more",
    /// `<section>-more`; Design/SettingsRow.swift): scroll the menu to it and tap it.
    func openSettingsSheet(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons[identifier].firstMatch
        waitFor(row, file: file, line: line)
        let menu = app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch
        for _ in 0..<10 where !row.isHittable { menu.swipeUp(velocity: .slow) }
        row.tap()
        waitFor(app.buttons["bottom-sheet-close"].firstMatch, file: file, line: line)
    }

    /// Close the open bottom sheet (back to the settings page).
    func closeSettingsSheet(_ app: XCUIApplication) {
        let close = app.buttons["bottom-sheet-close"].firstMatch
        guard close.exists else { return }
        close.tap()
        _ = close.waitForNonExistence(timeout: 3)
    }

    func revealControlsIfNeeded(_ app: XCUIApplication) {
        let options = app.buttons["show-controls"].firstMatch
        if options.exists && options.isHittable { options.tap() }
    }
}

final class ShellUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testColdLaunchReachesTheAppShell() {
        let app = launch()
        waitFor(app.buttons["tab-people"])
        app.terminate()
        app.launch()
        waitFor(app.buttons["tab-people"])
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testLaunchShowsPeopleWithHeadingsAndTabs() {
        let app = launch()
        for tab in ["people", "posts", "events", "spaces", "chats"] {
            waitFor(app.buttons["tab-\(tab)"])
        }
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Close friends nearby")).firstMatch)
        waitFor(app.buttons["open-menu"])
        waitFor(app.buttons["my-profile"])
        waitFor(app.buttons["add-fab"])
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
    }

    func testTabsSwitchSections() {
        let app = launch()
        for tab in ["posts", "events", "spaces", "chats", "people"] {
            app.buttons["tab-\(tab)"].tap()
            XCTAssertTrue(app.buttons["tab-\(tab)"].waitForExistence(timeout: 5))
            let selected = NSPredicate(format: "isSelected == true")
            expectation(for: selected, evaluatedWith: app.buttons["tab-\(tab)"])
            waitForExpectations(timeout: 5)
        }
    }

    func testPersonOpensAndBreadcrumbReturns() {
        let app = launch()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'")).firstMatch
        waitFor(card)
        card.tap()
        waitFor(app.buttons["breadcrumb"])
        app.buttons["breadcrumb"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Close friends nearby")).firstMatch.waitForExistence(timeout: 5))
    }

    func testDemoMenuSwitchesPalette() {
        let app = launch()
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch)
        // Color palette: a row with the current palette that opens the palettes in a sheet.
        tapMenuItem(app, "appearance-palette")
        let lagoon = app.buttons["Lagoon"].firstMatch
        waitFor(lagoon)
        lagoon.tap()
        XCTAssertTrue(lagoon.waitForNonExistence(timeout: 3))
        snapshot(app, "\(device)-light-menu-lagoon")
        app.buttons["Close settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch.waitForNonExistence(timeout: 1))
    }

    /// Named screenshots of every section in light and dark for the web comparison.
    func testSectionScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(app.buttons["tab-people"])
            for section in ["people", "posts", "events", "spaces", "chats"] {
                app.buttons["tab-\(section)"].tap()
                // Let images decode and the reduced-motion crossfade finish.
                Thread.sleep(forTimeInterval: 0.8)
                snapshot(app, "\(device)-\(appearance)-\(section)")
            }
            app.terminate()
        }
    }
}

/// Which Settings group holds a former menu item (mirrors `SettingsGroup.holding` in the kit;
/// UI tests don't link SocialHubKit).
enum SettingsGroupID {
    static func holding(_ item: String) -> String? {
        switch item {
        case "menu-log-in", "menu-edit-profile", "menu-sign-out": return "account"
        case "menu-verify", "menu-add-passkey": return "privacy"
        case "menu-export-data", "menu-add-contact", "Add a contact", "Import contacts", "Contact data recovery": return "data"
        case "Reset demo data", "Search this section": return "about"
        case "menu-delete-account": return nil
        default:
            if item.hasPrefix("menu-legal-") { return "legal" }
            if item.hasPrefix("reply-reminders") || item.hasPrefix("email-") { return "notifications" }
            if item.hasPrefix("rejected-") { return "privacy" }
            if item.hasPrefix("security-") || item.hasPrefix("app-lock") { return "security" }
            if item.hasPrefix("appearance-") || item.hasPrefix("palette-") || item.hasPrefix("card-style-")
                || (item.hasPrefix("Use ") && item.hasSuffix(" palette")) { return "appearance" }
            if item.hasPrefix("population-") { return "about" }
            if item.hasPrefix("auto-download-") || item.hasPrefix("storage-") { return "storage" }
            return nil
        }
    }
}
