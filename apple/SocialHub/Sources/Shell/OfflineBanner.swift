// A small line while this device is offline (docs/specs/offline.md): in a chat "You're offline ·
// showing messages as of 02:31", in Posts, Events and Spaces "You're offline · this may be out of
// date". It goes when the network is back. Wording: kit OfflineNotice.
//
// Web counterpart: frontend/src/lib/components/OfflineBanner.tsx
import SwiftUI

struct OfflineBanner: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
            Text(text).font(.lexend(13, relativeTo: .footnote)).lineLimit(2)
        }
        .foregroundStyle(theme.ink.opacity(0.8))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(theme.surfaceStrong))
        .overlay(Capsule().strokeBorder(theme.line))
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("offline-banner")
        .transition(.opacity)
    }
}

extension View {
    /// The offline line above the content while `text` is set.
    func offlineBanner(_ text: String?) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            if let text { OfflineBanner(text: text) }
        }
    }
}
