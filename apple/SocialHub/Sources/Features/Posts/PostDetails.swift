// Web counterparts: PostDetails.tsx and AudienceIcon.tsx.
import SocialHubKit
import SwiftUI

struct PostAudienceDetailsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    /// In the small line under the name (refined design).
    var small = false
    /// Another colour than the page's, on a picture.
    var ink: Color? = nil

    var body: some View {
        let kind = AudienceKind(audience: post.audience) ?? .met
        let rows = model.isOwnPost(post) ? (model.crosspostResults[post.id] ?? post.crossposts ?? []) : []
        let crossposted = kind == .public && (rows.contains { $0.status == .sent } || post.crosspostLinks?.contains { Crosspost.postPermalink($0.url) != nil } == true)
        Button {
            model.postMenu = nil
            model.postDialog = .details(post.id)
        } label: {
            AudienceIconView(kind: kind, size: small ? 14 : 18)
                .overlay(alignment: .bottomTrailing) {
                    if crossposted {
                        Image(systemName: "plus")
                            .font(.system(size: 6, weight: .bold))
                            .frame(width: 8, height: 8)
                            .background(theme.surface, in: Circle())
                            .offset(x: 2, y: 2)
                    }
                }
                .foregroundStyle(ink ?? (kind == .close && !small ? theme.accent : theme.muted))
                .modifier(PostAudienceTarget(small: small))
        }
        .buttonStyle(.pressable)
        .help(kind.postLabel)
        .accessibilityLabel(L10n.Posts.details)
        .audienceGlyphHook(kind)
        .accessibilityIdentifier("post-audience-icon-\(post.id)")
    }
}

private struct PostAudienceTarget: ViewModifier {
    let small: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if small {
            content.modifier(PostLineTarget())
        } else {
            content.frame(width: 36, height: 36).contentShape(Circle())
        }
    }
}

/// A small bottom sheet, only as tall as its content (web PostDetails.tsx).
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
        BottomSheet(title: L10n.Posts.details, closeIdentifier: "post-details-close", identifier: "post-audience-details",
                    footer: own && post.poll == nil ? AnyView(change) : nil, close: close) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    AudienceIconView(kind: audience)
                    Text(audience.postLabel).font(.lexend(15, .semibold))
                }
                .foregroundStyle(theme.ink)
                Text(audienceHint(audience)).font(.lexend(14)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !rows.isEmpty { CrosspostStatusView(postId: post.id, rows: rows) }
                if let links = post.crosspostLinks, !links.isEmpty { PublicCrosspostLinks(links: links) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tint(theme.accent)
        .holdsSectionModal()
    }

    private var change: some View {
        ChatDialogButton(title: L10n.Posts.changeAudience, kind: .primary, identifier: "post-details-change") {
            model.postDialog = .audience(post.id)
        }
    }
}
