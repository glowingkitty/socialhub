// Passkeys on the native app: the same ops and WebAuthn JSON as the web worker. The OS runs the
// ceremony (AuthenticationServices, app side: `PasskeyAuthorizer`); this file turns the server's
// options JSON into plain requests and the OS results back into the credential JSON the server
// reads. The PRF output stays on this device: it goes only to the core (`prf`), never into the
// credential JSON (web `credentialJson` leaves `clientExtensionResults` out for the same reason).
//
// Web counterpart: frontend/src/lib/backend/real.ts (passkeyLogin (discoverable, two assertions), enrollPasskey, credentialJson,
// prfOf, privacy delete with method "passkey").
import Foundation

/// A `navigator.credentials.get` request (PublicKeyCredentialRequestOptionsJSON).
public struct PasskeyRequest: Equatable, Sendable {
    public var challenge: Data
    public var rpId: String
    public var allowCredentialIds: [Data]
    public var userVerificationRequired: Bool
    /// The PRF `eval.first` salt, when the server asks for the PRF output.
    public var prfSalt: Data?
    public var prfSaltsByCredential: [Data: Data] = [:]
}

/// A `navigator.credentials.create` request (PublicKeyCredentialCreationOptionsJSON).
public struct PasskeyCreation: Equatable, Sendable {
    public var challenge: Data
    public var rpId: String
    public var userId: Data
    public var userName: String
    public var excludeCredentialIds: [Data]
    public var wantsPRF: Bool
}

public struct PasskeyAssertion: Equatable, Sendable {
    public var credentialId: Data
    public var clientDataJSON: Data
    public var authenticatorData: Data
    public var signature: Data
    public var userHandle: Data?
    /// PRF result for `prfSalt` (only when the request had one and the authenticator supports PRF).
    public var prf: Data?
    public init(credentialId: Data, clientDataJSON: Data, authenticatorData: Data, signature: Data,
                userHandle: Data?, prf: Data?) {
        self.credentialId = credentialId; self.clientDataJSON = clientDataJSON
        self.authenticatorData = authenticatorData; self.signature = signature
        self.userHandle = userHandle; self.prf = prf
    }
}

public struct PasskeyRegistration: Equatable, Sendable {
    public var credentialId: Data
    public var clientDataJSON: Data
    public var attestationObject: Data
    public init(credentialId: Data, clientDataJSON: Data, attestationObject: Data) {
        self.credentialId = credentialId; self.clientDataJSON = clientDataJSON; self.attestationObject = attestationObject
    }
}

/// Runs the OS passkey sheet. Throws `CoreError("passkey_cancelled")` when the person cancels.
public protocol PasskeyAuthorizer: Sendable {
    func assert(_ request: PasskeyRequest) async throws -> PasskeyAssertion
    func register(_ creation: PasskeyCreation) async throws -> PasskeyRegistration
}

public enum WebAuthnJSON {
    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func data(base64URL text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value += "=" }
        return Data(base64Encoded: value)
    }

    public static func request(_ options: JSONValue) throws -> PasskeyRequest {
        guard let challenge = options["challenge"].string.flatMap(data(base64URL:)), let rpId = options["rpId"].string else {
            throw CoreError("passkey_options_invalid")
        }
        let allowed = (options["allowCredentials"].array ?? []).compactMap { $0["id"].string.flatMap(data(base64URL:)) }
        let prf = options["extensions"]["prf"]
        let salt = prf["eval"]["first"].string.flatMap(data(base64URL:))
        var salts: [Data: Data] = [:]
        for (encodedID, input) in prf["evalByCredential"].object ?? [:] {
            guard let id = data(base64URL: encodedID), allowed.contains(id),
                  let value = input["first"].string.flatMap(data(base64URL:)) else {
                throw CoreError("passkey_options_invalid")
            }
            salts[id] = value
        }
        return PasskeyRequest(challenge: challenge, rpId: rpId, allowCredentialIds: allowed,
                              userVerificationRequired: options["userVerification"].string == "required",
                              prfSalt: salt, prfSaltsByCredential: salts)
    }

    public static func creation(_ options: JSONValue) throws -> PasskeyCreation {
        guard let challenge = options["challenge"].string.flatMap(data(base64URL:)), let rpId = options["rp"]["id"].string,
              let userId = options["user"]["id"].string.flatMap(data(base64URL:)) else {
            throw CoreError("passkey_options_invalid")
        }
        let excluded = (options["excludeCredentials"].array ?? []).compactMap { $0["id"].string.flatMap(data(base64URL:)) }
        return PasskeyCreation(challenge: challenge, rpId: rpId, userId: userId, userName: options["user"]["name"].string ?? "",
                               excludeCredentialIds: excluded, wantsPRF: options["extensions"]["prf"].object != nil)
    }

    /// The assertion as `PublicKeyCredential.toJSON()` without client extension results.
    public static func credential(_ assertion: PasskeyAssertion) -> JSONValue {
        let id = base64URL(assertion.credentialId)
        var response: [String: JSONValue] = [
            "clientDataJSON": .string(base64URL(assertion.clientDataJSON)),
            "authenticatorData": .string(base64URL(assertion.authenticatorData)),
            "signature": .string(base64URL(assertion.signature)),
        ]
        if let handle = assertion.userHandle { response["userHandle"] = .string(base64URL(handle)) }
        return ["id": .string(id), "rawId": .string(id), "type": "public-key", "response": .object(response),
                "authenticatorAttachment": "platform"]
    }

    public static func credential(_ registration: PasskeyRegistration) -> JSONValue {
        let id = base64URL(registration.credentialId)
        return ["id": .string(id), "rawId": .string(id), "type": "public-key", "authenticatorAttachment": "platform",
                "response": ["clientDataJSON": .string(base64URL(registration.clientDataJSON)),
                             "attestationObject": .string(base64URL(registration.attestationObject)),
                             "transports": ["internal", "hybrid"]]]
    }

    /// The PRF output for the core, standard base64 (web `prfOf`).
    public static func prf(_ assertion: PasskeyAssertion) throws -> String {
        guard let prf = assertion.prf, !prf.isEmpty else { throw CoreError("passkey_prf_unavailable") }
        return prf.base64EncodedString()
    }
}

extension LiveSession {
    /// Discoverable passkey login (docs/specs/login.md): no email, so nothing says whether an
    /// address has an account. The first assertion finds the account, the second gets the PRF
    /// output that unlocks it (web `passkeyLogin`).
    public func passkeyLogin(_ authorizer: PasskeyAuthorizer) async throws {
        await start()
        let start = try await call("passkey_login_options", [:])
        let found = try await authorizer.assert(try WebAuthnJSON.request(start["options"]))
        let next = try await call("passkey_login_discover", ["challenge_id": start["challenge_id"],
                                                             "credential": WebAuthnJSON.credential(found)])
        let assertion = try await authorizer.assert(try WebAuthnJSON.request(next["options"]))
        await didLogIn(CoreStatus(try await call("passkey_login_finish", [
            "challenge_id": next["challenge_id"], "credential": WebAuthnJSON.credential(assertion),
            "prf": .string(try WebAuthnJSON.prf(assertion)),
        ])))
    }

    /// Adds a passkey to the signed-in account (web `enrollPasskey`): create, then one assertion
    /// with PRF so the account key is also wrapped for this passkey.
    public func enrollPasskey(_ authorizer: PasskeyAuthorizer) async throws {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let start = try await call("passkey_register_options")
        let created = try await authorizer.register(try WebAuthnJSON.creation(start["options"]))
        let registered = try await call("passkey_register_finish", ["challenge_id": start["challenge_id"],
                                                                    "credential": WebAuthnJSON.credential(created)])
        let next = registered["next"]
        let assertion = try await authorizer.assert(try WebAuthnJSON.request(next["options"]))
        try await call("passkey_enroll", [
            "challenge_id": next["challenge_id"], "credential_id": registered["credential_id"],
            "credential": WebAuthnJSON.credential(assertion), "prf": .string(try WebAuthnJSON.prf(assertion)),
        ])
    }

    /// Confirms an account deletion with a passkey (web privacy `method: "passkey"`), using the
    /// challenge `delete_options` returned.
    public func deleteAccount(passkey options: DeleteOptions, authorizer: PasskeyAuthorizer) async throws {
        guard let challenge = options.passkeyChallenge else { throw CoreError("passkey_unavailable") }
        let assertion = try await authorizer.assert(try WebAuthnJSON.request(challenge.options))
        try await deleteAccount(.passkey(challengeId: challenge.id, credential: WebAuthnJSON.credential(assertion)))
    }
}
