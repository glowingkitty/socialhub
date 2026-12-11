// The signup steps in order, defined only here for the Apple app (owner, 30 Nov 2026), the same
// list as the web's `frontend/src/lib/signup-steps.ts`:
// - account: email with its code, the public username (uniqueness check and suggestions) and
//   the password; "Create account" upgrades the guest identity in place and keeps its data,
//   including the private name entered as a guest.
// - privateProfile: the private name (prefilled from the guest phase, editable, required) and the
//   optional private photo (face and AI checks).
// - publicPhoto: the optional public photo (AI check).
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
    case privateProfile = "private"
    case publicPhoto = "public"
    case background
    case interests
    case people
}

public enum SignupSteps {
    /// The one place that orders the steps.
    public static let order: [SignupStep] = [.account, .privateProfile, .publicPhoto, .background, .interests, .people]

    /// The step after `step`, or nil when signup is finished.
    public static func next(after step: SignupStep) -> SignupStep? {
        guard let index = order.firstIndex(of: step), order.indices.contains(index + 1) else { return nil }
        let next = order[index + 1]
        return next == .account ? nil : next
    }

    /// "Step n of m" for the steps after the account step.
    public static func progress(_ step: SignupStep) -> (index: Int, total: Int) {
        let after = order.filter { $0 != .account }
        return ((after.firstIndex(of: step) ?? 0) + 1, after.count)
    }
}
