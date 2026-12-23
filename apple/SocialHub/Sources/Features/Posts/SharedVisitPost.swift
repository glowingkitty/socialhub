// A post opened by share link (owner decision, 29 Nov 2026; SocialHubKit `SharedVisit`). On its
// author's profile, Posts tab: the post pinned at the top under "Shared with you via link",
// highlighted for 2.6 s, shown plainly (no audience, likes, comments, share or options). In the
// Posts feed: "Opening the shared post…" while it opens, and "This link doesn’t work anymore"
// with Dismiss when it is stopped, unknown or cut off. Memory only (AppModel.sharedVisit); the
// key is never sent to the server, logged or saved.
//
// Web counterparts: frontend/src/lib/components/SharedVisitPost.tsx (`where`),
// frontend/src/lib/components/PostsOverview.css (.shared-visit-note, .shared-visit-expired),
// frontend/src/lib/components/ProfilePosts.tsx (the pin), frontend/src/lib/shared-visit.ts
import SwiftUI
import SocialHubKit

struct SharedVisitPostView: View {
    enum Place { case feed, profile }

    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let place: Place
    /// The profile this is shown on (`.profile` only).
    var personId = ""

    var body: some View {
        let visit = model.sharedVisit
        switch place {
        case .feed:
            switch visit.phase {
            case .loading:
                Text(ShareLinkCopy.opening)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("shared-visit-loading")
            case .expired:
                expired
            default:
                EmptyView()
            }
        case .profile:
            if let shown = visit.pinned(for: personId) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(ShareLinkCopy.sharedWithYou)
                        .font(.lexend(13)).foregroundStyle(theme.muted).padding(.horizontal, 3)
                        .accessibilityIdentifier("shared-visit-note")
                    PostCard(post: shown.post, sharedAuthor: shown.author, sharedAuthorId: shown.authorId, fullText: true)
                        .modifier(OwnPostHighlight(active: visit.highlight, seconds: SharedVisit.highlightSeconds))
                        .id(shown.post.id)
                }
                .accessibilityElement(children: .contain)
                .accessibilityValue(visit.highlight ? "Highlighted" : "")
                .accessibilityIdentifier("shared-visit")
            }
        }
    }

    private var expired: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ShareLinkCopy.expiredTitle)
                .font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(ShareLinkCopy.expiredBody)
                .font(.lexend(14.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 2)
            Button { model.dismissSharedVisit() } label: {
                Text(ShareLinkCopy.dismiss)
                    .font(.lexend(14.4, .semibold)).foregroundStyle(theme.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("shared-visit-dismiss")
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .padding(.bottom, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shared-visit-expired")
    }
}
