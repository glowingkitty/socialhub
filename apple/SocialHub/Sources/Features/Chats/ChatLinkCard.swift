// Web counterpart: frontend/src/lib/components/ChatLinkCard.tsx and ChatLinkCard.css.
import SwiftUI
import SocialHubKit

struct ChatLinkCard: View {
    @Environment(\.theme) private var theme
    let url: URL
    let preview: ChatLinkPreview?
    var draft = false

    var body: some View {
        if draft {
            label
        } else {
            Link(destination: url) { label }
                .buttonStyle(.pressable)
                .accessibilityLabel([preview?.title, url.host].compactMap { $0 }.joined(separator: " "))
                .accessibilityIdentifier("chat-link-card")
        }
    }

    private var label: some View {
        HStack(spacing: 9.6) {
            if let data = preview?.thumbnailData, let image = PlatformImage.image(data) {
                image.resizable().scaledToFill().frame(width: 41.6, height: 41.6)
                    .clipShape(RoundedRectangle(cornerRadius: 5.6))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let title = preview?.title {
                    Text(title).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                }
                Text(url.host ?? "").font(.lexend(12.5)).foregroundStyle(theme.muted).lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right.square")
                .foregroundStyle(theme.muted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 9.6).padding(.vertical, 5.6)
        .frame(minHeight: 44)
        .background {
            RoundedRectangle(cornerRadius: 9.6).fill(theme.surfaceSoft)
                .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                .clipShape(RoundedRectangle(cornerRadius: 9.6))
                .overlay(RoundedRectangle(cornerRadius: 9.6).strokeBorder(theme.line))
        }
        .contentShape(Rectangle())
    }
}
