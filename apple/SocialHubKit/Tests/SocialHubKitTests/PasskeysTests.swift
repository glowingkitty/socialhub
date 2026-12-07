// Native passkeys against the fake core bridge (web real.ts passkeyLogin, enrollPasskey and the
// passkey deletion confirmation): options JSON → OS requests, OS results → credential JSON, PRF
// only to the core.
import XCTest
@testable import SocialHubKit

final class FakeAuthorizer: PasskeyAuthorizer, @unchecked Sendable {
    let lock = NSLock()
    private(set) var requests: [PasskeyRequest] = []
    private(set) var creations: [PasskeyCreation] = []
    var prf: Data? = Data("prf-out".utf8)
    var cancel = false

    func assert(_ request: PasskeyRequest) async throws -> PasskeyAssertion {
        if cancel { throw CoreError("passkey_cancelled") }
        lock.withLock { requests.append(request) }
        return PasskeyAssertion(credentialId: Data([10]), clientDataJSON: Data("{}".utf8), authenticatorData: Data([1, 2]),
                                signature: Data([3, 4]), userHandle: Data("me1".utf8),
                                prf: request.prfSalt == nil ? nil : prf)
    }

    func register(_ creation: PasskeyCreation) async throws -> PasskeyRegistration {
        lock.withLock { creations.append(creation) }
        return PasskeyRegistration(credentialId: Data([10]), clientDataJSON: Data("{}".utf8), attestationObject: Data([5]))
    }
}

@MainActor
final class PasskeysTests: XCTestCase {
    func session(_ bridge: FakeBridge) -> LiveSession {
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "passkeys-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        return LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(),
                                              masterStore: MemoryMasterKeyStore()),
                           profileStore: store, autoPoll: false, sleep: { _ in })
    }

    func testRequestAndCreationOptionsDecodeFromTheServerJSON() throws {
        let request = try WebAuthnJSON.request(["challenge": "AAEC", "rpId": "example.org", "userVerification": "required",
                                                "allowCredentials": [["id": "Cg", "type": "public-key"]],
                                                "extensions": ["prf": ["eval": ["first": "c2FsdA"]]]])
        XCTAssertEqual(request.challenge, Data([0, 1, 2]))
        XCTAssertEqual(request.rpId, "example.org")
        XCTAssertEqual(request.allowCredentialIds, [Data([10])])
        XCTAssertTrue(request.userVerificationRequired)
        XCTAssertEqual(request.prfSalt, Data("salt".utf8))
        let creation = try WebAuthnJSON.creation(["rp": ["id": "example.org"], "user": ["id": "bWUx", "name": "ari"],
                                                  "challenge": "BgcI", "extensions": ["prf": [:]]])
        XCTAssertEqual(creation.userId, Data("me1".utf8))
        XCTAssertEqual(creation.userName, "ari")
        XCTAssertTrue(creation.wantsPRF)
        XCTAssertThrowsError(try WebAuthnJSON.request(["rpId": "example.org"]))
        XCTAssertEqual(WebAuthnJSON.base64URL(Data([251, 255])), "-_8")
        XCTAssertEqual(WebAuthnJSON.data(base64URL: "-_8"), Data([251, 255]))
    }

    func testCredentialJSONNeverCarriesThePRFOutput() throws {
        let assertion = PasskeyAssertion(credentialId: Data([10]), clientDataJSON: Data([1]), authenticatorData: Data([2]),
                                         signature: Data([3]), userHandle: nil, prf: Data("secret".utf8))
        let json = WebAuthnJSON.credential(assertion)
        XCTAssertEqual(json["id"], "Cg")
        XCTAssertEqual(json["rawId"], "Cg")
        XCTAssertEqual(json["type"], "public-key")
        XCTAssertTrue(json["response"]["userHandle"].isNull)
        XCTAssertNil(json["clientExtensionResults"].object)
        let encoded = String(decoding: try JSONEncoder().encode(json), as: UTF8.self)
        XCTAssertFalse(encoded.contains(Data("secret".utf8).base64EncodedString()))
        XCTAssertEqual(try WebAuthnJSON.prf(assertion), Data("secret".utf8).base64EncodedString())
        var none = assertion; none.prf = nil
        XCTAssertThrowsError(try WebAuthnJSON.prf(none))
    }

    func testPasskeyLoginIsDiscoverableWithTwoAssertions() async throws {
        let bridge = FakeBridge(), authorizer = FakeAuthorizer()
        let live = session(bridge)
        try await live.passkeyLogin(authorizer)
        XCTAssertEqual(live.phase, .signedIn)
        // The first finds the account (no email, no PRF), the second unlocks it with PRF.
        XCTAssertEqual(authorizer.requests.count, 2)
        XCTAssertNil(authorizer.requests.first?.prfSalt)
        XCTAssertEqual(authorizer.requests.first?.allowCredentialIds, [])
        XCTAssertNotNil(authorizer.requests.last?.prfSalt)
        XCTAssertEqual(bridge.args(of: "passkey_login_options"), [:])
        let discover = try XCTUnwrap(bridge.args(of: "passkey_login_discover"))
        XCTAssertEqual(discover["challenge_id"], "c1")
        XCTAssertEqual(discover["credential"]["id"], "Cg")
        let finish = try XCTUnwrap(bridge.args(of: "passkey_login_finish"))
        XCTAssertEqual(finish["challenge_id"], "c2")
        XCTAssertEqual(finish["prf"].string, Data("prf-out".utf8).base64EncodedString())
        XCTAssertEqual(finish["credential"]["id"], "Cg")
    }

    func testPRFUsesTheSaltForEachAllowedCredential() throws {
        let request = try WebAuthnJSON.request([
            "challenge": "AAEC", "rpId": "example.org",
            "allowCredentials": [["id": "Cg"], ["id": "Cw"]],
            "extensions": ["prf": ["evalByCredential": ["Cg": ["first": "YQ"], "Cw": ["first": "Yg"]]]],
        ])
        XCTAssertEqual(request.prfSaltsByCredential, [Data([10]): Data("a".utf8), Data([11]): Data("b".utf8)])
    }

    func testEnrollCreatesThenWrapsTheKeyWithAnAssertion() async throws {
        let bridge = FakeBridge(), authorizer = FakeAuthorizer()
        let live = session(bridge)
        live.adopt(CoreStatus(try await bridge.call("signup", ["username": "ari"], bytes: nil)))
        try await live.enrollPasskey(authorizer)
        XCTAssertEqual(authorizer.creations.first?.excludeCredentialIds, [Data([11])])
        XCTAssertEqual(bridge.args(of: "passkey_register_finish")?["credential"]["response"]["attestationObject"], "BQ")
        let enroll = try XCTUnwrap(bridge.args(of: "passkey_enroll"))
        XCTAssertEqual(enroll["challenge_id"], "r2")
        XCTAssertEqual(enroll["credential_id"], "k1")
        XCTAssertNotNil(enroll["prf"].string)
    }

    func testDeletionConfirmsWithThePasskeyChallenge() async throws {
        let bridge = FakeBridge(), authorizer = FakeAuthorizer()
        bridge.passkeyDelete = true
        let live = session(bridge)
        live.adopt(CoreStatus(try await bridge.call("signup", ["username": "ari"], bytes: nil)))
        _ = try await live.call("status")
        let options = try await live.deleteOptions()
        XCTAssertEqual(options.methods, [.passkey, .authenticator])
        XCTAssertEqual(options.passkeyChallenge?.id, "d1")
        try await live.deleteAccount(passkey: options, authorizer: authorizer)
        let args = try XCTUnwrap(bridge.args(of: "delete_account"))
        XCTAssertEqual(args["method"], "passkey")
        XCTAssertEqual(args["passkey"]["challenge_id"], "d1")
        XCTAssertEqual(args["passkey"]["credential"]["id"], "Cg")

        let cancelled = FakeAuthorizer(); cancelled.cancel = true
        do {
            try await live.deleteAccount(passkey: options, authorizer: cancelled)
            XCTFail("a cancelled sheet deletes nothing")
        } catch { XCTAssertTrue(String(describing: error).contains("passkey_cancelled")) }
    }

    /// Owner bug (3 Dec 2026): the app showed "403 passkey verification failed" for a passkey
    /// whose setup never finished. The server now names the case; the app explains what to do.
    nonisolated func testPasskeyLoginFailuresAreExplained() {
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("409: passkey_setup_incomplete")),
                       "This passkey was never fully set up, so it can’t unlock your account. Log in with an email code, then add the passkey again in Settings → Account; it replaces this one.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("404: passkey_unknown")),
                       "This passkey isn’t linked to an account any more. Log in with an email code, then add a new passkey in Settings → Account.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("403: passkey_verification_failed")),
                       "The passkey couldn’t be verified. Try again, or log in with an email code.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("passkey_window_unavailable")),
                       "SocialHub couldn’t show the passkey prompt in this window. Tap this window and try again.")
    }
}
