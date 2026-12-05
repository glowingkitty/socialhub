// Profile verification, the model side: the own status (live account: the core; demo: this
// device), the recommendation card and its hidden flag, and the badge shown next to names.
//
// Web counterparts: frontend/src/lib/verification/state.ts, frontend/src/lib/backend/real.ts
// (verification), frontend/src/lib/backend/fixtures.ts (demo verification)
import Foundation
import SocialHubKit

extension AppModel {
    /// The demo (fixtures, or a live device without the core): liveness only, stored here.
    var verificationIsDemo: Bool { guest.live == nil }

    /// `account_required` (guests), `no_private_photo`, or nil when a check can start.
    var verificationBlocker: String? {
        guard let live = guest.live else { return nil }
        return live.verificationBlocker
    }

    var verificationStatus: VerificationStatus? {
        verificationIsDemo ? demoVerification : guest.live?.verification
    }

    /// The badge next to the own name while the verification counts.
    var ownVerifiedBadge: VerifiedBadge? {
        guard let status = verificationStatus, status.state == .verified,
              let at = status.verifiedAt, let expires = status.expiresAt else { return nil }
        let badge = VerifiedBadge(at: at, expires: expires)
        return badge.shown() ? badge : nil
    }

    /// The badge for a profile: yours, or a connection's (only with their private photo; the core
    /// sends it to connections only). Never on public views.
    func verifiedBadge(for person: Person, publicView: Bool = false) -> VerifiedBadge? {
        if publicView { return nil }
        if person.id == "me" { return ownVerifiedBadge }
        guard let badge = person.verified, badge.shown() else { return nil }
        return badge
    }

    /// Web `showVerifyCard`.
    var showsVerifyCard: Bool {
        VerifyCard.shown(available: true, accountRequired: verificationBlocker == "account_required",
                         hidden: verifyCardHidden, status: verificationStatus)
    }

    /// The settings entry: everyone except guests without an account (live).
    var showsVerificationMenu: Bool { verificationBlocker != "account_required" }

    /// UI tests: `-SHUITest -SHVerifyCardReplaced` shows the card after a replaced picture in the
    /// fixture demo (web preview `VerifyProfileCard?variant=replaced`).
    private static var replacedPreview: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-SHUITest") && args.contains("-SHVerifyCardReplaced")
    }

    /// Web `replacedPicture`.
    var verifyCardReplaced: Bool {
        Self.replacedPreview || VerifyCard.replaced(status: verificationStatus, justReplaced: verificationPictureReplaced)
    }

    /// "Restore previous picture" is offered only when there is one (kept 30 days on the server).
    var verifyCardCanRestore: Bool {
        Self.replacedPreview || (verificationStatus?.previous != nil && guest.live != nil)
    }

    /// Web `pictureReplaced`: the badge was removed (or there was none): the card comes back.
    func pictureReplaced(_ outcome: PictureVerification) {
        if outcome == .removed { verificationPictureReplaced = true }
        if VerifyCard.unhides(after: outcome) {
            verifyCardHidden = false
            UserDefaults.standard.set(false, forKey: VerifyCard.hiddenKey)
        }
    }

    /// Web `restorePreviousPicture`: the previous picture and, if it had one, its badge.
    func restorePreviousPicture() async {
        guard let live = guest.live, !restoringPreviousPicture else { return }
        restoringPreviousPicture = true
        defer { restoringPreviousPicture = false }
        do {
            let status = try await live.restorePreviousPicture()
            verificationPictureReplaced = false
            notify(status.state == .verified ? "Your previous picture and its check mark are back." : "Your previous picture is back.")
        } catch {
            notify("Couldn’t restore your previous picture. Try again.")
        }
    }

    func hideVerifyCard() {
        verifyCardHidden = true
        UserDefaults.standard.set(true, forKey: VerifyCard.hiddenKey)
        notify("You can verify your profile any time from the settings menu.")
    }

    func openVerification() { verificationOpen = true }

    func refreshVerification() async {
        if let live = guest.live {
            await live.refreshVerification()
        } else {
            demoVerification = DemoVerificationStore().status()
        }
    }

    /// After a passed check (and, live, a match): the signed result, or the demo's local record.
    func saveVerification(imageSha256: String?, challenges: Int) async throws -> VerificationStatus {
        if let live = guest.live {
            guard let imageSha256 else { throw CoreError("no_private_photo") }
            return try await live.submitVerification(imageSha256: imageSha256, challenges: challenges)
        }
        let status = DemoVerificationStore().save()
        demoVerification = status
        return status
    }

    func removeVerification() async {
        do {
            if let live = guest.live {
                try await live.removeVerification()
            } else {
                DemoVerificationStore().remove()
                demoVerification = VerificationStatus(state: .none)
            }
            notify("Verification removed.")
        } catch {
            notify(CoreErrors.message(error))
        }
    }
}
