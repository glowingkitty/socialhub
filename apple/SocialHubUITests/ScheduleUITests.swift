// Scheduling interaction and named states matching frontend/scripts/apple-reference.mjs.
// See frontend/src/lib/components/MessageSchedule.tsx.
import XCTest

final class ScheduleUITests: SocialHubUITestCase {
    func testHoldingSendSchedulesAndCancelsWithoutSending() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        typeText(into: field, "I’ll meet you at the station at ten.")
        let send = app.buttons["send-message"]
        waitFor(send)
        send.press(forDuration: 0.65)
        waitFor(app.buttons["schedule-save"])
        snapshot(app, "\(device)-light-message-schedule-date")
        app.buttons["schedule-save"].tap()
        waitFor(app.buttons["schedule-edit"].firstMatch)
        snapshot(app, "\(device)-light-message-schedule-list")
        app.buttons["schedule-cancel"].firstMatch.tap()
        app.buttons["schedule-confirm-cancel"].tap()
        XCTAssertTrue(app.buttons["schedule-confirm-cancel"].waitForNonExistence(timeout: 4))
        app.buttons["schedule-close"].tap()
        XCTAssertFalse(app.staticTexts["I’ll meet you at the station at ten."].exists)
    }

    func testHoldingPostShowsItsDatePickerAndScheduledList() {
        let app = launch(section: "posts")
        let input = app.descendants(matching: .any)["post-text-input"].firstMatch
        waitFor(input)
        input.tap()
        typeText(into: input, "The community garden opens tomorrow morning.")
        let post = app.buttons["share-post"]
        waitFor(post)
        post.press(forDuration: 0.65)
        waitFor(app.buttons["schedule-save"])
        snapshot(app, "\(device)-light-post-schedule-date")
        app.buttons["schedule-save"].tap()
        // Owner, build 14: once scheduled, every sheet closes and Posts shows: no empty blurred
        // cover is left (two composer views share one model), and the field is empty again.
        XCTAssertTrue(app.buttons["schedule-save"].waitForNonExistence(timeout: 6))
        waitFor(input)
        XCTAssertTrue(input.isHittable, "Posts is usable again, nothing covers it")
        XCTAssertFalse(((input.value as? String) ?? "").contains("garden"), "the scheduled text left the composer")
        // The scheduled post is in the list: write again, hold Post, open the list.
        input.tap()
        typeText(into: input, "Another one.")
        post.press(forDuration: 0.65)
        waitFor(app.buttons["schedule-list"])
        app.buttons["schedule-list"].tap()
        waitFor(app.staticTexts["The community garden opens tomorrow morning."].firstMatch)
        app.buttons["schedule-edit"].firstMatch.tap()
        waitFor(app.descendants(matching: .any)["schedule-text"].firstMatch)
        app.buttons["schedule-list"].tap()
        app.buttons["schedule-cancel"].firstMatch.tap()
        app.buttons["schedule-confirm-cancel"].tap()
        XCTAssertTrue(app.buttons["schedule-confirm-cancel"].waitForNonExistence(timeout: 4))
    }
}
