// Group calls UI tests (docs/specs/calls.md "Group calls"), demo mode: the group chat's call button
// calls the whole group; members join one after another (tiles), the same security code for
// everyone, mute on your own tile, minimise and leave with the "Group voice call" history lines; a
// video call fills the three video seats; the incoming group sheet (`-SHIncomingCall makers`) with
// Join with camera off, Decline, and the header's Join button while the call runs. Named
// screenshots group-call-active / group-call-video / group-call-incoming / group-call-join in light
// and dark (web previews GroupCallScreen?variant=active|video|incoming and the chat header's Join).
//
// Web counterparts: frontend/tests/flows/group-calls.spec.ts, frontend/src/lib/components/GroupCallScreen.preview.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class GroupCallsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
    private func tiles(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'group-tile'"))
    }

    func testGroupVoiceCallMembersJoinVerifyLeaveAndHistory() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["chat-makers"])
            app.buttons["chat-makers"].tap()
            // Group chats have the same one call button as one-to-one chats (tap: voice, hold: video).
            waitFor(app.buttons["chat-call"])
            XCTAssertEqual(app.buttons["chat-call"].label, "Call Friday Makers")
            app.buttons["chat-call"].tap()
            waitFor(app.descendants(matching: .any)["group-call-screen"])
            XCTAssertEqual(app.staticTexts["call-status"].label, "Ringing the group…")
            // The members join one after another: you and three others.
            let deadline = Date().addingTimeInterval(15)
            while tiles(app).count < 4 && Date() < deadline { pause(0.3) }
            XCTAssertEqual(tiles(app).count, 4)
            XCTAssertTrue(app.staticTexts["call-status"].label.hasPrefix("4 people · "))
            XCTAssertEqual(app.descendants(matching: .any)["group-tile-self"].label, "You")

            app.buttons["call-options"].tap()
            app.buttons["call-verify"].tap()
            waitFor(app.descendants(matching: .any)["call-code"])
            XCTAssertTrue(app.staticTexts["Everyone in the call sees the same four. Compare them with the others: if they match, nobody else can listen in."].exists)
            app.buttons["call-verify-done"].tap()

            app.buttons["call-mute"].tap()
            XCTAssertEqual(app.descendants(matching: .any)["group-tile-self"].label, "You, muted")
            snapshot(app, "group-call-active-\(appearance)")

            app.buttons["call-minimize"].tap()
            waitFor(app.descendants(matching: .any)["call-header-control"])
            app.buttons["call-header-time"].tap()
            app.buttons["call-end"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 1.5))
            // One card for the group call (Marco, 13 Dec 2026).
            let header = app.descendants(matching: .any).matching(identifier: "call-card-header").firstMatch
            waitFor(header)
            XCTAssertTrue(header.label.hasPrefix("Group voice call · "))
            XCTAssertFalse(app.descendants(matching: .any)["call-line"].exists)
            app.terminate()
        }
    }

    func testGroupVideoCallFillsThreeVideoSeats() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-makers"])
        app.buttons["chat-makers"].tap()
        waitFor(app.buttons["chat-call"])
        app.buttons["chat-call"].press(forDuration: 0.8)
        waitFor(app.descendants(matching: .any)["group-call-screen"])
        let deadline = Date().addingTimeInterval(15)
        while tiles(app).count < 4 && Date() < deadline { pause(0.3) }
        // You and two others hold the video seats; the fourth is audio only.
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "group-tile-video").count, 3)
        snapshot(app, "group-call-video-light")
        app.buttons["call-camera"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "group-tile-video").count, 2)
        app.buttons["call-end"].tap()
    }

    func testIncomingGroupCallJoinWithCameraOffDeclineAndJoinButton() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHIncomingCall", "makers", "-SHIncomingVideo"])
            let sheet = app.descendants(matching: .any)["group-call-incoming"]
            waitFor(sheet)
            XCTAssertEqual(app.staticTexts["group-call-caller"].label, "Marco is calling the group")
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'are in the call'")).count > 0)
            snapshot(app, "group-call-incoming-\(appearance)")
            app.buttons["call-accept-voice"].tap()
            waitFor(app.descendants(matching: .any)["group-call-screen"])
            XCTAssertEqual(app.buttons["call-camera"].label, "Turn camera on")
            app.buttons["call-end"].tap()
            app.terminate()

            let again = launch(appearance: appearance, section: "chats", extra: ["-SHIncomingCall", "makers"])
            waitFor(again.descendants(matching: .any)["group-call-incoming"])
            again.buttons["call-decline"].tap()
            // The call still runs: the group's header offers Join.
            again.buttons["chat-makers"].tap()
            let join = again.buttons["chat-join-call"]
            waitFor(join)
            XCTAssertEqual(join.label, "Join the voice call in Friday Makers, 2 people in it")
            snapshot(again, "group-call-join-\(appearance)")
            join.tap()
            waitFor(again.descendants(matching: .any)["group-call-screen"])
            again.terminate()
        }
    }
}
