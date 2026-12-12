// Web counterparts: PostDetails.tsx and AudienceIcon.tsx.
import SocialHubKit
import SwiftUI

struct PostAudienceDetailsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post

    var body: some View {
        let kind = AudienceKind(audience: post.audience) ?? .met
        let rows = model.isOwnPost(post) ? (model.crosspostResults[post.id] ?? post.crossposts ?? []) : []
        let crossposted = kind == .public && (rows.contains { $0.status == .sent } || post.crosspostLinks?.contains { Crosspost.postPermalink($0.url) != nil } == true)
        Button {
            model.postMenu = nil
            model.postDialog = .details(post.id)
        } label: {
            AudienceIconView(kind: kind)
                .overlay(alignment: .bottomTrailing) {
                    if crossposted {
                        Image(systemName: "plus")
                            .font(.system(size: 6, weight: .bold))
                            .frame(width: 8, height: 8)
                            .background(theme.surface, in: Circle())
                            .offset(x: 2, y: 2)
                    }
                }
                .foregroundStyle(kind == .close ? theme.accent : theme.muted)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .help(kind.postLabel)
        .accessibilityLabel(L10n.Posts.details)
        .audienceGlyphHook(kind)
        .accessibilityIdentifier("post-audience-icon-\(post.id)")
    }
}

struct PostDetailsDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    let close: () -> Void

    private func audienceHint(_ audience: AudienceKind) -> String {
        switch audience {
        case .public: L10n.Posts.audiencePublicHint
        case .met: L10n.Posts.audienceMetHint
        case .close: L10n.Posts.audienceCloseHint
        }
    }

    var body: some View {
        let audience = AudienceKind(audience: post.audience) ?? .met
        let own = model.isOwnPost(post)
        let rows = own ? (model.crosspostResults[post.id] ?? post.crossposts ?? []) : []
        PostDialogCard(label: L10n.Posts.details, identifier: "post-audience-details", close: close) {
            PostDialogTitle(text: L10n.Posts.details)
            HStack(spacing: 8) {
                AudienceIconView(kind: audience)
                Text(audience.postLabel).font(.lexend(15, .semibold))
            }
            .foregroundStyle(theme.ink)
            Text(audienceHint(audience)).font(.lexend(14)).foregroundStyle(theme.muted)
            if !rows.isEmpty { CrosspostStatusView(postId: post.id, rows: rows) }
            if let links = post.crosspostLinks, !links.isEmpty { PublicCrosspostLinks(links: links) }
        } actions: {
            ChatDialogButton(title: L10n.Common.close, identifier: "post-details-close", action: close)
            if own && post.poll == nil {
                ChatDialogButton(title: L10n.Posts.changeAudience, kind: .primary, identifier: "post-details-change") {
                    model.postDialog = .audience(post.id)
                }
            }
        }
    }
}
