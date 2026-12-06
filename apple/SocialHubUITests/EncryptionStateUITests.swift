// The encryption label in both states (owner, 6 Dec 2026; docs/reports/post-quantum.md §8):
// "Post-quantum end-to-end encrypted" only for a call on the hybrid suite (`-SHPostQuantumCall`,
// the demo stand-in for the core's `call_keys` answer), "End-to-end encrypted" otherwise; the
// Verify encryption panel says the full sentence. Live chats (the chat line, chat info and group
// info) take the flag from the core's chat list: SocialHubKit EncryptionLabelTests and
// crates/socialhub-server/tests/post_quantum.rs. Named screenshots call-incoming-pq /
// call-incoming-classical (web previews CallScreen?variant=incoming|incomingClassical).
//
// Web counterpart: frontend/tests/components/encryption-state.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class EncryptionStateUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testIncomingCallSaysPostQuantumOnlyOnTheHybridSuite() {
        for (flag, label, name) in [(["-SHPostQuantumCall"], "Post-quantum end-to-end encrypted voice call", "pq"),
                                    ([], "End-to-end encrypted voice call", "classical")] {
            let app = launch(section: "chats", extra: ["-SHIncomingCall", "christopher"] + flag)
            let kind = app.descendants(matching: .any)["call-incoming-kind"]
            waitFor(kind, timeout: 10)
            XCTAssertEqual(kind.label, label)
            XCTAssertEqual(kind.value as? String, name == "pq" ? "post-quantum" : "classical")
            snapshot(app, "call-incoming-\(name)")
            app.terminate()
        }
    }

    func testRunningCallAndVerifyEncryptionNameTheState() {
        let app = launch(section: "chats", extra: ["-SHPostQuantumCall"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        app.buttons["chat-call"].tap()
        let label = app.descendants(matching: .any)["call-encryption"]
        waitFor(label, timeout: 10)
        XCTAssertEqual(label.label, "This call is post-quantum end-to-end encrypted.")
        let options = app.buttons["call-options"]
        waitFor(options, timeout: 10)
        options.tap()
        app.buttons["call-verify"].tap()
        let sentence = app.staticTexts["call-verify-encryption"]
        waitFor(sentence)
        XCTAssertEqual(sentence.label, "This call is post-quantum end-to-end encrypted.")
    }
}
