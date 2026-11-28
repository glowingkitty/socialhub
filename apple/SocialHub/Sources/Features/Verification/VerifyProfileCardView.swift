// "Verify your profile": a gentle recommendation on the own profile (Verify / Not now / ×).
// Hiding it is remembered on this device; verification stays in the settings menu.
//
// Web counterparts: frontend/src/lib/components/VerifyProfileCard.tsx, VerifyProfileCard.css
import SwiftUI
import SocialHubKit

struct VerifyProfileCardView: View {
    @Environment(\.theme) private var theme
    var expired = false
    let verify: () -> Void
    let hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(expired ? "Renew your verification" : "Verify your profile")
                    .font(.lexend(16.8, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(expired
                     ? "Your badge ended after 12 months. A short face check shows people you’ve met that your private photo is still you."
                     : "A short face check shows people you’ve met that your private photo is really you. It runs on this device; no video or face data is saved.")
                    .font(.lexend(15.2)).foregroundStyle(theme.muted).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, 28)
            HStack(spacing: 8) {
                ProfileButton(title: "Verify", kind: .primary, identifier: "verify-card-verify", action: verify)
                ProfileButton(title: "Not now", kind: .outline, identifier: "verify-card-hide", action: hide)
            }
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
            .accessibilityLabel("Hide verification suggestion")
            .accessibilityIdentifier("verify-card-close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Verify your profile")
        .accessibilityIdentifier("verify-card")
    }
}
