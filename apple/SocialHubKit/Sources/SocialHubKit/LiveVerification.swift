// Support restoring older private profile photo records.
import Foundation

extension LiveSession {
    public func refreshVerification() async {
        guard phase == .signedIn else { verification = nil; onChange?(); return }
        guard let json = try? await call("verification_status") else { return }
        verification = VerificationStatus(json: json)
        onChange?()
    }

    /// Bring back the previous private picture (kept 30 days) and its badge if it had one.
    public func restorePreviousPicture() async throws -> VerificationStatus {
        try await call("profile_image_restore_previous")
        await refreshOwnProfileImages()
        await refreshVerification()
        return verification ?? VerificationStatus(state: .none)
    }
}
