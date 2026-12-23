import XCTest

extension XCUIApplication {
    /// Launches the app and, on macOS, makes sure a window is open before the test goes on.
    /// The hosted macOS runner sometimes starts the app with a menu bar and no window, so the first
    /// `waitForExistence` of a fixture test fails; File > New Window (Cmd-N) opens the fixture window.
    /// On iOS this is a plain launch.
    func launchWithWindow() {
        launch()
        #if os(macOS)
        activate()
        if !windows.firstMatch.waitForExistence(timeout: 5) {
            typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(windows.firstMatch.waitForExistence(timeout: 20), "The app opened no window")
        #endif
    }
}
