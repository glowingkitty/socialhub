// Web counterpart: frontend/src/lib/components/GuestIntro.tsx and GuestIntro.css.
import SwiftUI

struct GuestIntro: View {
    @Environment(\.theme) private var theme
    @State private var expanded = false
    let onSignup: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("SocialHub")
                .font(.lexend(38, .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Meet friends in person &\nstay connected.\nNo ads, no bots, privacy first.")
                .font(.lexend(16, .semibold))
            Button(action: onSignup) {
                Text("Sign up")
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 48)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("guest-signup")
            Button(expanded ? "Show less" : "Or learn more") { expanded.toggle() }
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .buttonStyle(.pressable)
            if expanded {
                Text("Browse public profiles and posts as a guest. Create a free account to sync your contacts and chats across devices.")
                    .font(.lexend(16))
                    .frame(maxWidth: 464)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 16)
        .padding(.top, 66)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            GeometryReader { geometry in
                Ellipse()
                    .fill(theme.surfaceStrong)
                    .frame(width: max(geometry.size.width * 1.2, 768), height: 576)
                    .position(x: geometry.size.width / 2, y: -53)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }
}
