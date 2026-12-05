// The About me story (owner request, 5 Dec 2026; web tests/flows/about-story.spec.ts): in your
// own About me, add prompt cards, reorder them with Move up / Move down and the drag handle, edit
// (count n/250) and delete; the order is kept when the tab is opened again. Screenshots
// own-story-empty and own-story-prompt-form match frontend/scripts/apple-reference.mjs.
// Public/private items, the linked project and photos for connections and strangers need a live
// account: covered by the web's tests/real/about-story.spec.ts.
//
// Written, not run (apple/README.md "Written but unrun"): Apple tests are not run on the Mac.
import XCTest

final class AboutStoryUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let page = app.scrollViews.firstMatch
        for _ in 0..<14 where !(target.exists && target.isHittable) { page.swipeUp() }
    }

    private func openStory(_ app: XCUIApplication) {
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
        let add = app.buttons["story-add-prompt"]
        reveal(app, add)
        waitFor(add)
    }

    private func addPrompt(_ app: XCUIApplication, _ prompt: String, _ answer: String) {
        app.buttons["story-add-prompt"].tap()
        let choice = app.buttons["story-prompt-\(prompt)"]
        waitFor(choice)
        choice.tap()
        let field = app.textViews["story-answer"].exists ? app.textViews["story-answer"] : app.textFields["story-answer"]
        waitFor(field)
        field.tap()
        field.typeText(answer)
        app.buttons["story-form-save"].tap()
        waitFor(any(app, "story-status"))
    }

    private func expectEventually(timeout: TimeInterval = 5, _ condition: @escaping () -> Bool,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertTrue(condition(), "Condition not met in time", file: file, line: line)
    }

    private func order(_ app: XCUIApplication) -> [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'story-row-'")).allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { $0.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ") }
    }

    func testPromptCardsAreAddedReorderedEditedAndDeleted() {
        let app = launch()
        openStory(app)
        snapshot(app, "own-story-empty")

        app.buttons["story-add-prompt"].tap()
        waitFor(app.buttons["story-prompt-happiest_when"])
        snapshot(app, "own-story-prompt-form")
        app.buttons["story-form-cancel"].tap()

        addPrompt(app, "happiest_when", "Cycling to the lake")
        addPrompt(app, "ask_me_about", "Fixing old radios")
        addPrompt(app, "small_joy", "Fresh bread")
        XCTAssertTrue(order(app)[0].contains("Cycling"))

        // Move up / Move down.
        app.buttons["Move up Ask me about…"].tap()
        expectEventually { self.order(app).first?.contains("radios") == true }
        app.buttons["Move down Ask me about…"].tap()
        expectEventually { self.order(app).first?.contains("Cycling") == true }

        // Drag the last card's handle above the first.
        let handle = app.descendants(matching: .any)["Drag to reorder A small thing that makes my day…"].firstMatch
        let firstRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'story-row-'")).firstMatch
        handle.press(forDuration: 0.1, thenDragTo: firstRow)
        expectEventually { self.order(app).first?.contains("bread") == true }

        // Edit: the count follows the answer.
        app.buttons["Edit A small thing that makes my day…"].tap()
        let field = app.textViews["story-answer"].exists ? app.textViews["story-answer"] : app.textFields["story-answer"]
        waitFor(field)
        field.tap()
        field.typeText(" and coffee")
        XCTAssertEqual(any(app, "story-answer-count").label, "22/250")
        app.buttons["story-form-save"].tap()
        expectEventually { self.order(app).first?.contains("coffee") == true }

        // Delete.
        app.buttons["Delete Ask me about…"].tap()
        expectEventually { self.order(app).count == 2 }

        // Kept when About me is opened again, in the same order.
        app.buttons["profile-tab-Posts"].tap()
        app.buttons["profile-tab-About me"].tap()
        reveal(app, app.buttons["story-add-prompt"])
        expectEventually { self.order(app).count == 2 && self.order(app).first?.contains("coffee") == true }
    }

    func testTheStoryHoldsAtMostTwelveItems() {
        let app = launch()
        openStory(app)
        for index in 0..<12 { addPrompt(app, "proud_of", "Item \(index)") }
        XCTAssertFalse(app.buttons["story-add-prompt"].isEnabled)
        XCTAssertTrue(app.staticTexts["Your story has 12 items, the most it can hold."].exists)
    }
}
