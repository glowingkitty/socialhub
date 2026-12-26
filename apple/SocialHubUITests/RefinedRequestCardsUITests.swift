import XCTest

// The request cards of the refined design: heading with the count, not now, the card and yes in one row.
// Web counterpart: frontend/tests/components/people-requests.spec.ts
final class RefinedRequestCardsUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testTheCountSitsAboveTheCardAndNotNowBringsTheNextOne() {
        let app = launch(section: "people", extra: ["-SHLook", "refined"])
        let card = any(app, "message-request-card")
        waitFor(card)
        let decline = app.buttons["message-request-reject"]
        let accept = app.buttons["message-request-accept"]
        let position = any(app, "request-position")
        XCTAssertEqual(position.label, "Request 1 of 4")
        XCTAssertLessThan(position.frame.maxY, card.frame.minY)
        XCTAssertLessThanOrEqual(decline.frame.maxX, card.frame.minX)
        XCTAssertGreaterThanOrEqual(accept.frame.minX, card.frame.maxX)
        XCTAssertTrue(any(app, "message-request-text").exists)
        snapshot(app, "\(device)-light-refined-request-cards")
        decline.tap()
        waitFor(any(app, "request-follow-up"))
        waitFor(any(app, "request-card"))
        XCTAssertEqual(any(app, "request-position").label, "Request 1 of 3")
    }
}
