// The signup steps in order, defined only here for the Apple app (owner, 30 Nov 2026), the same
// list as the web's `frontend/src/lib/signup-steps.ts`:
// - account: email with its code, the public username (uniqueness check and suggestions) and
//   the password; "Create account" upgrades the guest identity in place and keeps its data,
//   including the private name entered as a guest.
// - publicPhoto: the optional public picture (AI check), first (owner design, 23 Dec 2026).
// - privateProfile: the private name (prefilled from the guest phase, editable, required) and the
//   required face photo (face and AI checks); both optional with lockdown on (docs/specs/lockdown.md).
// - background: the optional private and public profile backgrounds (same checks, no face;
//   ProfileBackgrounds.swift).
// - interests: optional interests.
// Later, once payments exist (after the first 100 free-month accounts), a `subscription` step
// (€2 a month) slots into `order` (e.g. right after `account`); the numbering follows from it.
//
// Web counterpart: frontend/src/lib/signup-steps.ts
import Foundation

public enum SignupStep: String, CaseIterable, Sendable {
    case account
    case publicPhoto = "public"
    case privateProfile = "private"
    case background
    case interests
    case people
}

public enum SignupSteps {
    /// Whether a new account needs a photo of the face (Lockdown always waives it). `false` leaves
    /// the step in place with the photo optional; the private name stays required.
    public static let facePhotoRequired = true

    /// Whether the face step can be left: photo saved, waived by Lockdown, or not required.
    public static func canLeaveFaceStep(photoSaved: Bool, lockdown: Bool, required: Bool = facePhotoRequired) -> Bool {
        photoSaved || lockdown || !required
    }

    /// Whether the face step opens by itself for a signed-in account without a private photo.
    public static func asksAgainForFacePhoto(lockdown: Bool, required: Bool = facePhotoRequired) -> Bool {
        required && !lockdown
    }

    /// The one place that orders the steps.
    public static let order: [SignupStep] = [.account, .publicPhoto, .privateProfile, .background, .interests, .people]

    /// The step after `step`, or nil when signup is finished.
    public static func next(after step: SignupStep) -> SignupStep? {
        guard let index = order.firstIndex(of: step), order.indices.contains(index + 1) else { return nil }
        let next = order[index + 1]
        return next == .account ? nil : next
    }

    /// The photo step that opens right after "Create account" (nil if another kind of step does).
    public static var firstPhotoStep: ProfileImageKind? { photoKind(next(after: .account)) }

    /// The photo step a signup step stands for.
    public static func photoKind(_ step: SignupStep?) -> ProfileImageKind? {
        switch step {
        case .publicPhoto: .public
        case .privateProfile: .private
        default: nil
        }
    }

    /// "Step n of m" for the steps after the account step.
    public static func progress(_ step: SignupStep) -> (index: Int, total: Int) {
        let after = order.filter { $0 != .account }
        return ((after.firstIndex(of: step) ?? 0) + 1, after.count)
    }
}
