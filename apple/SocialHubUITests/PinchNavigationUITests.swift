// Web counterpart: frontend/tests/flows/pinch-navigation.spec.ts.
import XCTest

final class PinchNavigationUITests: SocialHubUITestCase {
    func testPinchOpensAndClosesCollectionDetails() {
        for (section, opener) in [
            ("people", "person-lena"), ("events", "event-crafting"),
            ("spaces", "space-xhain"), ("chats", "chat-christopher")
        ] {
            let app = launch(section: section)
            let card = app.buttons[opener]
            waitFor(card)
            if !card.isHittable { app.swipeUp() }
            card.pinch(withScale: 1.65, velocity: 1)
            let back = app.buttons["breadcrumb"].firstMatch
            waitFor(back)
            app.pinch(withScale: 0.65, velocity: -1)
            XCTAssertTrue(back.waitForNonExistence(timeout: 5), section)
            waitFor(card)
            app.terminate()
        }
    }
}
