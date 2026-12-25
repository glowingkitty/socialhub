import XCTest

extension XCUIApplication {
    /// Starts the app with a window on screen. On the CI Macs the app often comes up without one
    /// (seen in the full run of 25 Dec 2026: only the application element, no window), and every
    /// lookup then fails with a misleading "no matches". A Mac test opens one like a person would.
    func launchWithWindow(file: StaticString = #filePath, line: UInt = #line) {
        launch()
        #if os(macOS)
        activate()
        let window = windows.firstMatch
        if !window.waitForExistence(timeout: 5) {
            // Never silent: a person would see an app without a window too. Open point, owner: chats
            // and calls area (docs/areas.json). Search the CI log for "MAC-NO-WINDOW".
            print("MAC-NO-WINDOW: the app started without a window; opening one with Command-N")
            XCTContext.runActivity(named: "MAC-NO-WINDOW: the app started without a window") { activity in
                let state = XCTAttachment(string: debugDescription)
                state.name = "mac-no-window"
                state.lifetime = .keepAlways
                activity.add(state)
            }
            typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(window.waitForExistence(timeout: 20), "The app has no window", file: file, line: line)
        #endif
    }
}
