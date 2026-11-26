// Web counterpart: frontend/src/lib/components/GuestIntro.tsx and GuestIntro.css.
import SwiftUI

struct GuestIntro: View {
    @Environment(\.theme) private var theme
    @State private var expanded = false
    var hasGuestData = false
    let onSignup: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("SocialHub")
                .font(.lexend(38, .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Meet friends in person &\nstay connected.\nNo ads, no bots, privacy first.")
                .font(.lexend(16, .semibold))
            Button(action: onSignup) {
                Text(hasGuestData ? "Sign up to sync" : "Sign up")
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 48)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("guest-signup")
            if hasGuestData {
                Text("Your data is saved on this device. Deleting the app removes your guest contacts and access to your chats. Sign up to sync across devices.")
                    .font(.lexend(16))
                    .frame(maxWidth: 464)
            }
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
        .padding(.top, 96)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            GeometryReader { geometry in
                Ellipse()
                    .fill(theme.surfaceStrong)
                    .frame(width: max(geometry.size.width * 1.2, 768), height: 576)
                    .position(x: geometry.size.width / 2, y: -4)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }
}


/// Visual preview of the web's account dialog while the native account runtime is pending.
struct GuestSignupPreview: View {
    @Environment(\.theme) private var theme
    @State private var tab = "Sign up"
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(tab).font(.lexend(22, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .background(theme.surfaceSoft, in: Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close")
            }
            Picker("Account options", selection: $tab) {
                ForEach(["Sign up", "Log in", "Link device"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            Text("Account setup is available in the web preview.")
                .font(.lexend(14))
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("guest-signup-web-only")
        }
        .padding(24)
        .frame(maxWidth: 432)
        .foregroundStyle(theme.ink)
        .background(theme.surface)
    }
}


struct GuestPreviewLabel: View {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-SHGuestPreview")
    @Environment(\.theme) private var theme
    var overlay = false

    var body: some View {
        Text("Dummy")
            .font(.lexendFixed(12, .semibold))
            .foregroundStyle(overlay ? Color.white : theme.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(overlay ? Color.black.opacity(0.52) : theme.surfaceStrong, in: Capsule())
    }
}
