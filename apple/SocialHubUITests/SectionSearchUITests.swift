// Fixture search and its screenshot states. Web counterpart: frontend/tests/flows/section-search.spec.ts.
import XCTest

final class SectionSearchUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testPeopleGatheringsAndChatsSearch() {
        let cases = [
            ("people", "filter-search", "filter-apply", "LÉNA", "person-lena", "person-marco"),
            ("events", "events-search", "show-results", "QUIET CRAFT COLLECTIVE", "event-crafting", "event-drawing-circle"),
            ("spaces", "spaces-search", "show-results", "COMMON GROUND CAFE", "space-cafe", "space-xhain"),
            ("chats", "filter-search", "filter-apply", "CAKE DUTY", "chat-row-makers", "chat-row-lena"),
        ]
        for (section, searchID, applyID, query, matching, excluded) in cases {
            let app = launch(section: section)
            waitFor(app.buttons["open-filter"])
            app.buttons["open-filter"].tap()
            let field = app.textFields[searchID]
            waitFor(field)
            typeText(into: field, query)
            app.buttons[applyID].tap()
            waitFor(element(app, matching))
            XCTAssertFalse(element(app, excluded).exists)
            app.terminate()
        }
    }

    func testPostSearchAndCaptionHighlights() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            app.buttons["open-filter"].tap()
            let search = app.textFields["search-posts"]
            waitFor(search)
            typeText(into: search, "LÁMP PROTOTYPE")
            app.buttons["show-results"].tap()
            let photo = app.buttons["post-media-demo-post-folded-light"]
            waitFor(photo)
            XCTAssertFalse(app.buttons["post-media-demo-post-ink-in-motion"].exists)
            snapshot(app, "\(device)-\(appearance)-posts-search-highlight")
            photo.tap()
            waitFor(element(app, "media-viewer"))
            waitFor(app.buttons["close-media"])
            snapshot(app, "\(device)-\(appearance)-posts-search-viewer")
            app.terminate()
        }
    }

    func testEmptyProfilePostsAndEventsHideViewControls() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            app.buttons["open-filter"].tap()
            let search = app.textFields["filter-search"]
            waitFor(search)
            typeText(into: search, "Ada")
            app.buttons["filter-apply"].tap()
            let ada = app.buttons["person-example-person-1"]
            waitFor(ada)
            ada.tap()
            waitFor(element(app, "profile-posts-empty"))
            assertViewControlsHidden(app)
            snapshot(app, "\(device)-\(appearance)-person-posts-empty")

            let events = app.buttons["profile-tab-Events"]
            let tabs = app.descendants(matching: .any)["profile-tabs"].firstMatch
            waitFor(tabs)
            if !events.isHittable { tabs.swipeLeft() }
            waitFor(events)
            events.tap()
            waitFor(app.staticTexts["No events match your search."])
            assertViewControlsHidden(app)
            XCTAssertFalse(element(app, "community-map").exists)
            snapshot(app, "\(device)-\(appearance)-person-events-empty")
            app.terminate()
        }
    }

    func testGatheringDetailSearchHighlights() {
        let cases = [
            ("events", "events-search", "CRAFTING", "event-crafting", "event-detail"),
            ("spaces", "spaces-search", "COMMON GROUND CAFE", "space-cafe", "space-detail"),
        ]
        for appearance in ["light", "dark"] {
            for (section, fieldID, query, cardID, detailID) in cases {
                let app = launch(appearance: appearance, section: section)
                let filter = app.buttons["open-filter"]
                waitFor(filter)
                filter.tap()
                let field = app.textFields[fieldID]
                waitFor(field)
                typeText(into: field, query)
                app.buttons["show-results"].tap()
                let card = app.buttons[cardID]
                waitFor(card)
                card.tap()
                waitFor(element(app, detailID))
                snapshot(app, "\(device)-\(appearance)-\(section)-search-detail")
                app.terminate()
            }
        }
    }

    private func assertViewControlsHidden(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for id in ["toggle-grid", "toggle-map", "open-filter"] {
            XCTAssertFalse(app.buttons[id].exists, id, file: file, line: line)
        }
    }
}
