// The badge column in the top-right corner of a post's media (feed card, grid tile, viewer): the
// "AI generated" label first (icon and text; icon-only on grid tiles, which keep the name for
// VoiceOver), then the video duration (the play badge on tiles), then the photo count. Order
// and kinds come from `MediaBadgeKind.column` (SocialHubKit PostPaging.swift).
//
// Web counterparts: frontend/src/lib/components/MediaBadges.tsx, MediaBadges.css,
// frontend/src/lib/components/PostCard.css (.post-attachment-badge), PostGrid.css (.post-grid-play)
import SwiftUI
import SocialHubKit

/// White pill with the AI icon and "AI generated" (26pt tall; a 28pt circle when compact). Also
/// the icon-only label on public profile pictures labelled AI generated (avatars, cards, header,
/// picker; web `AiLabel compact` in ProfileImagePicker, ProfileCard, ProfileHeader, AppShell).
struct AiLabel: View {
    var compact = false
    /// The compact circle's side (24 on the own avatar in the top bar).
    var side: CGFloat = 28

    var body: some View {
        HStack(spacing: 5) {
            IconView(.ai, size: compact ? 16 : 15)
            if !compact {
                Text(PostAI.label)
                    .font(.lexendFixed(12, .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(Color.hex(0x1d1d1d))
        .padding(.leading, compact ? 0 : 7)
        .padding(.trailing, compact ? 0 : 10)
        .padding(.vertical, compact ? 0 : 4)
        .frame(width: compact ? side : nil, height: compact ? side : nil)
        .frame(minHeight: compact ? nil : 26)
        .background(Capsule().fill(Color.white.opacity(0.878)))
        .shadow(color: .black.opacity(0.22), radius: 2, x: 0, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PostAI.label)
        .accessibilityIdentifier("media-ai-label")
    }
}

/// The column of badges, 8pt from the media's top and right edges, 6pt apart.
struct MediaBadgeColumn: View {
    let badges: [MediaBadgeKind]
    var compact = false

    var body: some View {
        if !badges.isEmpty {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(Array(badges.enumerated()), id: \.offset) { entry in
                    badge(entry.element)
                }
            }
            .padding(8)
            .allowsHitTesting(false)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("media-badges")
        }
    }

    @ViewBuilder
    private func badge(_ kind: MediaBadgeKind) -> some View {
        switch kind {
        case .ai:
            AiLabel(compact: compact)
        case .duration(let label):
            PostMediaBadge(title: label).accessibilityIdentifier("media-badge-duration")
        case .photos(let count):
            PostMediaBadge(title: L10n.Posts.photoCount(count: count)).accessibilityIdentifier("media-badge-photos")
        case .video(let duration):
            HStack(spacing: 3) {
                Image(systemName: "play.fill").font(.system(size: 11, weight: .semibold))
                if let duration { Text(duration).font(.lexend(12)) }
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, duration == nil ? 0 : 7)
            .frame(minWidth: 28, minHeight: 28)
            .background(.black.opacity(0.62), in: Capsule())
            .accessibilityHidden(duration == nil)
            .accessibilityIdentifier("media-badge-video")
        }
    }
}
