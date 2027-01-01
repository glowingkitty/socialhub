// Settings → Account (docs/specs/account-page.md). Web counterpart: tests/flows/refined-settings/account.spec.ts
import XCTest
@testable import SocialHubKit

final class AccountPagesTests: XCTestCase {
    func testWhatWeKeepSaysWhatWhyAndHowLong() {
        let all = KeptData.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for item in all { for text in [item.what, item.why, item.until] { XCTAssertFalse(text.isEmpty, item.id) } }
        // The same lines as the web's kept.ts.
        XCTAssertEqual(KeptData.items(account: true).map(\.id), ["chats", "files", "posts", "contacts", "backup", "email", "connections", "calls", "public",
                                                                  "events", "plan", "devices", "security", "reports", "questions", "copies"])
        XCTAssertEqual(KeptData.items(account: false).map(\.id), ["chats", "files", "posts", "device", "connections", "calls", "events", "reports",
                                                                   "questions", "copies"])
    }

    func testErrorsInWords() {
        let now = Date(timeIntervalSince1970: 1_798_800_000)
        XCTAssertTrue(AccountCopy.errorText(CoreError("429: username_changed_recently_retry_in_864000s"), now: now).contains("11"))
        XCTAssertEqual(AccountCopy.errorText(CoreError("409: username_taken")), L10n.Account.errorUsernameTaken)
        XCTAssertEqual(AccountCopy.errorText(CoreError("409: account_conflict")), L10n.Account.errorEmailUsed)
        XCTAssertEqual(AccountCopy.errorText(CoreError("429: data_request_rate_limited")), L10n.Settings.errorTooManyAttempts)
        XCTAssertEqual(AccountCopy.errorText(CoreError("500: internal")), L10n.Common.errorGeneric)
    }

    func testTheWordAndTheAddress() {
        XCTAssertTrue(AccountCopy.confirms(" delete "))
        XCTAssertFalse(AccountCopy.confirms("DELET"))
        XCTAssertTrue(AccountCopy.looksLikeEmail("new@example.org"))
        XCTAssertFalse(AccountCopy.looksLikeEmail("not an address"))
    }
}

@MainActor
final class LiveAccountTests: XCTestCase {
    private func session(_ bridge: FakeBridge) -> LiveSession {
        let defaults = UserDefaults(suiteName: "account-\(UUID().uuidString)")!
        return LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore()),
                           profileStore: LocalProfileStore(defaults: defaults), autoPoll: false, sleep: { _ in })
    }

    func testANewUsernameShowsAtOnce() async throws {
        let bridge = FakeBridge(), live = session(bridge)
        live.adopt(CoreStatus(["signed_in": true, "account": ["id": "me1", "username": "ari"], "email": "old@example.org"]))
        await live.finishBackgroundWork()
        bridge.stubs["username_change"] = ["changed": true]
        bridge.stubs["status"] = ["signed_in": true, "account": ["id": "me1", "username": "mara_berlin"], "email": "old@example.org"]
        try await live.changeUsername("mara_berlin")
        XCTAssertEqual(bridge.args(of: "username_change"), ["username": "mara_berlin"])
        XCTAssertEqual(live.username, "mara_berlin")
    }

    func testANewEmailNeedsItsCode() async throws {
        let bridge = FakeBridge(), live = session(bridge)
        live.adopt(CoreStatus(["signed_in": true, "account": ["id": "me1", "username": "ari"], "email": "old@example.org"]))
        await live.finishBackgroundWork()
        bridge.stubs["email_change_code"] = ["verification_id": "v1"]
        bridge.stubs["email_change"] = ["changed": true]
        let id = try await live.sendEmailChangeCode("new@example.org")
        bridge.stubs["status"] = ["signed_in": true, "account": ["id": "me1", "username": "ari"], "email": "new@example.org"]
        try await live.changeEmail("new@example.org", verificationId: id, code: "123456")
        XCTAssertEqual(bridge.args(of: "email_change"), ["email": "new@example.org", "verification_id": "v1", "code": "123456"])
        XCTAssertEqual(live.status?.email, "new@example.org")
    }

    func testAQuestionAboutTheData() async throws {
        let bridge = FakeBridge(), live = session(bridge)
        bridge.stubs["data_request"] = ["id": "r1", "status": "received"]
        let id = try await live.askAboutData(.pause, message: "Please pause suggestions.", email: nil)
        XCTAssertEqual(id, "r1")
        XCTAssertEqual(bridge.args(of: "data_request"), ["kind": "pause", "message": "Please pause suggestions.", "email": .null])
    }
}
