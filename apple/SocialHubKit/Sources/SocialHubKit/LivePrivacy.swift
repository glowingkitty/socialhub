// GDPR export and deletion through the shared core (docs/specs/privacy.md): the same ops as the
// web worker (`export_server`, `delete_options`, `delete_email_code`, `delete_account`).
//
// Web counterpart: frontend/src/lib/backend/real.ts (privacy)
import Foundation

/// How an identity confirms its deletion.
public struct DeleteOptions: Equatable, Sendable {
    public enum Method: String, Sendable { case confirm, passkey, authenticator, email }
    public var account: Bool
    public var methods: [Method]
    public var email: String?
    /// The passkey challenge for a "passkey" confirmation (`{challenge_id, options}`).
    public var passkeyChallenge: PasskeyChallenge?
    public struct PasskeyChallenge: Equatable, Sendable {
        public var id: String
        public var options: JSONValue
    }
    public init(_ json: JSONValue) {
        account = json["kind"].string == "account"
        methods = (json["methods"].array ?? []).compactMap { $0.string.flatMap(Method.init(rawValue:)) }
        email = json["email"].text
        if let id = json["passkey"]["challenge_id"].text, json["passkey"]["options"].object != nil {
            passkeyChallenge = PasskeyChallenge(id: id, options: json["passkey"]["options"])
        }
    }
    public static let guestOnly = DeleteOptions(["kind": "guest", "methods": ["confirm"]])
}

public enum DeleteReauth: Sendable, Equatable {
    case authenticator(code: String)
    case email(verificationId: String, code: String)
    case passkey(challengeId: String, credential: JSONValue)
    var json: JSONValue {
        switch self {
        case .passkey(let id, let credential): ["method": "passkey", "passkey": ["challenge_id": .string(id), "credential": credential]]
        case .authenticator(let code): ["method": "authenticator", "code": .string(code)]
        case .email(let id, let code): ["method": "email", "verification_id": .string(id), "code": .string(code)]
        }
    }
}

extension LiveSession {
    /// A server identity exists on this device (an account, or a guest that went online).
    /// The last known answer, for texts; ask `checkServerIdentity` before acting on it.
    public var hasServerIdentity: Bool { status?.hasServerIdentity == true }

    /// Asks the core: a guest gets a server identity in the background, and an export or a deletion
    /// that trusted the older answer would leave out what the server holds.
    public func checkServerIdentity() async -> Bool {
        guard status?.signedIn == true else { return false }
        return (try? await refreshStatus())?.hasServerIdentity ?? hasServerIdentity
    }

    /// What the server holds, decrypted here (`{server, decrypted, deleted_peers}`).
    public func exportServer() async throws -> JSONValue { try await call("export_server") }

    /// Decrypted bytes of one media item of an own post (for the export).
    public func exportPostMedia(post: String, index: Int) async throws -> Data {
        try await client.postMedia(post: post, index: index, part: "full")
    }

    public func deleteOptions() async throws -> DeleteOptions {
        guard await checkServerIdentity() else { return .guestOnly }
        return DeleteOptions(try await call("delete_options"))
    }

    /// Emails a deletion code; returns the verification id.
    public func sendDeleteCode() async throws -> String {
        try await call("delete_email_code")["verification_id"].string ?? ""
    }

    /// Deletes the identity on the server (accounts re-authenticate) and forgets it here. The app
    /// then wipes the device's files, settings and keychain item.
    public func deleteAccount(_ reauth: DeleteReauth?) async throws {
        if await checkServerIdentity() {
            try await call("delete_account", reauth?.json ?? [:])
        } else if status?.signedIn == true {
            // A guest that never went online: drop its journal and keychain key (sign_out does).
            try? await call("sign_out")
        }
        forgetIdentity()
    }
}
