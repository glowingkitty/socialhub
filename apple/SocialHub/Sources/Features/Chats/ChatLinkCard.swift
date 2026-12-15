// Web counterpart: frontend/src/lib/components/ChatLinkCard.tsx and ChatLinkCard.css.
import SwiftUI
import SocialHubKit

struct ChatLinkCard: View {
    @Environment(\.theme) private var theme
    let url: URL
    let preview: ChatLinkPreview?
    var draft = false
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if draft {
                label
            } else {
                Link(destination: url) { label }
                    .buttonStyle(.pressable)
                    .accessibilityLabel([preview?.title, preview?.description, url.host].compactMap { $0 }.joined(separator: " "))
                    .accessibilityIdentifier("chat-link-card")
            }
        }
        .task(id: preview?.thumbnail) {
            thumbnail = nil
            guard let preview, let encoded = preview.thumbnail, encoded.utf8.count <= 10_924 else { return }
            let image = await ChatThumbnails.shared.image(key: "link/\(encoded)", pixels: 192) { preview.thumbnailData }
            if !Task.isCancelled { thumbnail = image }
        }
    }

    private var label: some View {
        // A description makes the card taller: the picture grows with it (web `.chat-link-card:has(...)`).
        let side: CGFloat = preview?.description == nil ? 41.6 : 57.6
        return HStack(spacing: 9.6) {
            if preview?.thumbnail != nil {
                ZStack {
                    Color.clear
                    if let thumbnail { Image(decorative: thumbnail, scale: 1).resizable().scaledToFill() }
                }.frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 5.6))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let title = preview?.title {
                    Text(title).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                }
                if let description = preview?.description {
                    Text(description).font(.lexend(12.8)).foregroundStyle(theme.ink).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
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
