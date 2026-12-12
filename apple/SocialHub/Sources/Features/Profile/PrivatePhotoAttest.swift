// The web implementation marks the local check unverified. Shared server verification is in
// crates/socialhub-server/src/photo_app_attest.rs.
import CryptoKit
import DeviceCheck
import Foundation
import SocialHubKit

@MainActor
enum PrivatePhotoAttest {
    /// Proof for a private picture: its three sizes, smallest first.
    static func evidence(for photo: PreparedProfilePicture, live: LiveSession) async throws -> JSONValue? {
        try await evidence(purpose: "socialhub-private-photo-v1", variants: [photo.small, photo.medium, photo.large], live: live)
    }

    /// Proof for a private background: card, then header. A separate purpose, so proof for one
    /// can never register the other (`Purpose` in photo_app_attest.rs).
    static func evidence(for background: PreparedBackground, live: LiveSession) async throws -> JSONValue? {
        try await evidence(purpose: "socialhub-private-background-v1", variants: [background.card, background.header], live: live)
    }

    /// Proof for a group photo: thumb, then large (purpose `socialhub-group-photo-v1`).
    static func evidence(for group: PreparedProfilePhoto, live: LiveSession) async throws -> JSONValue? {
        try await evidence(purpose: "socialhub-group-photo-v1", variants: [group.thumb, group.large], live: live)
    }

    private static func evidence(purpose: String, variants: [Data], live: LiveSession) async throws -> JSONValue? {
        guard #available(macOS 27, *), DCAppAttestService.shared.isSupported else { return nil }
        guard let account = live.status?.accountId else { throw CoreError("403: account_required") }
        let defaultsKey = "profilePhotoAttestKey.\(account)"
        do {
            return try await generate(purpose: purpose, variants: variants, live: live, defaultsKey: defaultsKey)
        } catch let error as DCError where error.code == .invalidKey {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            return try await generate(purpose: purpose, variants: variants, live: live, defaultsKey: defaultsKey)
        }
    }

    @available(macOS 27, *)
    private static func generate(purpose: String, variants: [Data], live: LiveSession,
                                 defaultsKey: String) async throws -> JSONValue {
        let service = DCAppAttestService.shared
        let keyID: String
        if let saved = UserDefaults.standard.string(forKey: defaultsKey) {
            keyID = saved
        } else {
            keyID = try await service.generateKey()
            UserDefaults.standard.set(keyID, forKey: defaultsKey)
        }
        let response = try await live.privatePhotoAttestChallenge(keyID: keyID)
        guard let id = response["id"].string, let nonce = response["challenge"].string else {
            throw CoreError("503: image_check_unavailable")
        }
        var result: [String: JSONValue] = ["challenge_id": .string(id), "key_id": .string(keyID)]
        if response["register"].bool == true {
            let registration = SHA256.hash(data: Data("socialhub-app-attest-enrol-v1\n\(nonce)".utf8))
            let attestation = try await service.attestKey(keyID, clientDataHash: Data(registration))
            result["attestation"] = .string(attestation.base64EncodedString())
        }
        let digests = variants.map { bytes in
            SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }
        // The server rebuilds exactly this (`client_data` in photo_app_attest.rs).
        let message = ([purpose, nonce] + digests).joined(separator: "\n")
        let hash = SHA256.hash(data: Data(message.utf8))
        let assertion = try await service.generateAssertion(keyID, clientDataHash: Data(hash))
        result["assertion"] = .string(assertion.base64EncodedString())
        return .object(result)
    }
}
