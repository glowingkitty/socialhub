// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
// whom"), demo mode: a chat that came through your profile link (`-SHLinkChatReceived`) keeps its
// call button in the header, dimmed ("Not available"); a tap explains instead of calling. A chat
// with someone you've met calls as before (CallsUITests). Named screenshot call-locked (web
// preview ChatCallButton?variant=notMetLink, flow tests/flows/calls-met-only.spec.ts).
//
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatCallLockedUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTheCallButtonExplainsForSomeoneNotMet() {
        let app = launch(section: "chats", extra: ["-SHLinkChatReceived", "christopher"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let call = app.buttons["chat-call"]
        waitFor(call)
        XCTAssertEqual(call.value as? String, "Not available")
        call.tap()
        // Nothing rings; the explanation shows under the button.
        XCTAssertFalse(app.descendants(matching: .any)["call-screen"].waitForExistence(timeout: 2))
        snapshot(app, "\(device)-light-call-locked")
        // Writing still works.
        waitFor(app.descendants(matching: .any)["message-composer"])
    }

    func testSomeoneMetIsCalledAsBefore() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let call = app.buttons["chat-call"]
        waitFor(call)
        XCTAssertNotEqual(call.value as? String, "Not available")
        call.tap()
        waitFor(app.descendants(matching: .any)["call-screen"])
    }
}
