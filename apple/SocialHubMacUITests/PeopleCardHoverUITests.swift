import XCTest

// People card hover (owner rule): every People card shows the large profile picture at rest;
// pointer hover shrinks it into the corner and reveals the background, un-hover restores it.
// Web counterpart: frontend/tests/components/profile-card-modes.spec.ts (the variant cases).
final class PeopleCardHoverUITests: XCTestCase {
    func testHoverRevealsTheBackgroundAndRestoresTheLargePicture() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Motion on, so the hover animates like the web; the end states are what is compared.
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHAppearance", "light",
                               "-SHSection", "people", "-SHNoLocation"]
        app.launchWithWindow()
        let window = app.windows.firstMatch
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        // Park the pointer outside the card first.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.02)).hover()
        Thread.sleep(forTimeInterval: 0.6)
        let rest = card.screenshot().pngRepresentation
        attach(window, "mac-light-people-card-rest")

        card.hover()
        Thread.sleep(forTimeInterval: 0.6)
        let hovered = card.screenshot().pngRepresentation
        attach(window, "mac-light-people-card-hover")
        XCTAssertNotEqual(rest, hovered, "hover should shrink the picture and reveal the background")

        window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.02)).hover()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(card.screenshot().pngRepresentation, rest, "un-hover should restore the large picture")
    }

    private func attach(_ window: XCUIElement, _ name: String) {
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
