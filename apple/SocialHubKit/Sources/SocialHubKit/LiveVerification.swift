// Profile verification on the live core (accounts with a private photo). The app runs the
// liveness check and the face match on this device; the core signs and sends only the result
// (`verification_submit`: the photo's SHA-256, method and prompt count). Status for the own
// account (`verification_status`), withdrawal (`verification_remove`); people's badges arrive
// with `profile_image_status.verified` (LiveProfileImages.swift).
//
// Web counterparts: frontend/src/lib/backend/real.ts (verification), frontend/src/lib/verification/state.ts
import Foundation

public enum VerificationMethod {
    /// Must be one the core accepts (crates/socialhub-client-core/src/verification.rs `METHODS`).
    /// v2: the packed SFace model and YuNet for picture-to-picture comparison.
    public static let apple = "apple-vision-sface-v2"
}

extension LiveSession {
    /// `account_required` for guests, `no_private_photo` without one, else nil (web `blocker`).
    public var verificationBlocker: String? {
        guard phase == .signedIn else { return "account_required" }
        return ownProfileImages[.private] == nil ? "no_private_photo" : nil
    }

    public func refreshVerification() async {
        guard phase == .signedIn else { verification = nil; onChange?(); return }
        guard let json = try? await call("verification_status") else { return }
        verification = VerificationStatus(json: json)
        onChange?()
    }

    /// The private photo (large variant, decrypted here). The app hashes it (CryptoKit SHA-256):
    /// the hash the server checked, which the core requires in `verification_submit`.
    public func verificationPhoto() async throws -> Data {
        guard verificationBlocker == nil else { throw CoreError(verificationBlocker ?? "no_private_photo") }
        return try await client.profileImage(person: "me", kind: "private", size: "large")
    }

    public func submitVerification(imageSha256: String, challenges: Int) async throws -> VerificationStatus {
        let json = try await call("verification_submit", ["image_sha256": .string(imageSha256),
                                                          "method": .string(VerificationMethod.apple),
                                                          "challenges": .number(Double(challenges))])
        let status = VerificationStatus(json: json)
        verification = status
        onChange?()
        return status
    }

    /// Bring back the previous private picture (kept 30 days) and its badge if it had one.
    public func restorePreviousPicture() async throws -> VerificationStatus {
        try await call("profile_image_restore_previous")
        await refreshOwnProfileImages()
        await refreshVerification()
        return verification ?? VerificationStatus(state: .none)
    }

    public func removeVerification() async throws {
        try await call("verification_remove")
        verification = VerificationStatus(state: .none)
        onChange?()
    }
}
