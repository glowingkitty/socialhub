// Live Events and Spaces against the real API (owner report, 5 Dec 2026: Events showed no events
// on Apple, with "No matching places" on the map and "No events match your search." without a
// search). A guest and a signed-in test account each see the community events and spaces, the map
// shows no message, and an empty search says "No events match your search."
//
// Off unless the test runner's environment has SH_LIVE_UI_TESTS=1 (xcodebuild:
// `TEST_RUNNER_SH_LIVE_UI_TESTS=1`); the signed-in case also needs TEST_RUNNER_SH_DEVICE_EMAIL,
// _PASSWORD and _TOTP_SECRET of the permanent test account (never a real person's). Simulator on
// the build Mac only (AGENTS.md "Simulator first").
//
// Web counterparts: frontend/tests/flows/gathering-empty-states.spec.ts, tests/real/events.spec.ts
import XCTest

final class LiveCatalogUITests: SocialHubUITestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(env["SH_LIVE_UI_TESTS"] == "1", "Live API UI tests are off (SH_LIVE_UI_TESTS=1).")
    }

    private func liveApp(section: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHAppearance", "light", "-SHSection", section]
        app.launchEnvironment["SH_LIVE_UI_TESTS"] = "1"
        // The server's test-account secret (xcodebuild: TEST_RUNNER_SOCIALHUB_TEST_ACCOUNT_SECRET); `1` on development servers.
        app.launchEnvironment["SOCIALHUB_TEST_ACCOUNT"] = ProcessInfo.processInfo.environment["SOCIALHUB_TEST_ACCOUNT_SECRET"] ?? "1"
        app.launch()
        return app
    }

    private func cards(_ app: XCUIApplication, _ kind: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "\(kind)-"))
            .matching(NSPredicate(format: "label BEGINSWITH 'View '"))
    }

    private func checkSection(_ app: XCUIApplication, kind: String, name: String) {
        app.buttons["tab-\(kind)s"].tap()
        waitFor(cards(app, kind).firstMatch, timeout: 45)
        XCTAssertFalse(app.staticTexts["No matching places"].exists)
        XCTAssertFalse(app.staticTexts["No \(kind)s match your search."].exists)
        snapshot(app, "\(device)-light-live-\(name)-\(kind)s")
    }

    func testEventScrollFootprint() {
        measureScroll(kind: "event")
    }

    func testSpaceScrollFootprint() {
        measureScroll(kind: "space")
    }

    private func measureScroll(kind: String) {
        let app = liveApp(section: "\(kind)s")
        waitFor(cards(app, kind).firstMatch, timeout: 45)
        let list = app.scrollViews["\(kind)s-list"]
        waitFor(list)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTOSSignpostMetric.scrollDecelerationMetric],
                options: options) {
            for _ in 0..<4 { list.swipeUp(velocity: .fast) }
            for _ in 0..<4 { list.swipeDown(velocity: .fast) }
        }
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "community-map").count, 1)
        snapshot(app, "\(device)-light-live-guest-\(kind)s")
    }

    private func login(_ app: XCUIApplication) throws {
        let email = try XCTUnwrap(env["SH_DEVICE_EMAIL"]), password = try XCTUnwrap(env["SH_DEVICE_PASSWORD"])
        let secret = try XCTUnwrap(env["SH_DEVICE_TOTP_SECRET"])
        let menu = app.buttons["open-menu"].firstMatch
        waitFor(menu, timeout: 30)
        menu.tap()
        tapMenuItem(app, "menu-log-in")
        let emailField = app.textFields["login-email"]
        waitFor(emailField)
        // The sheet is still settling on a fresh launch: type until the field holds the address
        // (the password field appears only then).
        let passwordField = app.secureTextFields["login-password"]
        for _ in 0..<3 where !passwordField.waitForExistence(timeout: 1) {
            typeText(into: emailField, email)
        }
        waitFor(passwordField)
        typeText(into: passwordField, password)
        let left = 30 - Int(Date().timeIntervalSince1970) % 30
        if left < 8 { Thread.sleep(forTimeInterval: TimeInterval(left + 1)) }
        typeText(into: app.textFields["login-code"], PhysicalDevicePostUITests.totp(secret))
        app.buttons["login-submit"].tap()
        XCTAssertTrue(app.buttons["login-submit"].waitForNonExistence(timeout: 60), "login did not finish")
    }

    func testGuestIsPromptedBeforeCreatingSpaceOrEvent() {
        for section in ["spaces", "events"] {
            let app = liveApp(section: section)
            let add = app.buttons["add-fab"]
            waitFor(add)
            add.tap()
            waitFor(app.buttons["account-login-tab"])
            XCTAssertFalse(app.textFields["space-title"].exists)
            XCTAssertFalse(app.textFields["event-title"].exists)
            app.terminate()
        }
    }

    func testAGuestSeesCommunityEventsAndSpaces() {
        let app = liveApp(section: "posts")
        checkSection(app, kind: "event", name: "guest")
        checkSection(app, kind: "space", name: "guest")
        // A search without results: the list says so, the map stays silent.
        app.buttons["tab-events"].tap()
        let filter = app.buttons["open-filter"].firstMatch
        if filter.waitForExistence(timeout: 5) {
            filter.tap()
            // iPhone: the section's own filter sheet; iPad and Mac: the shared filter panel,
            // which closes on Return (no "Show results").
            let search = app.textFields.matching(NSPredicate(format: "identifier IN %@", ["events-search", "filter-search"])).firstMatch
            waitFor(search)
            typeText(into: search, "zzqx no such place")
            if app.buttons["show-results"].exists { app.buttons["show-results"].tap() } else { search.typeText("\n") }
            waitFor(app.staticTexts["No events match your search."])
            XCTAssertFalse(app.staticTexts["No matching places"].exists)
            snapshot(app, "\(device)-light-live-guest-events-no-results")
        }
    }

    func testASignedInAccountSeesCommunityEventsAndSpaces() throws {
        try XCTSkipUnless(env["SH_DEVICE_EMAIL"] != nil, "No test account (SH_DEVICE_EMAIL).")
        let app = liveApp(section: "posts")
        try login(app)
        checkSection(app, kind: "event", name: "signed-in")
        checkSection(app, kind: "space", name: "signed-in")
    }
}
