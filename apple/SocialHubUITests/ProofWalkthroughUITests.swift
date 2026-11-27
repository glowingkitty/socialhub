// Proof walkthrough for Discord pushes (AGENTS.md "Proof on Discord"): CI records the iPhone
// simulator screen while this test runs (`xcrun simctl io recordVideo`, see apple/README.md and the disabled .github/workflows-disabled/apple.yml "Proof
// recording"), with real motion (no -SHReduceMotion) and human pacing. It visits every section,
// opens a profile and a chat, and swipes a chat row both ways. Keep it short (~40 s) and
// tolerant: it is evidence, the behaviour is asserted by the other UI tests.
import XCTest

final class ProofWalkthroughUITests: SocialHubUITestCase {
    private func pause(_ seconds: Double = 1.1) { Thread.sleep(forTimeInterval: seconds) }

    func testWalkthrough() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSeed", Self.seed, "-SHAppearance", "light", "-SHNoLocation"]
        app.launch()
        waitFor(app.buttons["tab-people"])
        pause(1.5)

        // People: open a profile and come back.
        let person = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'")).firstMatch
        if person.waitForExistence(timeout: 5) {
            person.tap(); pause(1.6)
            if app.buttons["breadcrumb"].waitForExistence(timeout: 3) { app.buttons["breadcrumb"].tap(); pause() }
        }

        // Every section in bottom-bar order (the 28pt slide + fade between them).
        for tab in ["posts", "events", "spaces", "chats"] {
            app.buttons["tab-\(tab)"].tap(); pause(1.4)
            if tab == "posts" {
                app.swipeUp(velocity: .slow); pause(0.8)
                app.swipeDown(velocity: .slow); pause(0.6)
                revealControlsIfNeeded(app); pause(0.6)
            }
        }

        // Chats: swipe the first row left (Archive, Delete, Mute) and right (Unread, Pin, Remind).
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat-'")).firstMatch
        if row.waitForExistence(timeout: 5) {
            let right = row.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
            right.press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)),
                        withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.2)
            app.buttons["tab-chats"].tap(); pause(0.8) // tap elsewhere: the row closes
            let left = row.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5))
            left.press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.2)
            app.buttons["tab-chats"].tap(); pause(0.8)
            // Open the chat as a detail page.
            row.tap(); pause(1.6)
            if app.buttons["breadcrumb"].waitForExistence(timeout: 3) { app.buttons["breadcrumb"].tap(); pause() }
        }

        // Own profile from the top-bar avatar.
        if app.buttons["my-profile"].waitForExistence(timeout: 3) { app.buttons["my-profile"].tap(); pause(1.6) }
        app.buttons["tab-people"].tap()
        pause(1.2)
    }
}
