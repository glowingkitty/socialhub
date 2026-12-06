// "Send test notification" (docs/specs/push-notifications.md): the same server answers read the
// same as on the web, and the op carries this device's token.
// Web counterparts: frontend/src/lib/push-test.ts, frontend/tests/unit/push-test.spec.ts
import XCTest
@testable import SocialHubKit

@MainActor
final class PushTestTests: XCTestCase {
    /// The same vectors as the web's frontend/tests/unit/push-test.spec.ts.
    func testSharedVectors() async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/push-test.vectors.json")
        let vectors = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let cases = vectors["cases"].array ?? []
        XCTAssertGreaterThan(cases.count, 3)
        for c in cases {
            let name = c["name"].string ?? ""
            let view = PushTest.describe(c["wire"], here: c["here"].string ?? "")
            let expected = (c["lines"].array ?? []).map {
                PushTestLine(label: $0["label"].string ?? "", status: $0["status"].string ?? "", ok: $0["ok"].bool ?? false)
            }
            XCTAssertEqual(view.lines, expected, name)
            XCTAssertEqual(view.note, c["note"].string, name)
        }
    }

    func testSendsTheTokenOfThisDevice() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "PushTestTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.pushTestResult = ["apns_configured": true, "devices": [
            ["channel": "apns", "platform": "ios", "this_device": true, "ok": true, "status": 200, "removed": false],
        ]]
        let result = try await session.sendTestPush(apnsToken: "00ff")
        XCTAssertEqual(bridge.args(of: "push_test"), ["apns_token": "00ff"])
        XCTAssertEqual(PushTest.describe(result, here: "This iPhone").lines,
                       [PushTestLine(label: "This iPhone", status: "Sent. It should appear in a few seconds.", ok: true)])
        _ = try await session.sendTestPush(apnsToken: nil)
        XCTAssertEqual(bridge.args(of: "push_test"), [:])
        XCTAssertEqual(PushTest.errorMessage(NSError(domain: "core", code: 1, userInfo: [NSLocalizedDescriptionKey: "429: push_test_limited"])),
                       "Too many tests. Try again in a minute.")
    }
}
