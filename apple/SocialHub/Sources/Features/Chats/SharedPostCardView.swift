// A post shared into a chat (docs/specs/chat-shared-items.md): author, time, place, text with
// "Show more", the first photo or video with a "+N" badge, the audience icon and the AI label.
// Built on this device from the post itself (SocialHubKit SharedItems.swift); a post this reader
// may not see shows a neutral card, a deleted one "Post deleted".
//
// Web counterparts: frontend/src/lib/components/SharedPostCard.tsx, SharedPostCard.css,
// frontend/src/lib/shared-items.ts, MessageBubble.tsx (shared cards).
import SwiftUI
import SocialHubKit

struct SharedPostCardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let item: SharedItem
    var width: CGFloat = 320
    /// Opens the post in the full-screen post view (nil: not tappable, e.g. while selecting).
    var onOpen: ((String) -> Void)? = nil
    @State private var expanded = false
    /// Measured heights of the clamped and the full text: "Show more" only when the clamp hides text.
    @State private var clampedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    var body: some View {
        let state = model.sharedPostState(item)
        Group {
            switch state {
            case .deleted: neutral(deleted: true)
            case .unavailable: neutral(deleted: false)
            default: card(state)
            }
        }
        .frame(width: width, alignment: .leading)
        .task(id: item.id) { await model.loadSharedPost(item) }
    }

    // MARK: Not available / deleted

    private func neutral(deleted: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: deleted ? "trash" : "lock")
                .font(.system(size: 15, weight: .medium))
                .accessibilityHidden(true)
            Text(deleted ? L10n.Sharing.postDeleted : L10n.Sharing.postUnavailable)
                .font(.lexend(13.8))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.muted)
        .padding(10)
        .frame(minHeight: 44)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(deleted ? "shared-post-deleted" : "shared-post-unavailable")
    }

    // MARK: The card

    private func content(_ state: SharedPostState) -> (SharedPostCardContent, Post?) {
        if let loaded = state.post {
            let post = model.postById(loaded.id) ?? loaded
            let author = model.person(post.authorId)
            return (SharedPostCardContent(post: post, authorName: author?.name ?? item.author ?? "", avatar: author?.avatar), post)
        }
        return (SharedPostCardContent(snapshot: item), nil)
    }

    private func card(_ state: SharedPostState) -> some View {
        let (view, post) = content(state)
        let name = view.author.isEmpty ? L10n.Sharing.postLoading : view.author
        // Measured like the web (scrollHeight > clientHeight); the estimate only before layout.
        let measured = clampedHeight > 0 && fullHeight > 0
        let long = expanded || (measured ? fullHeight > clampedHeight + 1 : SharedItems.needsShowMore(view.text))
        return VStack(alignment: .leading, spacing: 7.2) {
            header(view, name: name)
            if !view.text.isEmpty {
                Text(view.text)
                    .font(.lexend(14))
                    .lineSpacing(2.6)
                    .foregroundStyle(theme.ink)
                    .lineLimit(expanded ? nil : 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { proxy in
                        Color.clear.onAppear { if !expanded { clampedHeight = proxy.size.height } }
                            .onChange(of: proxy.size.height) { _, height in if !expanded { clampedHeight = height } }
                    })
                    .background(alignment: .topLeading) {
                        // The same text without the clamp, invisible, to know whether the clamp hides any.
                        Text(view.text)
                            .font(.lexend(14))
                            .lineSpacing(2.6)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .hidden()
                            .accessibilityHidden(true)
                            .background(GeometryReader { proxy in
                                Color.clear.onAppear { fullHeight = proxy.size.height }
                                    .onChange(of: proxy.size.height) { _, height in fullHeight = height }
                            })
                    }
            }
            if long {
                Button { expanded.toggle() } label: {
                    Text(expanded ? L10n.Sharing.showLess : L10n.Sharing.showMore)
                        .font(.lexend(13, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.vertical, 1.6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .padding(.top, -4)
                .accessibilityIdentifier("shared-post-show-more")
            }
            if view.mediaCount > 0 {
                media(view, post: post)
            } else if view.ai {
                AiLabel()
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        // A tap anywhere on the card (except "Show more") opens the post.
        .onTapGesture { onOpen?(item.id) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Sharing.a11yPostCard(name: name))
        .accessibilityIdentifier("shared-post-card")
    }

    /// Avatar, name, "time · place" and the audience icon: the card's control for VoiceOver and
    /// keyboards (web `.shared-post-open`).
    private func header(_ view: SharedPostCardContent, name: String) -> some View {
        Button { onOpen?(item.id) } label: {
            HStack(spacing: 8) {
                if view.author.isEmpty {
                    Circle().fill(theme.surfaceStrong).frame(width: 28, height: 28)
                } else {
                    Avatar(path: view.avatar, size: 28, id: view.authorId ?? "shared:\(view.author)", name: view.author) // i18n-ignore: id
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.lexend(14, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    let meta = metaLine(view)
                    if !meta.isEmpty {
                        Text(meta).font(.lexend(12)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let kind = AudienceKind(audience: view.audience) {
                    AudienceIconView(kind: kind, size: 16)
                        .foregroundStyle(theme.muted)
                        .accessibilityLabel(kind.postLabel)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(onOpen == nil)
        .accessibilityLabel(L10n.Sharing.a11yOpenPost(name: name))
        .accessibilityHint(view.text)
        .accessibilityIdentifier("shared-post-open")
    }

    private func metaLine(_ view: SharedPostCardContent) -> String {
        let time = view.created.map { PostTime.label(created: $0, now: Date()) }
        return [time, view.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The first photo or video, 4:3 at most 220pt tall, with the AI label, a play mark and "+N".
    private func media(_ view: SharedPostCardContent, post: Post?) -> some View {
        Color.clear
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 220)
            .background(theme.surfaceStrong)
            .overlay { thumbnail(post) }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topLeading) {
                if view.ai { AiLabel(compact: true).padding(6.4) }
            }
            .overlay {
                if view.video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                        .accessibilityLabel(L10n.Sharing.a11yVideo)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if view.extraMedia > 0 {
                    Text(L10n.Sharing.moreMedia(count: L10nFormat.number(view.extraMedia)))
                        .font(.lexend(12.5, .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8).padding(.vertical, 2.4)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .padding(6.4)
                        .accessibilityLabel(L10n.Sharing.a11yMoreMedia(count: view.extraMedia))
                }
            }
    }

    @ViewBuilder private func thumbnail(_ post: Post?) -> some View {
        if let post {
            if let first = post.attachments?.first {
                LocalPostImage(attachment: first, thumbnail: true)
                    .checkingSensitive(from: post.authorId)
            } else if let image = post.image ?? post.video {
                WebPhoto(path: image, contentMode: .fill, placeholderKey: "post/\(post.id)", // i18n-ignore: id
                         shape: post.mediaLayout == "portrait" ? .portrait : .landscape)
            }
        }
    }
}
