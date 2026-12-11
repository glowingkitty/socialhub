// "Verify your profile": a gentle recommendation on the own profile, with the same check mark
// as the Verified badge (Verify / Not now / ×). After a verified person's new private picture
// couldn't be confirmed as the same person (`replaced`), it asks to verify again and offers
// "Restore previous picture" when there is one (kept 30 days). Hiding it is remembered on this
// device; verification stays in the settings menu.
//
// Web counterparts: frontend/src/lib/components/VerifyProfileCard.tsx, VerifyProfileCard.css
import SwiftUI
import SocialHubKit

struct VerifyProfileCardView: View {
    @Environment(\.theme) private var theme
    var expired = false
    var replaced = false
    var canRestore = false
    var restoring = false
    var restore: () -> Void = {}
    let verify: () -> Void
    let hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VerifiedMarkView(size: 32)
                    .accessibilityHidden(true)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(VerifyCard.title(expired: expired, replaced: replaced))
                        .font(.lexend(16.8, .bold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(VerifyCard.text(expired: expired, replaced: replaced))
                        .font(.lexend(15.2)).foregroundStyle(theme.muted).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.trailing, 28)
            HStack(spacing: 8) {
                ProfileButton(title: replaced ? L10n.Verification.verifyAgain : L10n.Verification.verify, kind: .primary, identifier: "verify-card-verify", action: verify)
                if replaced && canRestore {
                    ProfileButton(title: restoring ? L10n.Verification.restoring : L10n.Verification.restorePrevious, kind: .outline,
                                  identifier: "verify-card-restore", action: restore)
                        .disabled(restoring)
                }
                if !replaced {
                    ProfileButton(title: L10n.Verification.notNow, kind: .outline, identifier: "verify-card-hide", action: hide)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.accentSoft))
        .overlay(alignment: .topTrailing) {
            Button(action: hide) {
                Text("×").font(.lexend(20)).foregroundStyle(theme.muted).frame(width: 32, height: 32)
            }
            .buttonStyle(.pressableFlat)
            .padding(8)
            .accessibilityLabel(L10n.Verification.a11yHideCard)
            .accessibilityIdentifier("verify-card-close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(VerifyCard.title(expired: expired, replaced: replaced))
        .accessibilityIdentifier("verify-card")
    }
}
