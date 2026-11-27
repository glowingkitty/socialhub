// Local profile, consent versions, username rules, banner queue, request summary and the legal
// markdown blocks. Mirrors frontend/tests/unit/guest-identity.spec.ts.
import XCTest
@testable import SocialHubKit

final class LocalProfileTests: XCTestCase {
    private func makeStore() -> (LocalProfileStore, UserDefaults) {
        let name = "LocalProfileTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (LocalProfileStore(defaults: defaults), defaults)
    }

    func testUsernameRulesAndNormalising() {
        XCTAssertEqual(LocalUsername.problem("ab"), "Use at least 3 characters.")
        XCTAssertEqual(LocalUsername.problem(String(repeating: "a", count: 41)), "Use at most 40 characters.")
        XCTAssertEqual(LocalUsername.problem("1abc"), "Start with a letter.")
        XCTAssertEqual(LocalUsername.problem("ab-c"), "Use lowercase letters, numbers and _ only.")
        XCTAssertEqual(LocalUsername.problem("river_jo"), "")
        XCTAssertEqual(LocalUsername.normalize("River Jo-Ann!"), "river_jo_ann")
        XCTAssertEqual(LocalUsername.normalize("Mika  42"), "mika_42")
        XCTAssertEqual(LocalUsername.normalize(String(repeating: "x", count: 50)).count, 40)
    }

    func testConsentStoresCurrentVersionsUnderTheWebKeys() throws {
        let (store, defaults) = makeStore()
        XCTAssertFalse(store.hasProfile)
        let consent = store.accept(username: "mika_42", now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(consent.acceptedAt, "1970-01-01T00:00:00.000Z")
        XCTAssertTrue(store.hasProfile)
        XCTAssertEqual(store.username, "mika_42")
        let raw = try XCTUnwrap(defaults.string(forKey: "socialhub-consent"))
        let decoded = try JSONDecoder().decode(LocalConsent.self, from: Data(raw.utf8))
        XCTAssertEqual(decoded.terms, "2026-11-27-r2-draft")
        XCTAssertEqual(decoded.privacy, "2026-11-27-r2-draft")
        XCTAssertTrue(try XCTUnwrap(defaults.string(forKey: "socialhub-local-profile")).contains("\"username\":\"mika_42\""))
    }

    func testStaleVersionAsksAgain() {
        let (store, _) = makeStore()
        store.setUsername("sam_1")
        store.storeConsent(LocalConsent(acceptedAt: "2026-01-01T00:00:00.000Z", terms: "2026-01-01-draft", privacy: LegalVersions.privacy))
        XCTAssertFalse(store.hasProfile)
        XCTAssertTrue(store.needsRenewal)
        store.forget()
        XCTAssertEqual(store.username, "")
        XCTAssertNil(store.consent)
    }

    func testUsernameCheckSuggestsFreeAlternatives() {
        let taken: Set<String> = ["marco", "marco_2"]
        let check = UsernameCheck.fixture("marco", taken: taken)
        XCTAssertFalse(check.available)
        XCTAssertEqual(check.suggestions, ["marco_3", "marco_4", "marco_5"])
        XCTAssertEqual(UsernameCheck.fixture("river_jo", taken: taken), UsernameCheck(valid: true, available: true, suggestions: []))
        XCTAssertFalse(UsernameCheck.fixture("x", taken: taken).valid)
    }

    func testBannerQueueKeepsThreeAndIgnoresDuplicates() {
        var queue = BannerQueue()
        for name in ["river_jo", "mika_42", "sam", "ada"] {
            queue.push(.request(PendingRequest(id: name, personId: "acct:\(name)", name: name)))
        }
        XCTAssertEqual(queue.list.map(\.id), ["request-mika_42", "request-sam", "request-ada"])
        XCTAssertFalse(queue.push(.request(PendingRequest(id: "sam", personId: "acct:sam", name: "sam"))))
        queue.dismiss("request-sam")
        XCTAssertEqual(queue.list.count, 2)
        XCTAssertEqual(InAppBanner.accepted(id: "1", name: "sam", personId: "acct:sam").spokenLabel,
                       "Connection accepted: sam accepted your request. You can chat now")
        XCTAssertEqual(InAppBanner.message(id: "1", sender: "mika_42", text: "", conversationId: "c").body, "Sent a message")
    }

    func testRequestSummaryAndBadge() {
        let one = [PendingRequest(id: "r1", personId: "acct:a1", name: "river_jo")]
        XCTAssertEqual(PendingRequest.summary(one), "river_jo wants to connect")
        XCTAssertEqual(PendingRequest.summary(one + one + one), "3 people want to connect")
        XCTAssertNil(PendingRequest.badge(0))
        XCTAssertEqual(PendingRequest.badge(9), "9")
        XCTAssertEqual(PendingRequest.badge(12), "9+")
    }

    func testLegalMarkdownBlocks() {
        let source = "# Terms\n\nIntro line\ncontinues **here**.\n\n## Scope\n- one\n  wrapped\n- [two](https://example.org)\nAfter\n#### not a heading\n"
        XCTAssertEqual(LegalMarkdown.blocks(source), [
            .heading(level: 1, text: "Terms"),
            .paragraph("Intro line continues **here**."),
            .heading(level: 2, text: "Scope"),
            .list(["one wrapped", "[two](https://example.org)"]),
            .paragraph("After #### not a heading"),
        ])
    }
}
