// Drives Events and Spaces on live data (guest) while HangMonitor records main-thread stalls.
// Run by apple/scripts/perf-hangs.sh only (TEST_RUNNER_SH_PERF_UI_TESTS=1); it prints
// "PERF <step> <epoch_ms>" lines that the script matches with the app's hangs.log.
import XCTest

final class PerfHangUITests: SocialHubUITestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SH_PERF_UI_TESTS"] == "1", "Performance run is off.")
    }

    private func mark(_ step: String) {
        print("PERF \(step) \(Int(Date().timeIntervalSince1970 * 1000))")
    }

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    /// Starts (or restarts) on Posts. The tab bar stays hidden after the scroll step, so the run
    /// restarts the app instead of scrolling back to it.
    private func launch(_ app: XCUIApplication, log: String) {
        app.terminate()
        app.launchEnvironment["SH_HANG_LOG"] = log
        app.launch()
        pause(10)
    }

    func testEventsAndSpacesHangs() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHAppearance", "light", "-SHSection", "posts"]
        app.launchEnvironment = ["SH_HANG_LOG": "1", "SH_LIVE_UI_TESTS": "1", "SOCIALHUB_TEST_ACCOUNT": ProcessInfo.processInfo.environment["SOCIALHUB_TEST_ACCOUNT_SECRET"] ?? "1"]
        var log = "1"
        for section in ["events", "spaces"] {
            mark("\(section)-launch")
            launch(app, log: log)
            log = "append"
            mark("\(section)-open")
            app.buttons["tab-\(section)"].tap()
            pause(10)
            mark("\(section)-scroll")
            for _ in 0..<6 { app.swipeUp(velocity: .fast) }
            for _ in 0..<6 { app.swipeDown(velocity: .fast) }
            pause(2)
            mark("\(section)-relaunch")
            launch(app, log: log)
            mark("\(section)-reopen")
            app.buttons["tab-\(section)"].tap()
            pause(5)
            mark("\(section)-filter")
            let filter = app.buttons["open-filter"].firstMatch
            if filter.waitForExistence(timeout: 5) {
                filter.tap()
                let search = app.textFields.matching(NSPredicate(format: "identifier IN %@", ["\(section)-search", "filter-search"])).firstMatch
                if search.waitForExistence(timeout: 5) {
                    // The field takes focus only after the panel's animation; typing without it fails the run.
                    var focused = false
                    for _ in 0..<3 where !focused {
                        pause(1)
                        search.tap()
                        pause(1)
                        focused = (search.value(forKey: "hasKeyboardFocus") as? Bool) == true
                    }
                    if focused {
                        search.typeText("berlin")
                        pause(2)
                        if app.buttons["show-results"].exists { app.buttons["show-results"].tap() } else { search.typeText("\n") }
                    } else {
                        print("PERF-NOTE \(section): search field never took focus")
                    }
                }
                pause(3)
            }
            mark("\(section)-map")
            let map = app.buttons["toggle-map"].firstMatch
            if map.waitForExistence(timeout: 5) {
                map.tap()
                pause(4)
                for id in ["map-zoom-out", "map-zoom-out", "map-zoom-in"] where app.buttons[id].exists {
                    app.buttons[id].tap()
                    pause(2)
                }
                map.tap()
                pause(3)
            }
            mark("\(section)-end")
        }
    }
}
