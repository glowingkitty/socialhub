// The refined design's post card: picture, name and one small line on top (who can see it, the share
// link, time, place, each its own button), and like, comments and share as three plain buttons below.
// PostCard.swift uses them while the switch is on; everything between them is the same card.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (the REFINED branches), PostCard.css
import SwiftUI
import SocialHubKit

struct RefinedPostHead<Picture: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    let post: Post
    let name: String
    let time: String
    /// What VoiceOver says for the author, with time and place.
    let label: String
    /// Opened by share link: nothing but the author can be tapped.
    let shared: Bool
    let showsLink: Bool
    /// Nil: the author can't be opened.
    let openAuthor: (() -> Void)?
    let openShare: () -> Void
    let openPlace: (PostLocation) -> Void
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            picture()
            VStack(alignment: .leading, spacing: 3) {
                author
                line
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        // Picture, name and the free part of the line open the author; the small buttons work on their own.
        .onTapGesture { openAuthor?() }
    }

    private var author: some View {
        Button { openAuthor?() } label: {
            Text(SearchHighlight.text(name, query: query, theme: theme))
                .font(RefinedText.bodyStrong)
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainAuthorRowStyle())
        .disabled(openAuthor == nil)
        .accessibilityLabel(label)
        .accessibilityHint(openAuthor == nil ? "" : L10n.Posts.a11yOpensAuthorProfile)
        .accessibilityIdentifier("post-author-\(post.id)")
    }

    private var line: some View {
        HStack(spacing: 5) {
            if !shared { PostAudienceDetailsButton(post: post, small: true) }
            if showsLink { link }
            when
            if let location = post.location {
                Text(verbatim: "·").accessibilityHidden(true)
                place(location)
            }
        }
        .font(RefinedText.small)
        .foregroundStyle(theme.muted)
        .frame(minHeight: 18)
    }

    private var link: some View {
        Button(action: openShare) {
            RefinedIcon(.link, size: 14).modifier(PostLineTarget())
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(PostOwnIcons.linkHint)
        .accessibilityLabel(PostOwnIcons.linkLabel)
        .accessibilityIdentifier("post-link-icon-\(post.id)")
    }

    private var when: some View {
        HStack(spacing: 0) {
            Text(time).accessibilityIdentifier("post-time-\(post.id)")
            if let edited = post.editedAt {
                Text(" \(EditedMark.text)")
                    .help(EditedMark.title(edited))
                    .accessibilityLabel(L10n.Posts.a11yEdited)
                    .accessibilityValue(EditedMark.title(edited))
                    .accessibilityIdentifier("post-edited-\(post.id)")
            }
        }
        .lineLimit(1)
        .layoutPriority(1)
    }

    @ViewBuilder private func place(_ location: PostLocation) -> some View {
        let words = Text(SearchHighlight.text(PostLocations.text(location), query: query, theme: theme))
            .lineLimit(1)
            .truncationMode(.tail)
        if shared {
            words
        } else {
            Button { openPlace(location) } label: { words.modifier(PostLineTarget()) }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(PostPlaces.showOnMapLabel(location))
                .accessibilityIdentifier("post-location-\(post.id)")
        }
    }
}

/// Easier to hit than it looks: the small line keeps its height (web `.post-meta button::after`).
struct PostLineTarget: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(EdgeInsets(top: 6, leading: 5, bottom: 14, trailing: 5))
            .contentShape(Rectangle())
            .padding(EdgeInsets(top: -6, leading: -5, bottom: -14, trailing: -5))
    }
}

/// Like at the start, comments in the middle, share at the end; a number only when there is one.
struct RefinedPostFooter: View {
    @Environment(\.theme) private var theme
    let post: Post
    let commentLabel: String
    let commentsOpen: Bool
    let shareOpen: Bool
    let showsShare: Bool
    let like: () -> Void
    let comments: () -> Void
    let share: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            PostLikeButton(liked: post.liked, likes: post.likes, action: like)
                .accessibilityIdentifier("like-\(post.id)")
                .frame(maxWidth: .infinity, alignment: .leading)
            button(.messageCircle, count: post.comments.count, open: commentsOpen, action: comments)
                .accessibilityLabel(commentLabel)
                .accessibilityIdentifier("comments-\(post.id)")
            Group {
                if showsShare {
                    button(.share2, count: 0, open: shareOpen, action: share)
                        .accessibilityLabel(L10n.Posts.share)
                        .accessibilityIdentifier("share-\(post.id)")
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(6)
        .frame(minHeight: 60)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-actions-\(post.id)")
    }

    private func button(_ icon: LucideIcon, count: Int, open: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RefinedIcon(icon, size: 23)
                if count > 0 { Text(String(count)).font(RefinedText.choiceOn).monospacedDigit() }
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 48, minHeight: 48)
            .background(open ? theme.accentSoft : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityValue(open ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
    }
}

/// The card's own surface: today with a border and shadow, refined plain with rounder corners.
struct PostCardSurface: ViewModifier {
    @Environment(\.theme) private var theme

    @ViewBuilder func body(content: Content) -> some View {
        if RefinedDesign.isOn {
            content
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
        } else {
            content
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.radius, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: DesignTokens.shadow.blur / 2, x: DesignTokens.shadow.x, y: DesignTokens.shadow.y)
        }
    }
}

/// Colours on a picture, the same in light and dark (web `--viewer-round`).
enum RefinedViewerColors {
    static let round = Color.hex(0x1c1410).opacity(0.82)
    /// The small line under a name on the picture.
    static let line = Color.hex(0xd9d3cd)
}
