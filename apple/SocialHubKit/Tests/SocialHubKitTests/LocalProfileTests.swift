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
        let consent = store.accept(name: " Mika ", now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(consent.acceptedAt, "1970-01-01T00:00:00.000Z")
        XCTAssertTrue(store.hasProfile)
        XCTAssertEqual(store.name, "Mika")
        XCTAssertEqual(store.username, "", "guests have no username")
        let raw = try XCTUnwrap(defaults.string(forKey: "socialhub-consent"))
        let decoded = try JSONDecoder().decode(LocalConsent.self, from: Data(raw.utf8))
        XCTAssertEqual(decoded.terms, "2026-12-07-draft")
        XCTAssertEqual(decoded.privacy, "2026-12-07-draft")
        // The private name is in the sealed private settings, never in UserDefaults.
        XCTAssertTrue(try XCTUnwrap(PrivatePrefs.for(defaults).string(forKey: "socialhub-local-profile")).contains("\"name\":\"Mika\""))
        XCTAssertNil(defaults.object(forKey: "socialhub-local-profile"))
    }

    /// Minimum age 16 (7 Dec 2026): the checkbox says so, with the web's exact words; nothing
    /// about a birth date is stored, only the versions and the time.
    func testConsentCheckboxConfirmsTheMinimumAge() throws {
        XCTAssertEqual(ConsentCopy.label, "I’m 16 or older and accept the Terms of Use and the Privacy Policy")
        XCTAssertTrue(ConsentCopy.watch.contains("16 or older"))
        let (store, defaults) = makeStore()
        _ = store.accept(name: "Mika", now: Date(timeIntervalSince1970: 0))
        let raw = try XCTUnwrap(defaults.string(forKey: "socialhub-consent"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["acceptedAt", "terms", "privacy"])
    }

    /// Migration (30 Nov 2026), web `migrateStoredProfile`: an old record with only a username
    /// keeps it as the name until edited; nothing is dropped.
    func testUsernameOnlyRecordBecomesTheName() {
        let (store, defaults) = makeStore()
        defaults.set(#"{"username":"ari_a"}"#, forKey: LocalProfileStore.profileKey)
        XCTAssertEqual(store.name, "ari_a")
        XCTAssertNil(defaults.object(forKey: LocalProfileStore.profileKey), "moved to the sealed private settings")
        XCTAssertEqual(store.username, "ari_a")
        store.setName("Ari")
        XCTAssertEqual(store.name, "Ari")
        XCTAssertEqual(store.username, "ari_a")
        XCTAssertTrue(LocalProfileStore.migrate(name: "  ", username: "ari_a") == ("ari_a", "ari_a"))
        XCTAssertTrue(LocalProfileStore.migrate(name: nil, username: nil) == ("", ""))
    }

    func testSignupStepsAreOrderedInOnePlace() {
        // Owner design (23 Dec 2026): the public picture first, then the private name and face.
        XCTAssertEqual(SignupSteps.order, [.account, .publicPhoto, .privateProfile, .background, .interests, .people])
        XCTAssertEqual(SignupSteps.next(after: .account), .publicPhoto)
        XCTAssertEqual(SignupSteps.firstPhotoStep, .public)
        XCTAssertEqual(SignupSteps.next(after: .publicPhoto), .privateProfile)
        XCTAssertEqual(SignupSteps.next(after: .privateProfile), .background)
        XCTAssertEqual(SignupSteps.next(after: .background), .interests)
        XCTAssertEqual(SignupSteps.photoKind(.privateProfile), .private)
        XCTAssertNil(SignupSteps.photoKind(.background))
        XCTAssertTrue(SignupSteps.progress(.publicPhoto) == (1, 5))
        XCTAssertTrue(SignupSteps.progress(.privateProfile) == (2, 5))
        XCTAssertTrue(SignupSteps.progress(.background) == (3, 5))
        XCTAssertTrue(SignupSteps.progress(.interests) == (4, 5))
        XCTAssertEqual(SignupSteps.next(after: .interests), .people)
        XCTAssertNil(SignupSteps.next(after: .people))
        XCTAssertEqual(ProfileImageCopy.stepProgress(.public), "Step 1 of 5 · optional")
        XCTAssertEqual(PrivateName.stepProgress, "Step 2 of 5 · photo required")
    }

    func testStaleVersionAsksAgain() {
        let (store, _) = makeStore()
        store.setName("Sam")
        store.storeConsent(LocalConsent(acceptedAt: "2026-01-01T00:00:00.000Z", terms: "2026-01-01-draft", privacy: LegalVersions.privacy))
        XCTAssertFalse(store.hasProfile)
        XCTAssertTrue(store.needsRenewal)
        store.forget()
        XCTAssertEqual(store.name, "")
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

    func testBannerQueuePreservesArrivalOrderAndIgnoresDuplicates() {
        var queue = BannerQueue()
        for name in ["river_jo", "mika_42", "sam", "ada"] {
            queue.push(.request(PendingRequest(id: name, personId: "acct:\(name)", name: name)))
        }
        XCTAssertEqual(queue.list.map(\.id), ["request-river_jo", "request-mika_42", "request-sam", "request-ada"])
        XCTAssertFalse(queue.push(.request(PendingRequest(id: "sam", personId: "acct:sam", name: "sam"))))
        queue.dismiss("request-river_jo")
        XCTAssertEqual(queue.list.first?.id, "request-mika_42")
        XCTAssertEqual(queue.list.count, 3)
        XCTAssertEqual(InAppBanner.accepted(id: "1", name: "sam", personId: "acct:sam").spokenLabel,
                       "Connection accepted: sam accepted your request. You can chat now")
        XCTAssertEqual(InAppBanner.message(id: "1", sender: "mika_42", text: "", conversationId: "c").body, "Sent a message")
    }

    func testRequestWordingAndBadge() {
        XCTAssertEqual(RequestCopy.pending(1), "1 person says you’ve met")
        XCTAssertEqual(RequestCopy.pending(3), "3 people say you’ve met")
        XCTAssertEqual(InAppBanner.request(PendingRequest(id: "r1", personId: "acct:a1", name: "Ari")).title, "Ari says you’ve met")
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

    func testPrivacyPolicyKeepsTheShieldDisclosureTogether() {
        let heading = "Known child sexual abuse material"
        let text = "[SocialHub] accesses Shield by Project Arachnid (https://projectarachnid.ca)."
        XCTAssertEqual(LegalMarkdown.blocks("### \(heading)\n\n\(text)"), [
            .heading(level: 3, text: heading),
            .paragraph(text),
        ])
    }
}
