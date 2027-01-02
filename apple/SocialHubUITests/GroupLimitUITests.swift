// The sixth person in a guest's group: the free way first, then Plus.
// Screenshots: <device>-<appearance>-limit-{group,video,file}.
//
// Web counterpart: frontend/tests/components/limit-sheet.spec.ts
import XCTest

final class GroupLimitUITests: SocialHubUITestCase {
    private func people(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-person-'"))
    }

    private func openPeople(_ app: XCUIApplication) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["chooser-new-group"])
        app.buttons["chooser-new-group"].tap()
        let field = app.textFields["new-group-name"]
        waitFor(field)
        field.tap()
        typeText(into: field, "Supper club")
        app.buttons["new-group-next"].tap()
        waitFor(people(app).firstMatch)
    }

    func testTheSheetComesWithOnePersonTooMany() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHLook", "refined", "-SHGuestPlus", "-SHGuestPlusPrices", "-SHGroupLimit", "3"])
            openPeople(app)
            people(app).element(boundBy: 0).tap()
            people(app).element(boundBy: 1).tap()
            XCTAssertFalse(app.buttons["limit-free"].exists)
            people(app).element(boundBy: 2).tap()
            waitFor(app.buttons["limit-free"])
            XCTAssertLessThan(app.buttons["limit-free"].frame.minY, app.buttons["limit-plus"].frame.minY)
            snapshot(app, "\(device)-\(appearance)-limit-group")
            app.buttons["limit-free"].tap()
            waitFor(app.buttons["new-group-create"])
            XCTAssertEqual(people(app).matching(NSPredicate(format: "isSelected == true")).count, 2)
            app.terminate()
        }
    }

    func testABigVideoCanGoSmallerAndOtherFilesOnlyWithPlus() {
        for (kind, appearance) in [("video", "dark"), ("video", "light"), ("file", "light")] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHLook", "refined", "-SHGuestPlus", "-SHGuestPlusPrices", "-SHFileLimit", kind])
            waitFor(app.buttons["limit-plus"])
            XCTAssertEqual(app.buttons["limit-free"].exists, kind == "video")
            snapshot(app, "\(device)-\(appearance)-limit-\(kind)")
            app.buttons["limit-later"].tap()
            XCTAssertTrue(app.buttons["limit-plus"].waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }
}
